import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/disease_kb.dart';
import '../../models/farm_state.dart';
import '../../services/crop_doctor_ai.dart';
import '../../services/diagnosis_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'diagnosis_analysis_screen.dart';
import 'doctor_settings_screen.dart';

class DiagnosisCameraScreen extends StatefulWidget {
  const DiagnosisCameraScreen({super.key});

  @override
  State<DiagnosisCameraScreen> createState() => _DiagnosisCameraScreenState();
}

class _DiagnosisCameraScreenState extends State<DiagnosisCameraScreen> {
  String crop = 'طماطم';
  String part = 'ورقة';
  int zone = 0; // 0 = بدون تحديد
  DoctorSettings? doc;
  List<ScanRecord> recent = [];
  DateTime? reminder;
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final h = await DiagnosisService.instance.history();
    final r = await DiagnosisService.instance.reminder();
    final ds = await DoctorSettings.load();
    if (mounted) {
      setState(() {
        recent = h;
        reminder = r;
        doc = ds;
      });
    }
  }

  Future<void> _pick(ImageSource src) async {
    try {
      final x = await _picker.pickImage(source: src, maxWidth: 1600, imageQuality: 92);
      if (x == null || !mounted) return;
      final bytes = await x.readAsBytes();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => DiagnosisAnalysisScreen(bytes: bytes, crop: crop, part: part, zone: zone == 0 ? null : zone)),
      );
      _loadHistory();
    } catch (e) {
      if (mounted) showResult(context, {'ok': false, 'msg': 'تعذر فتح الكاميرا: $e'});
    }
  }

  @override
  Widget build(BuildContext context) {
    final due = reminder != null && DateTime.now().isAfter(reminder!);
    return Scaffold(
      appBar: AppBar(
        title: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('تشخيص أمراض النبات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text('مدعوم بالذكاء الاصطناعي', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [
          IconButton(
            tooltip: 'إعدادات طبيب النبات',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const DoctorSettingsScreen()));
              _loadHistory();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          if (due)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppCard(
                color: AppColors.amberSoft,
                child: Row(children: [
                  const Icon(Icons.alarm, color: AppColors.amber),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('حان وقت إعادة فحص النبات المعالج للمقارنة', style: TextStyle(fontWeight: FontWeight.w700))),
                  TextButton(
                    onPressed: () async {
                      await DiagnosisService.instance.setReminder(null);
                      _loadHistory();
                    },
                    child: const Text('تم'),
                  ),
                ]),
              ),
            ),
          if (doc != null) _engineBanner(doc!),
          ChoicePills<String>(
            values: const ['طماطم', 'خيار', 'فلفل', 'باذنجان', 'بطاطا', 'فراولة'],
            selected: crop,
            label: (s) => s,
            onSelected: (s) => setState(() => crop = s),
          ),
          const SizedBox(height: 10),
          PillSegments(
            labels: const ['ورقة', 'ثمرة', 'ساق'],
            selected: ['ورقة', 'ثمرة', 'ساق'].indexOf(part),
            onChanged: (i) => setState(() => part = ['ورقة', 'ثمرة', 'ساق'][i]),
          ),
          const SizedBox(height: 10),
          PillSegments(
            labels: const ['بدون قطاع', 'القطاع 1', 'القطاع 2', 'القطاع 3'],
            selected: zone,
            onChanged: (i) => setState(() => zone = i),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => _pick(ImageSource.camera),
            child: Container(
              height: 300,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF1C2A22), Color(0xFF2C4436)],
                ),
                borderRadius: BorderRadius.circular(26),
              ),
              child: Stack(children: [
                Center(
                  child: Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white70, width: 2.5),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: const Icon(Icons.eco_outlined, color: Colors.white24, size: 90),
                  ),
                ),
                const Positioned(
                  bottom: 18,
                  left: 0,
                  right: 0,
                  child: Text('قرّب الورقة داخل الإطار ثم اضغط للتصوير',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          const Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _Tip(Icons.wb_sunny_outlined, 'إضاءة جيدة'),
            _Tip(Icons.eco_outlined, 'ورقة واحدة'),
            _Tip(Icons.center_focus_strong_outlined, 'صورة واضحة'),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                onPressed: () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('المعرض'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('التقط صورة'),
              ),
            ),
          ]),
          if (recent.isNotEmpty) ...[
            SectionTitle(Icons.history_rounded, 'آخر الفحوصات'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                children: recent.take(5).map((r) {
                  final d = diseases.where((x) => x.key == r.diseaseKey).firstOrNull;
                  final healthy = r.diseaseKey == 'healthy' || (d?.healthy ?? false);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: IconBubble(
                      healthy ? Icons.check_circle_outline : Icons.coronavirus_outlined,
                      color: healthy ? AppColors.green : AppColors.red,
                      bg: healthy ? AppColors.greenSoft : AppColors.redSoft,
                    ),
                    title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${agoLabel(DateTime.now().difference(r.at).inSeconds)} · ${r.crop}'
                        '${r.zone != null ? ' · ق${r.zone}' : ''}${r.cloud ? ' · سحابي' : ''}'),
                    trailing: Text('${(r.confidence * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w800)),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

extension on _DiagnosisCameraScreenState {
  Widget _engineBanner(DoctorSettings d) {
    final cloud = d.engine != DoctorEngine.offline && d.cloudReady;
    final text = switch ((d.engine, d.cloudReady)) {
      (DoctorEngine.offline, _) => 'التشخيص دون إنترنت على الجهاز',
      (_, true) => 'التشخيص السحابي مفعّل (${d.model.split('/').last}) مع قراءات المزرعة',
      (DoctorEngine.cloud, false) => 'التشخيص السحابي يحتاج مفتاحاً — اضغط لإضافته',
      _ => 'دون إنترنت حالياً — أضف مفتاحاً لتفعيل التشخيص السحابي الأدق',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const DoctorSettingsScreen()));
          _loadHistory();
        },
        child: AppCard(
          color: cloud ? AppColors.blueSoft : AppColors.greenSoft,
          child: Row(children: [
            Icon(cloud ? Icons.cloud_done_outlined : Icons.phone_android_rounded, color: cloud ? AppColors.blue : AppColors.green),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            const Icon(Icons.chevron_left_rounded, color: AppColors.muted),
          ]),
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Tip(this.icon, this.text);

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: AppColors.green),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      ]);
}
