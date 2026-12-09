import 'package:flutter/material.dart';

import '../models/farm_profile.dart';
import '../services/farm_connection.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/farm_switcher.dart';
import 'automation_screen.dart';
import 'calibration_screen.dart';
import 'connect_screen.dart';
import 'diagnosis/doctor_settings_screen.dart';
import '../services/share_code.dart';
import 'firmware_screen.dart';
import 'users_screen.dart';
import 'gsm_screen.dart';
import 'power_screen.dart';
import 'weather_screen.dart';
import 'report_screen.dart';
import 'season_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final p = c.current;
    final climate = c.section('climate');
    final z0 = c.zoneCfg(0);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            const Text('الإعدادات', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
            const Text('الحساب والأتمتة والاتصال', style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 16),
            AppCard(
              child: Column(children: [
                Row(children: [
                  const IconBubble(Icons.agriculture_rounded, size: 54),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p?.name ?? '—', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                      Text('${p?.modeLabel ?? ''} · ${st?.deviceId.isNotEmpty == true ? st!.deviceId : (p?.deviceId ?? '')}',
                          style: const TextStyle(color: AppColors.muted)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => showFarmSwitcher(context),
                      icon: const Icon(Icons.swap_horiz_rounded),
                      label: const Text('تبديل المزرعة'),
                    ),
                  ),
                  if (p != null && p.mode != ConnMode.demo) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ConnectScreen(edit: p))),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('بيانات الاتصال'),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
            SectionTitle(Icons.auto_mode_rounded, 'قواعد الأتمتة'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(children: [
                _tile(context, Icons.water_drop_outlined, 'تشغيل الري',
                    'عندما تقل رطوبة التربة عن ${z0['minM'] ?? 35}%', color: AppColors.blue, bg: AppColors.blueSoft),
                const Divider(height: 1),
                _switchTile(
                  context,
                  Icons.air_rounded,
                  'تشغيل المروحة',
                  'عندما تزيد الحرارة عن ${climate['fanOn'] ?? 32}°م',
                  climate['fanAuto'] == true,
                  (v) => c.saveConfig({'climate': {'fanAuto': v}}),
                ),
                const Divider(height: 1),
                _switchTile(
                  context,
                  Icons.cloud_outlined,
                  'الضباب والتبريد',
                  'عندما تقل الرطوبة عن ${climate['mistHumMin'] ?? 45}% أو تزيد الحرارة عن ${climate['mistTempOn'] ?? 34}°م',
                  climate['mistAuto'] == true,
                  (v) => c.saveConfig({'climate': {'mistAuto': v}}),
                ),
                const Divider(height: 1),
                _switchTile(
                  context,
                  Icons.lightbulb_outline_rounded,
                  'الإنارة التكميلية',
                  'من ${_t(climate['lightOnH'], climate['lightOnM'])} إلى ${_t(climate['lightOffH'], climate['lightOffM'])} عند ضعف الضوء',
                  climate['lightAuto'] == true,
                  (v) => c.saveConfig({'climate': {'lightAuto': v}}),
                ),
                const Divider(height: 1),
                _switchTile(
                  context,
                  Icons.local_drink_outlined,
                  'تعبئة الخزان',
                  'عند ${c.section('tank')['fillStart'] ?? 25}% وحتى ${c.section('tank')['fillStop'] ?? 90}%',
                  c.section('tank')['autoFill'] == true,
                  (v) => c.saveConfig({'tank': {'autoFill': v}}),
                ),
                const Divider(height: 1),
                _tile(context, Icons.tune_rounded, 'تعديل كل القواعد والحدود', 'القطاعات، المناخ، الخزان، التنبيهات'),
              ]),
            ),
            SectionTitle(Icons.shield_outlined, 'الاتصال والأمان'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(children: [
                ListTile(
                  leading: const IconBubble(Icons.router_outlined),
                  title: const Text('بوابة المزرعة', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(st == null ? 'لا توجد بيانات' : 'متصلة عبر WiFi · ${st.rssi} dBm · ${st.ip}'),
                  trailing: StatusChip(
                    c.online ? 'متصل' : (c.status == ConnStatus.connecting ? 'جارٍ...' : 'غير متصل'),
                    color: c.online ? AppColors.green : AppColors.red,
                    bg: c.online ? AppColors.greenSoft : AppColors.redSoft,
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.public),
                  title: const Text('التحكم عن بعد', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(p?.mode == ConnMode.cloud
                      ? 'من خارج شبكة المزرعة عبر ${p!.host}'
                      : (p?.mode == ConnMode.local ? 'محلي فقط — أضف اتصالاً سحابياً للتحكم من أي مكان' : 'وضع تجريبي')),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const IconBubble(Icons.notifications_active_outlined),
                  title: const Text('الإشعارات', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('تنبيهات الحرارة والرطوبة والري داخل التطبيق'),
                  value: c.notifyEnabled,
                  onChanged: c.setNotify,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.phone_android_rounded),
                  title: const Text('إشعارات الجوال والتطبيق مغلق', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text((c.section('net')['ntfyTopic'] ?? '').toString().isEmpty
                      ? 'غير مفعلة — عبر تطبيق ntfy المجاني'
                      : 'مفعلة على قناة ${c.section('net')['ntfyTopic']}'),
                  onTap: () => _editNtfy(context),
                ),
              ]),
            ),
            SectionTitle(Icons.memory_rounded, 'الجهاز'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(children: [
                ListTile(
                  leading: const IconBubble(Icons.straighten_rounded),
                  title: const Text('معايرة الحساسات', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('التربة، pH، EC، مستوى الخزان'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CalibrationScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.manage_accounts_outlined),
                  title: const Text('المستخدمون والصلاحيات', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('دورك: ${roleNames[c.role.clamp(0, 3)]}${c.roleUser.isNotEmpty && c.role < roleOwner ? ' (${c.roleUser})' : ''}'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UsersScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.wb_cloudy_outlined),
                  title: const Text('الري حسب الطقس', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('توقعات المطر والتبخر وموقع المزرعة'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WeatherScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.sms_outlined),
                  title: const Text('رسائل SMS', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('تنبيهات وتحكم دون إنترنت عبر SIM800L'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const GsmScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.system_update_alt_rounded),
                  title: const Text('تحديث برنامج الجهاز', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(st == null ? 'عن بعد من GitHub' : (st.otaAvailable ? 'يتوفر الإصدار ${st.otaLatest}' : 'الإصدار ${st.firmware}')),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FirmwareScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.solar_power_outlined),
                  title: const Text('الطاقة الشمسية والبطارية', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('حساس INA219 ووضع التوفير'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PowerScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.calendar_month_outlined),
                  title: const Text('الموسم ومراحل النمو', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('المحصول وتاريخ الزراعة وسجل الحصاد'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SeasonScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.receipt_long_outlined),
                  title: const Text('الاستهلاك والتكلفة', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('تقرير يومي وشهري وتصدير PDF'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.local_florist_outlined),
                  title: const Text('طبيب النبات', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('محرك التشخيص ومفتاح الذكاء الاصطناعي'),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DoctorSettingsScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.info_outline_rounded),
                  title: const Text('معلومات وحدة التحكم', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(st == null
                      ? '—'
                      : 'الإصدار ${st.firmware} · يعمل منذ ${_uptime(st.uptime)}'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const IconBubble(Icons.restart_alt_rounded, color: AppColors.amber, bg: AppColors.amberSoft),
                  title: const Text('إعادة تشغيل وحدة التحكم', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    final ok = await _confirm(context, 'إعادة تشغيل وحدة التحكم؟ ستتوقف كل المضخات مؤقتاً.');
                    if (ok && context.mounted) showResult(context, await c.reboot());
                  },
                ),
                if (p != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const IconBubble(Icons.delete_outline_rounded, color: AppColors.red, bg: AppColors.redSoft),
                    title: const Text('حذف المزرعة من التطبيق', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.red)),
                    onTap: () async {
                      final ok = await _confirm(context, 'حذف "${p.name}" من هذا الجوال؟ لن يتأثر الجهاز نفسه.');
                      if (ok) await c.removeFarm(p);
                    },
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 20),
            const Center(
              child: Text('مزرعة سبارك الذكية · الإصدار 1.0.0', style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  static String _t(dynamic h, dynamic m) =>
      '${((h as num?) ?? 0).toInt().toString().padLeft(2, '0')}:${((m as num?) ?? 0).toInt().toString().padLeft(2, '0')}';

  static String _uptime(int s) {
    if (s < 3600) return '${s ~/ 60} دقيقة';
    if (s < 86400) return '${s ~/ 3600} ساعة';
    return '${s ~/ 86400} يوم';
  }

  Widget _tile(BuildContext context, IconData icon, String title, String sub,
      {Color color = AppColors.green, Color bg = AppColors.greenSoft}) {
    return ListTile(
      leading: IconBubble(icon, color: color, bg: bg),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(sub),
      trailing: const Icon(Icons.chevron_left_rounded),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AutomationScreen())),
    );
  }

  Widget _switchTile(BuildContext context, IconData icon, String title, String sub, bool value,
      Future<Map<String, dynamic>> Function(bool) onChanged) {
    return ListTile(
      leading: IconBubble(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(sub),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AutomationScreen())),
      trailing: Switch(
        value: value,
        onChanged: (v) async {
          final r = await onChanged(v);
          if (context.mounted) showResult(context, r);
        },
      ),
    );
  }

  Future<bool> _confirm(BuildContext context, String msg) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(msg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(90, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _editNtfy(BuildContext context) async {
    final c = FarmScope.read(context);
    final ctl = TextEditingController(text: (c.section('net')['ntfyTopic'] ?? '').toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إشعارات الجوال (ntfy)'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
            '1) ثبّت تطبيق ntfy من المتجر.\n2) اختر اسم قناة سري وصعب التخمين (مثال: spark-farm-8k2q).\n'
            '3) اشترك بنفس الاسم في تطبيق ntfy واكتبه هنا.\nسيرسل الجهاز التنبيهات المهمة مباشرة حتى لو كان هذا التطبيق مغلقاً.',
            style: TextStyle(fontSize: 13, height: 1.6),
          ),
          const SizedBox(height: 12),
          TextField(controller: ctl, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'spark-farm-xxxx')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(90, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final r = await c.saveConfig({'net': {'ntfyTopic': ctl.text.trim()}});
      if (context.mounted) showResult(context, r);
    }
    ctl.dispose();
  }
}

