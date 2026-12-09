import 'package:flutter/material.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

class Metric {
  final String key; // مفتاح السجل في الجهاز
  final String title;
  final String sub;
  final String unit;
  final int dec;
  final IconData icon;
  final Color color;
  final double? Function(FarmState) read;
  const Metric(this.key, this.title, this.sub, this.unit, this.dec, this.icon, this.color, this.read);
}

final metrics = <Metric>[
  Metric('t', 'درجة الحرارة', 'حساس 1 · البيت المحمي', '°م', 1, Icons.thermostat_rounded, AppColors.green, (s) => s.temp),
  Metric('h', 'رطوبة الهواء', 'حساس 1 · البيت المحمي', '%', 0, Icons.cloud_outlined, AppColors.blue, (s) => s.hum),
  Metric('s1', 'رطوبة التربة', 'القطاع 1', '%', 0, Icons.grass_rounded, const Color(0xFF8A5A2B), (s) => s.soilOf(0)),
  Metric('s2', 'رطوبة التربة', 'القطاع 2', '%', 0, Icons.grass_rounded, const Color(0xFF8A5A2B), (s) => s.soilOf(1)),
  Metric('s3', 'رطوبة التربة', 'القطاع 3', '%', 0, Icons.grass_rounded, const Color(0xFF8A5A2B), (s) => s.soilOf(2)),
  Metric('vpd', 'VPD', 'محسوب من الحرارة والرطوبة', 'kPa', 2, Icons.show_chart_rounded, AppColors.green, (s) => s.vpd),
  Metric('ec', 'الموصلية EC', 'خزان المحلول', 'mS/cm', 2, Icons.bolt_rounded, AppColors.amber, (s) => s.ec),
  Metric('ph', 'الحموضة pH', 'خزان المحلول', '', 2, Icons.science_outlined, Color(0xFF7B4FA6), (s) => s.ph),
  Metric('lvl', 'مستوى الخزان', 'حساس فوق صوتي', '%', 0, Icons.propane_tank_outlined, AppColors.blue, (s) => s.level),
  Metric('lux', 'شدة الإضاءة', 'BH1750', 'lux', 0, Icons.wb_sunny_outlined, Color(0xFFE0A100), (s) => s.lux),
];

class SensorsScreen extends StatefulWidget {
  const SensorsScreen({super.key});

  @override
  State<SensorsScreen> createState() => _SensorsScreenState();
}

class _SensorsScreenState extends State<SensorsScreen> {
  int range = 0; // 0 ساعة، 1 يوم، 2 أسبوع
  Metric metric = metrics.first;
  List<double?> data = [];
  bool loading = false;
  String? _loadedKey;

  static const _ranges = ['ساعة', 'يوم', 'أسبوع'];

  Future<void> _load(FarmController c) async {
    final key = '${metric.key}-$range-${c.current?.id}';
    if (range == 0 || _loadedKey == key || loading) return;
    setState(() => loading = true);
    final v = await c.history(metric.key, range == 1 ? 'day' : 'week');
    if (!mounted) return;
    setState(() {
      data = v;
      loading = false;
      _loadedKey = key;
    });
  }

  String _hourLabel(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h${t.hour < 12 ? 'ص' : 'م'}';
  }

  List<String> _xLabels() {
    final now = DateTime.now();
    if (range == 0) return ['-60د', '-40د', '-20د', 'الآن'];
    if (range == 1) {
      return [for (var i = 3; i >= 1; i--) _hourLabel(now.subtract(Duration(hours: i * 6))), 'الآن'];
    }
    const days = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    return [for (var i = 6; i >= 1; i -= 2) days[now.subtract(Duration(days: i)).weekday - 1], 'اليوم'];
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final series = range == 0 ? c.live.map(metric.read).toList() : data;
    if (range != 0) WidgetsBinding.instance.addPostFrameCallback((_) => _load(c));
    final vals = series.whereType<double>().toList();
    final hi = vals.isEmpty ? null : vals.reduce((a, b) => a > b ? a : b);
    final lo = vals.isEmpty ? null : vals.reduce((a, b) => a < b ? a : b);
    final avg = vals.isEmpty ? null : vals.reduce((a, b) => a + b) / vals.length;
    final current = st == null ? null : metric.read(st);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: [
            const Text('الحساسات', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
            const Text('قراءات مباشرة وسجل التغيرات', style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 16),
            PillSegments(
              labels: _ranges,
              selected: range,
              onChanged: (r) => setState(() {
                range = r;
                _loadedKey = null;
                data = [];
              }),
            ),
            const SizedBox(height: 14),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text('${metric.title}${metric.unit.isEmpty ? '' : ' (${metric.unit})'}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                  Text(fmt(current, metric.dec),
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: metric.color)),
                ]),
                if (metric.key.startsWith('s'))
                  Text(metric.sub, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                const SizedBox(height: 12),
                loading
                    ? const SizedBox(height: 170, child: Center(child: CircularProgressIndicator()))
                    : vals.length < 2
                        ? SizedBox(
                            height: 170,
                            child: Center(
                              child: Text(range == 0 ? 'تُجمع القراءات الحية... انتظر قليلاً' : 'لا يوجد سجل بعد',
                                  style: const TextStyle(color: AppColors.muted)),
                            ),
                          )
                        : LineChart(values: series, color: metric.color, xLabels: _xLabels()),
                const SizedBox(height: 14),
                Row(children: [
                  _stat('الأعلى', hi),
                  _stat('الأدنى', lo),
                  _stat('المتوسط', avg),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.25,
              children: [
                for (final m in metrics) _sensorCard(m, st, selected: m.key == metric.key),
                _plainCard('حرارة المحلول', 'DS18B20', '${fmt(st?.waterTemp)}°', Icons.water_outlined),
                _plainCard('التدفق', 'حساس YF-S201', '${fmt(st?.flow)} ل/د', Icons.waves_rounded),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, double? v) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            const SizedBox(height: 4),
            Text('${fmt(v, metric.dec)}${metric.unit == '°م' ? '°' : ''}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ]),
        ),
      );

  Widget _sensorCard(Metric m, FarmState? st, {required bool selected}) {
    final v = st == null ? null : m.read(st);
    return AppCard(
      color: selected ? AppColors.greenSoft : null,
      onTap: () => setState(() {
        metric = m;
        _loadedKey = null;
        data = [];
      }),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(m.icon, color: m.color, size: 22),
          const Spacer(),
          if (selected) const Icon(Icons.insights_rounded, size: 18, color: AppColors.green),
        ]),
        const Spacer(),
        Text(m.title, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(m.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        const SizedBox(height: 4),
        Text('${fmt(v, m.dec)}${m.unit == '%' ? '%' : (m.unit.isEmpty ? '' : ' ${m.unit}')}',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      ]),
    );
  }

  Widget _plainCard(String title, String sub, String value, IconData icon) => AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: AppColors.blue, size: 22),
          const Spacer(),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(sub, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        ]),
      );
}
