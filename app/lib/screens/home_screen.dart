import 'package:flutter/material.dart';

import '../models/farm_profile.dart';
import '../models/farm_state.dart';
import '../services/farm_connection.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/farm_switcher.dart';
import '../services/crop_doctor_ai.dart';
import '../data/crops.dart';
import 'diagnosis/diagnosis_camera_screen.dart';
import 'power_screen.dart';
import 'report_screen.dart';
import 'season_screen.dart';
import 'assistant_screen.dart';
import 'cameras_screen.dart';
import 'fleet_screen.dart';
import 'predictions_screen.dart';
import 'weather_screen.dart';
import 'fertigation_screen.dart';

class HomeScreen extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  const HomeScreen({super.key, required this.onNavigate});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final Set<String> _busy = {};

  Future<void> _run(String key, Future<Map<String, dynamic>> Function() f) async {
    setState(() => _busy.add(key));
    final r = await f();
    if (!mounted) return;
    setState(() => _busy.remove(key));
    if (r['ok'] != true) showResult(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final hour = DateTime.now().hour;
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: c.reconnect,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(hour < 12 ? 'صباح الخير' : 'مساء الخير', style: const TextStyle(color: AppColors.muted)),
                    InkWell(
                      onTap: () => showFarmSwitcher(context),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(
                          child: Text(c.current?.name ?? 'مزرعة',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                        ),
                        const Icon(Icons.keyboard_arrow_down_rounded),
                      ]),
                    ),
                  ]),
                ),
                _RoundButton(
                  icon: Icons.notifications_none_rounded,
                  dot: c.alerts.isNotEmpty && c.alerts.first.severity == 2,
                  onTap: () => widget.onNavigate(3),
                ),
              ]),
              const SizedBox(height: 14),
              _ConnBanner(c: c),
              if (c.role < 3)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: StatusChip(
                    'دخول ${c.roleUser.isNotEmpty ? c.roleUser : ''} — صلاحية ${const ['مشاهدة فقط', 'تشغيل الري والأجهزة', 'مهندس'][c.role.clamp(0, 2)]}',
                    icon: Icons.badge_outlined,
                    color: AppColors.blue,
                    bg: AppColors.blueSoft,
                  ),
                ),
              _HeroCard(st: st),
              if (st != null) _FungalRiskBanner(snap: FarmSnapshot.from(st, null)),
              if (st != null && st.powerEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: PowerCard(st: st, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PowerScreen()))),
                ),
              SectionTitle(Icons.bolt_outlined, 'إجراءات سريعة'),
              Row(children: [
                _QuickAction(
                  icon: Icons.water_drop_outlined,
                  label: 'ري فوري',
                  color: AppColors.blue,
                  bg: AppColors.blueSoft,
                  onTap: () => _quickIrrigate(context),
                ),
                _QuickAction(
                  icon: Icons.air_rounded,
                  label: 'تهوية',
                  onTap: () => _run('fan', () => c.setActuator('fan', !(st?.isOn('fan') ?? false))),
                ),
                _QuickAction(
                  icon: Icons.science_outlined,
                  label: 'تسميد',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FertigationScreen())),
                ),
                _QuickAction(
                  icon: Icons.photo_camera_outlined,
                  label: 'تشخيص',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DiagnosisCameraScreen())),
                ),
              ]),
              SectionTitle(Icons.auto_awesome, 'الذكاء الاصطناعي'),
              Row(children: [
                _QuickAction(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: 'المساعد',
                  color: AppColors.blue,
                  bg: AppColors.blueSoft,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantScreen())),
                ),
                _QuickAction(
                  icon: Icons.insights_rounded,
                  label: 'التوقعات',
                  color: AppColors.amber,
                  bg: AppColors.amberSoft,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PredictionsScreen())),
                ),
                _QuickAction(
                  icon: Icons.photo_camera_outlined,
                  label: c.cams.isEmpty ? 'الكاميرات' : 'الكاميرات (${c.cams.length})',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CamerasScreen())),
                ),
                if (c.profiles.length > 1)
                  _QuickAction(
                    icon: Icons.dashboard_outlined,
                    label: 'المزارع',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FleetScreen())),
                  ),
              ]),
              if (st != null && st.weather.enabled) ...[
                SectionTitle(Icons.wb_cloudy_outlined, 'الطقس والري'),
                WeatherCard(
                  st: st,
                  zoneName: c.zoneName,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WeatherScreen())),
                ),
              ],
              SectionTitle(Icons.eco_outlined, 'الموسم والإدارة'),
              _SeasonStrip(st: st),
              const SizedBox(height: 10),
              Row(children: [
                _QuickAction(
                  icon: Icons.calendar_month_outlined,
                  label: 'الموسم',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SeasonScreen())),
                ),
                _QuickAction(
                  icon: Icons.receipt_long_outlined,
                  label: 'التكلفة',
                  color: AppColors.amber,
                  bg: AppColors.amberSoft,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportScreen())),
                ),
                _QuickAction(
                  icon: Icons.solar_power_outlined,
                  label: 'الطاقة',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PowerScreen())),
                ),
              ]),
              SectionTitle(Icons.tune_rounded, 'الأجهزة'),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Column(children: [
                  _device(context, st, 'pump', Icons.water_drop_outlined, iconColor: AppColors.blue, iconBg: AppColors.blueSoft),
                  const Divider(height: 1),
                  _device(context, st, 'fan', Icons.air_rounded),
                  const Divider(height: 1),
                  _device(context, st, 'light', Icons.lightbulb_outline_rounded),
                  const Divider(height: 1),
                  _device(context, st, 'mist', Icons.cloud_outlined),
                  const Divider(height: 1),
                  _device(context, st, 'fill', Icons.local_drink_outlined, iconColor: AppColors.blue, iconBg: AppColors.blueSoft),
                ]),
              ),
              SectionTitle(Icons.propane_tank_outlined, 'الخزان والتسميد'),
              _TankCard(st: st),
            ],
          ),
        ),
      ),
    );
  }

  String _subtitle(FarmState? st, String id) {
    if (st == null) return '—';
    final on = st.isOn(id);
    final ov = st.isOverridden(id) ? ' · يدوي' : '';
    if (id == 'pump' && on) {
      final m = (st.onSeconds('pump') / 60).floor();
      return 'تعمل منذ ${m < 1 ? 'أقل من دقيقة' : '$m دقائق'} · القطاع ${st.activeZone}';
    }
    if (on) {
      final m = (st.onSeconds(id) / 60).floor();
      return m < 1 ? 'تعمل الآن$ov' : 'تعمل منذ $m د$ov';
    }
    return 'متوقفة$ov';
  }

  Widget _device(BuildContext context, FarmState? st, String id, IconData icon,
      {Color iconColor = AppColors.green, Color iconBg = AppColors.greenSoft}) {
    final c = FarmScope.read(context);
    final on = st?.isOn(id) ?? false;
    return DeviceTile(
      icon: icon,
      iconColor: iconColor,
      iconBg: iconBg,
      title: actuatorNames[id] ?? id,
      subtitle: _subtitle(st, id),
      value: on,
      busy: _busy.contains(id),
      onChanged: st == null
          ? null
          : (v) {
              if (id == 'pump' && v) {
                _quickIrrigate(context);
                return;
              }
              _run(id, () => c.setActuator(id, v));
            },
      onLongPress: st != null && st.isOverridden(id)
          ? () async {
              final r = await c.releaseOverride(id);
              if (context.mounted) showResult(context, r, okText: 'عاد ${actuatorNames[id]} للتحكم التلقائي');
            }
          : null,
    );
  }

  Future<void> _quickIrrigate(BuildContext context) async {
    final c = FarmScope.read(context);
    var zone = 1;
    var minutes = 10;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ري فوري', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 14),
            const Text('القطاع', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ChoicePills<int>(
              values: const [1, 2, 3],
              selected: zone,
              label: (z) => c.zoneName(z - 1),
              onSelected: (z) => set(() => zone = z),
            ),
            const SizedBox(height: 16),
            const Text('المدة', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ChoicePills<int>(
              values: const [5, 10, 15, 20, 30],
              selected: minutes,
              label: (m) => '$m د',
              onSelected: (m) => set(() => minutes = m),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.blue),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.water_drop_outlined),
              label: const Text('ابدأ الري الآن'),
            ),
          ]),
        ),
      ),
    );
    if (ok == true) {
      final r = await c.irrigate(zone, minutes);
      if (context.mounted) showResult(context, r);
    }
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final bool dot;
  final VoidCallback onTap;
  const _RoundButton({required this.icon, required this.onTap, this.dot = false});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Stack(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
              color: Colors.white, shape: BoxShape.circle, border: Border.all(color: AppColors.border)),
          child: Icon(icon, color: AppColors.text),
        ),
        if (dot) const Positioned(top: 10, left: 12, child: CircleAvatar(radius: 5, backgroundColor: AppColors.red)),
      ]),
    );
  }
}

