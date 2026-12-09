import 'package:flutter/material.dart';

import '../models/farm_profile.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../services/share_code.dart';
import '../widgets/common.dart';

/// إضافة مزرعة أو تعديل بيانات اتصالها
class ConnectScreen extends StatefulWidget {
  final bool isFirst;
  final FarmProfile? edit;
  const ConnectScreen({super.key, this.isFirst = false, this.edit});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _form = GlobalKey<FormState>();
  late ConnMode mode;
  late final TextEditingController name, deviceId, host, port, user, pass, localHost, token;
  bool tls = true;
  bool showPass = false;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    mode = e?.mode == ConnMode.demo ? ConnMode.cloud : (e?.mode ?? ConnMode.cloud);
    name = TextEditingController(text: e?.name ?? 'مزرعة سبارك');
    deviceId = TextEditingController(text: e?.deviceId ?? '');
    host = TextEditingController(text: e?.host ?? '');
    port = TextEditingController(text: '${e?.port ?? 8883}');
    user = TextEditingController(text: e?.username ?? '');
    pass = TextEditingController(text: e?.password ?? '');
    localHost = TextEditingController(text: e?.localHost ?? '192.168.4.1');
    token = TextEditingController(text: e?.token ?? 'spark1234');
    tls = e?.tls ?? true;
  }

  @override
  void dispose() {
    for (final c in [name, deviceId, host, port, user, pass, localHost, token]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final c = FarmScope.read(context);
    final p = widget.edit ?? FarmProfile(id: DateTime.now().millisecondsSinceEpoch.toString(), name: '');
    p
      ..name = name.text.trim()
      ..mode = mode
      ..deviceId = deviceId.text.trim()
      ..host = host.text.trim()
      ..port = int.tryParse(port.text.trim()) ?? 8883
      ..username = user.text.trim()
      ..password = pass.text
      ..tls = tls
      ..localHost = localHost.text.trim()
      ..token = token.text.trim();
    if (widget.edit != null) {
      await c.updateFarm(p);
    } else {
      await c.addFarm(p);
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _importCode() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('دخول برمز مشاركة'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(hintText: 'SPARK1:...'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('دخول')),
        ],
      ),
    );
    ctrl.dispose();
    if (code == null || !mounted) return;
    final p = ShareCode.decode(code);
    if (p == null) {
      showResult(context, {'ok': false, 'msg': 'الرمز غير صالح — انسخه كاملاً كما وصلك'});
      return;
    }
    await FarmScope.read(context).addFarm(p);
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _demo() async {
    final c = FarmScope.read(context);
    await c.addFarm(FarmProfile.demo());
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  String? _req(String? v) => (v == null || v.trim().isEmpty) ? 'هذا الحقل مطلوب' : null;

  @override
  Widget build(BuildContext context) {
    final editing = widget.edit != null;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: widget.isFirst && !Navigator.of(context).canPop() ? null : AppBar(backgroundColor: Colors.white),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            children: [
              const IconBubble(Icons.spa_rounded, size: 64),
              const SizedBox(height: 20),
              Text(editing ? 'تعديل الاتصال' : (widget.isFirst ? 'أهلاً بك' : 'إضافة مزرعة'),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              const Text('اربط التطبيق بوحدة التحكم ESP32 في مزرعتك',
                  style: TextStyle(fontSize: 15, color: AppColors.muted)),
              const SizedBox(height: 24),
              _label('اسم المزرعة'),
              TextFormField(controller: name, validator: _req),
              const SizedBox(height: 18),
              _label('طريقة الاتصال'),
              PillSegments(
                labels: const ['عبر الإنترنت', 'شبكة محلية'],
                icons: const [Icons.public, Icons.wifi],
                selected: mode == ConnMode.cloud ? 0 : 1,
                onChanged: (i) => setState(() => mode = i == 0 ? ConnMode.cloud : ConnMode.local),
              ),
              const SizedBox(height: 10),
              _hint(mode == ConnMode.cloud
                  ? 'تحكم من أي مكان في العالم عبر خادم MQTT سحابي (مثل HiveMQ Cloud المجاني). أدخل نفس البيانات المكتوبة في بوابة إعداد الجهاز.'
                  : 'تحكم لاسلكي بدون إنترنت: اتصل بنفس شبكة المزرعة واكتب عنوان IP الظاهر على شاشة الجهاز، أو اتصل بشبكة SPARK-FARM-xxxx واستخدم 192.168.4.1'),
              const SizedBox(height: 16),
              if (mode == ConnMode.cloud) ...[
                _label('معرّف الجهاز (Device ID)'),
                TextFormField(
                  controller: deviceId,
                  validator: _req,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(hintText: 'farm-a1b2c3 (يظهر على شاشة LCD)'),
                ),
                const SizedBox(height: 14),
                _label('خادم MQTT'),
                TextFormField(
                  controller: host,
                  validator: _req,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(hintText: 'xxxxxxxx.s1.eu.hivemq.cloud'),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _label('المنفذ'),
                      TextFormField(
                        controller: port,
                        keyboardType: TextInputType.number,
                        textDirection: TextDirection.ltr,
                        validator: (v) => int.tryParse(v ?? '') == null ? 'رقم غير صالح' : null,
                      ),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تشفير TLS', style: TextStyle(fontWeight: FontWeight.w600)),
                      value: tls,
                      onChanged: (v) => setState(() => tls = v),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                _label('اسم المستخدم'),
                TextFormField(controller: user, textDirection: TextDirection.ltr),
                const SizedBox(height: 14),
                _label('كلمة المرور'),
                TextFormField(
                  controller: pass,
                  obscureText: !showPass,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    suffixIcon: IconButton(
                      icon: Icon(showPass ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => showPass = !showPass),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _label('رمز الدخول (المالك: مفتاح API، أو رمز المستخدم)'),
                TextFormField(controller: token, textDirection: TextDirection.ltr, obscureText: !showPass),
              ] else ...[
                _label('عنوان الجهاز (IP)'),
                TextFormField(
                  controller: localHost,
                  validator: _req,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(hintText: '192.168.1.50'),
                ),
                const SizedBox(height: 14),
                _label('مفتاح التحكم المحلي (API Token)'),
                TextFormField(controller: token, validator: _req, textDirection: TextDirection.ltr),
              ],
              const SizedBox(height: 28),
              FilledButton(onPressed: _save, child: Text(editing ? 'حفظ وإعادة الاتصال' : 'دخول')),
              if (!editing) ...[
                const SizedBox(height: 14),
                AppCard(
                  color: AppColors.blueSoft,
                  onTap: _importCode,
                  child: const Row(children: [
                    Icon(Icons.qr_code_2_rounded, color: AppColors.blue),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('دخول برمز مشاركة', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.blue)),
                        Text('ألصق الرمز الذي أرسله لك مالك المزرعة', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
                AppCard(
                  color: AppColors.greenSoft,
                  onTap: _demo,
                  child: const Row(children: [
                    Icon(Icons.play_circle_outline, color: AppColors.green),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('تجربة بدون جهاز', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.green)),
                        Text('وضع تجريبي يحاكي مزرعة كاملة لعرض التطبيق', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 14),
                AppCard(
                  child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.info_outline, color: AppColors.blue),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'أكثر من مزرعة؟ بعد الدخول تضيف مزارع أخرى وتبدّل بينها في أي وقت من الإعدادات.',
                        style: TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5),
                      ),
                    ),
                  ]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, right: 4),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      );

  Widget _hint(String t) => Text(t, style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5));
}
