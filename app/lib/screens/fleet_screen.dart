import 'dart:async';

import 'package:flutter/material.dart';

import '../models/farm_profile.dart';
import '../models/farm_state.dart';
import '../services/demo_connection.dart';
import '../services/farm_connection.dart';
import '../services/farm_controller.dart';
import '../services/local_connection.dart';
import '../services/mqtt_connection.dart';
import '../services/offline_cache.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'connect_screen.dart';

/// لوحة المزارع: كل المزارع المضافة بحالة حية في شاشة واحدة
class FleetScreen extends StatefulWidget {
  const FleetScreen({super.key});

  @override
  State<FleetScreen> createState() => _FleetScreenState();
}

class _FarmLive {
  final FarmProfile p;
  FarmConnection? conn;
  FarmState? st;
  bool cached = false;
  ConnStatus status = ConnStatus.connecting;
  int alerts = 0; // عدد التنبيهات الحرجة الأخيرة
  final subs = <StreamSubscription>[];
  _FarmLive(this.p);
}

class _FleetScreenState extends State<FleetScreen> {
  final farms = <_FarmLive>[];

  @override
  void initState() {
    super.initState();
    final c = FarmScope.read(context);
    for (final p in c.profiles) {
      final f = _FarmLive(p);
      farms.add(f);
      if (p.id == c.current?.id) continue; // المزرعة الحالية من المتحكم مباشرة
      _open(f);
    }
  }

  Future<void> _open(_FarmLive f) async {
    final cached = await OfflineCache.get(f.p.id, 'state');
    if (cached != null && cached.$1 is Map && f.st == null) {
      f.st = FarmState((cached.$1 as Map).cast<String, dynamic>(), at: cached.$2);
      f.cached = true;
    }
    final FarmConnection conn = switch (f.p.mode) {
      ConnMode.cloud => MqttFarmConnection(f.p),
      ConnMode.local => LocalFarmConnection(f.p),
      ConnMode.demo => DemoFarmConnection(),
    };
    f.conn = conn;
    f.subs.add(conn.statusStream.listen((s) {
      if (mounted) setState(() => f.status = s);
    }));
    f.subs.add(conn.events.listen((e) {
      if (e.type == 'state' && e.data is Map) {
        f.st = FarmState((e.data as Map).cast<String, dynamic>());
        f.cached = false;
      } else if (e.type == 'alerts' && e.data is List) {
        f.alerts = (e.data as List).whereType<Map>().where((a) => a['sev'] == 2).length;
      }
      if (mounted) setState(() {});
    }));
    if (mounted) setState(() {});
    unawaited(conn.connect());
  }

  @override
  void dispose() {
    for (final f in farms) {
      for (final s in f.subs) {
        s.cancel();
      }
      f.conn?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    // المزرعة الحالية من المتحكم
    for (final f in farms) {
      if (f.p.id == c.current?.id) {
        f.st = c.state;
        f.cached = c.fromCache;
        f.status = c.status;
        f.alerts = c.alerts.where((a) => a.severity == 2).take(30).length;
      }
    }
    final live = farms.where((f) => f.st != null && !f.cached).toList();
    final critical = farms.where((f) => f.st?.health == 2).length;
    final water = live.fold(0.0, (a, f) => a + (f.st!.litersToday ?? 0));
    final irrigating = live.where((f) => f.st!.activeZone > 0).length;

    return Scaffold(
      appBar: AppBar(title: const Text('لوحة المزارع')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ConnectScreen())),
        icon: const Icon(Icons.add),
        label: const Text('إضافة مزرعة'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 96),
        children: [
          Row(children: [
            _kpi('متصلة', '${live.length}/${farms.length}', AppColors.green),
            _kpi('حرجة', '$critical', critical > 0 ? AppColors.red : AppColors.text),
            _kpi('تروي الآن', '$irrigating', AppColors.blue),
            _kpi('ماء اليوم', '${water.round()} ل', AppColors.text),
          ]),
          const SizedBox(height: 12),
          for (final f in farms) ...[
            _farmCard(c, f),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _kpi(String l, String v, Color color) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Column(children: [
            Text(v, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
            Text(l, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          ]),
        ),
      );

  Widget _farmCard(FarmController c, _FarmLive f) {
    final st = f.st;
    final isCurrent = f.p.id == c.current?.id;
    final online = st != null && !f.cached && f.status == ConnStatus.connected;
    final health = st?.health ?? -1;
    final hColor = health == 2 ? AppColors.red : (health == 1 ? AppColors.amber : (health == 0 ? AppColors.green : AppColors.muted));
    String fv(double? v, [int d = 0]) => v == null ? '–' : v.toStringAsFixed(d);

    return AppCard(
      onTap: () async {
        if (!isCurrent) await c.selectFarm(f.p);
        if (mounted) Navigator.pop(context);
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: hColor, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(f.p.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900), overflow: TextOverflow.ellipsis),
          ),
          if (isCurrent) const StatusChip('الحالية', color: AppColors.green, bg: AppColors.greenSoft),
          const SizedBox(width: 6),
          StatusChip(
            online
                ? 'متصلة'
                : (f.cached && st != null ? 'آخر بيانات ${agoLabel(DateTime.now().difference(st.receivedAt).inSeconds)}' : (f.status == ConnStatus.connecting ? 'يتصل...' : 'غير متصلة')),
            color: online ? AppColors.green : AppColors.muted,
          ),
        ]),
        if (st != null) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            StatusChip('${fv(st.temp, 1)}° · ${fv(st.hum)}%', icon: Icons.thermostat_rounded),
            StatusChip('تربة ${fv(st.soilAvg)}%', icon: Icons.grass_rounded),
            StatusChip('خزان ${fv(st.level)}%', icon: Icons.propane_tank_outlined, color: st.lowWater ? AppColors.red : AppColors.text),
            StatusChip('EC ${fv(st.ec, 1)}', icon: Icons.bolt_rounded),
            if (st.powerEnabled) StatusChip('بطارية ${fv(st.battPct)}%', icon: Icons.battery_std_rounded),
            if (st.activeZone > 0) StatusChip('يروي ق${st.activeZone}', icon: Icons.water_drop, color: AppColors.blue, bg: AppColors.blueSoft),
            if (f.alerts > 0) StatusChip('${f.alerts} حرجة', icon: Icons.warning_amber_rounded, color: AppColors.red, bg: AppColors.redSoft),
          ]),
          const SizedBox(height: 6),
          Text(st.healthLabel, style: TextStyle(color: hColor, fontWeight: FontWeight.w700, fontSize: 13)),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('لا توجد بيانات بعد', style: TextStyle(color: AppColors.muted)),
          ),
      ]),
    );
  }
}
