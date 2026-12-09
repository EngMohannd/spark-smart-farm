import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// رسائل SMS عبر وحدة SIM800L: الحالة والأرقام والرمز والتقرير اليومي
class GsmScreen extends StatefulWidget {
  const GsmScreen({super.key});

  @override
  State<GsmScreen> createState() => _GsmScreenState();
}

class _GsmScreenState extends State<GsmScreen> {
  Map<String, dynamic>? draft;
  final phones = List.generate(3, (_) => TextEditingController());
  final pin = TextEditingController();
  bool saving = false;

  @override
  void dispose() {
    for (final c in phones) {
      c.dispose();
    }
    pin.dispose();
    super.dispose();
  }

  void _init(Map<String, dynamic> cfg) {
    draft = jsonDecode(jsonEncode(cfg)) as Map<String, dynamic>;
    final ph = (draft!['phones'] as List?) ?? const [];
    for (var i = 0; i < 3; i++) {
      phones[i].text = i < ph.length ? '${ph[i]}' : '';
    }
  }

  Future<void> _save(FarmController c) async {
    final p = pin.text.trim();
    if (p.isNotEmpty && (p.length < 4 || p.contains(' '))) {
      showResult(context, {'ok': false, 'msg': 'الرمز السري 4 خانات على الأقل وبدون مسافات'});
      return;
    }
    setState(() => saving = true);
    final patch = <String, dynamic>{
      'en': draft!['en'] == true,
      'minSev': draft!['minSev'] ?? 2,
      'maxPerHour': draft!['maxPerHour'] ?? 10,
      'daily': draft!['daily'] == true,
      'dailyH': draft!['dailyH'] ?? 19,
      'phones': phones.map((e) => e.text.replaceAll(' ', '').trim()).toList(),
      if (p.isNotEmpty) 'pin': p,
    };
    final r = await c.saveConfig({'gsm': patch});
    if (!mounted) return;
    setState(() => saving = false);
    showResult(context, r);
    if (r['ok'] == true) pin.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final cfg = c.section('gsm');
    if (draft == null && cfg.isNotEmpty) _init(cfg);

    return Scaffold(
      appBar: AppBar(title: const Text('رسائل SMS')),
      bottomNavigationBar: draft == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FilledButton(
                  onPressed: saving ? null : () => _save(c),
                  child: saving
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : const Text('حفظ'),
                ),
              ),
            ),
      body: draft == null
          ? const EmptyState(icon: Icons.cloud_sync_outlined, title: 'بانتظار إعدادات الجهاز', subtitle: 'حدّث برنامج ESP32 للإصدار 1.3 أو أحدث')
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              children: [
                if (st != null && st.gsmEnabled)
                  AppCard(
                    child: Row(children: [
                      Icon(
                        st.gsmRegistered ? Icons.signal_cellular_alt_rounded : Icons.signal_cellular_connected_no_internet_0_bar_rounded,
                        color: st.gsmRegistered ? AppColors.green : AppColors.red,
                        size: 32,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            !st.gsmUp ? 'الوحدة لا تستجيب' : (st.gsmRegistered ? 'متصلة بالشبكة' : 'تبحث عن شبكة'),
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                          ),
                          Text('الإشارة ${st.gsmCsq < 0 ? '—' : '${st.gsmCsq}/31'} · أُرسل اليوم ${st.smsSentToday}',
                              style: const TextStyle(color: AppColors.muted)),
                        ]),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final r = await c.send({'cmd': 'sms_test'});
                          if (context.mounted) showResult(context, r);
                        },
                        child: const Text('رسالة تجربة'),
                      ),
                    ]),
                  ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تفعيل وحدة الرسائل', style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: const Text('SIM800L على GPIO19 و GPIO12'),
                      value: draft!['en'] == true,
                      onChanged: (v) => setState(() => draft!['en'] = v),
                    ),
                    const Divider(),
                    const Text('الأرقام المصرّح لها', style: TextStyle(fontWeight: FontWeight.w800)),
                    const Text('تصلها التنبيهات، ويُقبل منها التحكم فقط', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    for (var i = 0; i < 3; i++)
                      TextField(
                        controller: phones[i],
                        keyboardType: TextInputType.phone,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(labelText: 'رقم ${i + 1}', hintText: '+970599000000'),
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: pin,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'الرمز السري للأوامر',
                        helperText: draft!['pinSet'] == true ? 'يوجد رمز محفوظ — اتركه فارغاً لعدم تغييره' : 'الافتراضي 1234 — غيّره',
                      ),
                    ),
                  ]),
                ),
                SectionTitle(Icons.notifications_active_outlined, 'التنبيهات والتقرير'),
                AppCard(
                  child: Column(children: [
                    PillSegments(
                      labels: const ['التنبيهات والحرجة', 'الحرجة فقط'],
                      selected: (draft!['minSev'] ?? 2) == 1 ? 0 : 1,
                      onChanged: (i) => setState(() => draft!['minSev'] = i == 0 ? 1 : 2),
                    ),
                    NumberStepper(
                      label: 'حد الرسائل بالساعة',
                      value: ((draft!['maxPerHour'] ?? 10) as num).toDouble(),
                      min: 1,
                      max: 30,
                      onChanged: (v) => setState(() => draft!['maxPerHour'] = v.round()),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تقرير يومي بالرسائل', style: TextStyle(fontWeight: FontWeight.w700)),
                      value: draft!['daily'] == true,
                      onChanged: (v) => setState(() => draft!['daily'] = v),
                    ),
                    if (draft!['daily'] == true)
                      NumberStepper(
                        label: 'ساعة التقرير',
                        value: ((draft!['dailyH'] ?? 19) as num).toDouble(),
                        min: 0,
                        max: 23,
                        unit: ':00',
                        onChanged: (v) => setState(() => draft!['dailyH'] = v.round()),
                      ),
                  ]),
                ),
                SectionTitle(Icons.sms_outlined, 'أوامر الرسائل'),
                const AppCard(
                  color: AppColors.blueSoft,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('أرسل من رقم مصرّح: الرمز ثم الأمر', style: TextStyle(fontWeight: FontWeight.w800)),
                    SizedBox(height: 6),
                    Text('1234 حالة   ← قراءات المزرعة\n'
                        '1234 ري 2 15   ← ري القطاع 2 لمدة 15 دقيقة\n'
                        '1234 ايقاف   ← إيقاف كل الري\n'
                        '1234 مروحة تشغيل / ايقاف\n'
                        '1234 تلقائي   ← إعادة كل الأجهزة للأتمتة',
                        style: TextStyle(height: 1.8)),
                    SizedBox(height: 6),
                    Text('تعمل الرسائل دون إنترنت. تُقبل الأوامر بالإنجليزية أيضاً: STATUS, IRR, STOP, FAN ON, AUTO',
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
              ],
            ),
    );
  }
}
