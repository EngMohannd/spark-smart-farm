import 'package:flutter/material.dart';

import '../../services/crop_doctor_ai.dart';
import '../../services/diagnosis_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// إعدادات طبيب النبات: محرك التشخيص ومفتاح الخدمة السحابية (OpenRouter أو أي خدمة متوافقة مع OpenAI)
class DoctorSettingsScreen extends StatefulWidget {
  const DoctorSettingsScreen({super.key});

  @override
  State<DoctorSettingsScreen> createState() => _DoctorSettingsScreenState();
}

class _DoctorSettingsScreenState extends State<DoctorSettingsScreen> {
  DoctorSettings? s;
  final _key = TextEditingController();
  final _model = TextEditingController();
  final _base = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  bool? _modelOk;

  static const _models = ['openai/gpt-4o-mini', 'openai/gpt-4o', 'google/gemini-2.0-flash-001'];

  @override
  void initState() {
    super.initState();
    DoctorSettings.load().then((v) {
      _key.text = v.apiKey;
      _model.text = v.model;
      _base.text = v.baseUrl;
      if (mounted) setState(() => s = v);
    });
    DiagnosisService.instance.ensureLoaded().then((ok) {
      if (mounted) setState(() => _modelOk = ok);
    });
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    _base.dispose();
    super.dispose();
  }

  DoctorSettings _current() => DoctorSettings(
        apiKey: _key.text,
        model: _model.text.trim().isEmpty ? 'openai/gpt-4o-mini' : _model.text.trim(),
        baseUrl: _base.text.trim().isEmpty ? 'https://openrouter.ai/api/v1' : _base.text.trim(),
        engine: s!.engine,
      );

  Future<void> _save() async {
    await _current().save();
    if (mounted) {
      showResult(context, {'ok': true}, okText: 'حُفظت إعدادات طبيب النبات');
      Navigator.pop(context);
    }
  }

  Future<void> _test() async {
    setState(() => _busy = true);
    try {
      await CropDoctorAi.instance.test(_current());
      if (mounted) showResult(context, {'ok': true}, okText: 'الاتصال بالخدمة يعمل والمفتاح صالح');
    } catch (e) {
      if (mounted) showResult(context, {'ok': false, 'msg': 'فشل الاختبار: ${'$e'.replaceFirst('Exception: ', '')}'});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = s;
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات طبيب النبات')),
      body: st == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              children: [
                SectionTitle(Icons.hub_outlined, 'محرك التشخيص'),
                PillSegments(
                  labels: doctorEngineNames,
                  selected: st.engine.index,
                  onChanged: (i) => setState(() => st.engine = DoctorEngine.values[i]),
                ),
                const SizedBox(height: 8),
                Text(
                  switch (st.engine) {
                    DoctorEngine.auto => 'يستخدم التشخيص السحابي عند توفر الإنترنت والمفتاح، ويرجع تلقائياً للنموذج على الجهاز عند انقطاعه.',
                    DoctorEngine.cloud => 'التشخيص السحابي فقط: أدق ويقرأ ظروف المزرعة ويقترح إجراءات، لكنه يحتاج إنترنت.',
                    DoctorEngine.offline => 'التشخيص على الجهاز فقط بنموذج TFLite، دون إرسال الصور لأي خادم.',
                  },
                  style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Icon(_modelOk == true ? Icons.check_circle : Icons.info_outline,
                      size: 18, color: _modelOk == true ? AppColors.green : AppColors.amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _modelOk == null
                          ? 'جارٍ فحص النموذج المحلي...'
                          : (_modelOk! ? 'النموذج المحلي plant_disease.tflite موجود' : 'النموذج المحلي غير موجود — التشخيص دون إنترنت تجريبي فقط'),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ]),
                SectionTitle(Icons.cloud_outlined, 'التشخيص السحابي'),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    TextField(
                      controller: _key,
                      obscureText: _hide,
                      onChanged: (_) => setState(() {}),
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'مفتاح API',
                        hintText: 'sk-or-v1-...',
                        suffixIcon: IconButton(
                          icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _hide = !_hide),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _model,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'النموذج'),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: _models
                          .map((m) => ActionChip(
                                label: Text(m.split('/').last, style: const TextStyle(fontSize: 12)),
                                onPressed: () => setState(() => _model.text = m),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _base,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'عنوان الخدمة', helperText: 'OpenRouter افتراضياً، أو أي خدمة متوافقة مع OpenAI'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _busy || _key.text.trim().isEmpty ? null : _test,
                      icon: _busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.network_check_rounded),
                      label: const Text('اختبار المفتاح'),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                const AppCard(
                  color: AppColors.blueSoft,
                  child: Text(
                    'احصل على المفتاح من openrouter.ai ← Keys. تكلفة التشخيص الواحد بنموذج gpt-4o-mini أقل من سنت تقريباً. '
                    'يُحفظ المفتاح على هذا الجوال فقط، وتُرسل الصورة وقراءات الحساسات إلى الخدمة عند كل تشخيص سحابي.',
                    style: TextStyle(fontSize: 13, height: 1.6),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(onPressed: _save, child: const Text('حفظ')),
              ],
            ),
    );
  }
}