class _ConnBanner extends StatelessWidget {
  final FarmController c;
  const _ConnBanner({required this.c});

  @override
  Widget build(BuildContext context) {
    final mode = c.current?.mode;
    String? text;
    Color color = AppColors.amber;
    IconData icon = Icons.sync;
    if (c.status == ConnStatus.connecting) {
      text = 'جارٍ الاتصال بالمزرعة...';
    } else if (c.status == ConnStatus.error) {
      text = c.connError.isEmpty ? 'تعذر الاتصال' : c.connError;
      color = AppColors.red;
      icon = Icons.cloud_off_rounded;
    } else if (c.connected && !c.deviceOnline && mode == ConnMode.cloud) {
      text = 'الخادم متصل لكن وحدة التحكم غير متصلة بالإنترنت';
      color = AppColors.red;
      icon = Icons.portable_wifi_off_rounded;
    }
    if (c.fromCache && c.state != null) {
      final ago = agoLabel(DateTime.now().difference(c.state!.receivedAt).inSeconds);
      text = '${text ?? 'دون اتصال'} — تعرض آخر بيانات محفوظة ($ago)';
      color = text.startsWith('جارٍ') ? AppColors.amber : AppColors.red;
      icon = Icons.history_rounded;
    }
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        color: color.withValues(alpha: 0.08),
        onTap: c.reconnect,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
          const Text('إعادة', style: TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final FarmState? st;
  const _HeroCard({required this.st});

  @override
  Widget build(BuildContext context) {
    final s = st;
    final health = s?.health ?? 0;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [BoxShadow(color: AppColors.green.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      child: Column(children: [
        Row(children: [
          const Text('الحالة العامة', style: TextStyle(color: Colors.white70, fontSize: 15)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: health == 0 ? Colors.white.withValues(alpha: 0.15) : (health == 1 ? AppColors.amber : AppColors.red),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(health == 0 ? Icons.verified_user_outlined : Icons.warning_amber_rounded, color: Colors.white, size: 16),
              const SizedBox(width: 6),
              Text(s?.healthLabel ?? '...', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          const Icon(Icons.thermostat_rounded, color: Colors.white, size: 38),
          const Spacer(),
          Text('${fmt(s?.temp)}°م',
              style: const TextStyle(color: Colors.white, fontSize: 52, fontWeight: FontWeight.w900, height: 1)),
        ]),
        const SizedBox(height: 14),
        Divider(color: Colors.white.withValues(alpha: 0.2)),
        const SizedBox(height: 10),
        Row(children: [
          _stat(Icons.cloud_outlined, 'رطوبة الهواء', '${fmt(s?.hum, 0)}%'),
          _stat(Icons.grass_rounded, 'رطوبة التربة', '${fmt(s?.soilAvg, 0)}%'),
          _stat(Icons.show_chart_rounded, 'VPD', 'kPa ${fmt(s?.vpd)}'),
        ]),
      ]),
    );
  }

  Widget _stat(IconData i, String label, String value) => Expanded(
        child: Column(children: [
          Icon(i, color: Colors.white70, size: 20),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  final Color bg;
  const _QuickAction(
      {required this.icon, required this.label, required this.onTap, this.color = AppColors.green, this.bg = AppColors.greenSoft});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: AppCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(children: [
            IconBubble(icon, color: color, bg: bg),
            const SizedBox(height: 10),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    );
  }
}

class _TankCard extends StatelessWidget {
  final FarmState? st;
  const _TankCard({required this.st});

  @override
  Widget build(BuildContext context) {
    final s = st;
    final lvl = s?.level;
    return AppCard(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FertigationScreen())),
      child: Row(children: [
        SizedBox(
          width: 54,
          height: 80,
          child: Stack(alignment: Alignment.bottomCenter, children: [
            Container(
              decoration: BoxDecoration(
                  border: Border.all(color: AppColors.blue, width: 2), borderRadius: BorderRadius.circular(10)),
            ),
            FractionallySizedBox(
              heightFactor: ((lvl ?? 0) / 100).clamp(0.0, 1.0),
              widthFactor: 1,
              child: Container(
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: (s?.lowWater ?? false) ? AppColors.red : AppColors.blue.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('الخزان ${fmt(lvl, 0)}%${(s?.lowWater ?? false) ? ' · منخفض!' : ''}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('EC ${fmt(s?.ec, 2)} / ${fmt(s?.ecTarget, 1)} mS/cm   ·   pH ${fmt(s?.ph)}',
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 4),
            Text('التسميد: ${fertModeNames[(s?.fertMode ?? 0).clamp(0, 3)]} · ${fertStateNames[s?.fertState] ?? '—'}',
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 4),
            Text('ماء اليوم ${fmt(s?.litersToday, 0)} لتر', style: const TextStyle(color: AppColors.muted)),
          ]),
        ),
        const Icon(Icons.chevron_left_rounded, color: AppColors.muted),
      ]),
    );
  }
}


/// تنبيه خطر الأمراض الفطرية من قراءات الحساسات + اختصار لطبيب النبات
class _FungalRiskBanner extends StatelessWidget {
  final FarmSnapshot snap;
  const _FungalRiskBanner({required this.snap});

  @override
  Widget build(BuildContext context) {
    final lvl = snap.fungalLevel;
    if (lvl == 0) return const SizedBox.shrink();
    final high = lvl >= 2;
    final hours = (snap.risk ?? 0) >= 1 ? ' منذ ${snap.risk!.toStringAsFixed(0)} ساعات' : '';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DiagnosisCameraScreen())),
        child: AppCard(
          color: high ? AppColors.redSoft : AppColors.amberSoft,
          child: Row(children: [
            Icon(Icons.coronavirus_outlined, color: high ? AppColors.red : AppColors.amber),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(high ? 'خطر أمراض فطرية مرتفع$hours' : 'خطر أمراض فطرية متوسط',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const Text('رطوبة عالية مع حرارة معتدلة — افحص الأوراق بطبيب النبات', style: TextStyle(fontSize: 12, height: 1.5)),
              ]),
            ),
            const Icon(Icons.photo_camera_outlined, color: AppColors.muted),
          ]),
        ),
      ),
    );
  }
}


/// شريط مختصر لمحصول ومرحلة كل قطاع
class _SeasonStrip extends StatelessWidget {
  final FarmState? st;
  const _SeasonStrip({required this.st});

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SeasonScreen())),
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Row(children: [
          for (var z = 0; z < 3; z++)
            Expanded(
              child: Builder(builder: (_) {
                final info = st?.seasonOf(z);
                final crop = cropByKey(info?.crop ?? c.zoneCfg(z)['crop'] as String?);
                return Column(children: [
                  Text(crop?.emoji ?? '🌱', style: const TextStyle(fontSize: 24)),
                  Text(c.zoneName(z), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  Text(
                    crop == null
                        ? 'بدون محصول'
                        : (info != null && info.active ? '${info.stageName} · ي${info.day}' : crop.nameAr),
                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                    textAlign: TextAlign.center,
                  ),
                ]);
              }),
            ),
        ]),
      ),
    );
  }
}
