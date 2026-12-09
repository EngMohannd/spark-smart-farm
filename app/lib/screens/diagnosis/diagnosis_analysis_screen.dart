import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../services/crop_doctor_ai.dart';
import '../../services/diagnosis_service.dart';
import '../../services/farm_controller.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'diagnosis_result_screen.dart';

class DiagnosisAnalysisScreen extends StatefulWidget {
  final Uint8List bytes;
  final String crop;
  final String part;
  final int? zone; // القطاع 1..3 أو null
  const DiagnosisAnalysisScreen({super.key, required this.bytes, required this.crop, required this.part, this.zone});

  @override
  State<DiagnosisAnalysisScreen> createState() => _DiagnosisAnalysisScreenState();
}

class _DiagnosisAnalysisScreenState extends State<DiagnosisAnalysisScreen> {
  static const _steps = [
    'رفع الصورة وقراءة حساسات المزرعة',
    'كشف المنطقة المصابة وتحليل الأعراض',
    'مطابقة المرض مع قاعدة العلاجات الموثقة',
    'ربط النتيجة بظروف المزرعة وكتابة خطة العلاج',
  ];
  double progress = 0;
  bool cancelled = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 60), (_) {
      if (progress < 0.95) setState(() => progress += (0.96 - progress) * 0.018);
    });
    _run();
  }

  Future<void> _run() async {
    final started = DateTime.now();
    try {
      final st = FarmScope.read(context).state;
      final snap = st == null ? null : FarmSnapshot.from(st, widget.zone);
      final out = await DiagnosisService.instance.analyze(widget.bytes, crop: widget.crop, part: widget.part, snap: snap);
      // نُبقي الشاشة ظاهرة لحظة حتى تكون الخطوات مفهومة للمستخدم
      final wait = const Duration(milliseconds: 2200) - DateTime.now().difference(started);
      if (wait > Duration.zero) await Future.delayed(wait);
      if (!mounted || cancelled) return;
      setState(() => progress = 1);
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted || cancelled) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => DiagnosisResultScreen(bytes: widget.bytes, output: out, crop: widget.crop, part: widget.part, zone: widget.zone),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showResult(context, {'ok': false, 'msg': 'تعذر التحليل: $e'});
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pct = (progress * 100).clamp(0, 100).round();
    return Scaffold(
      appBar: AppBar(
        title: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('جارٍ التحليل', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text('مدعوم بالذكاء الاصطناعي', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: AspectRatio(aspectRatio: 1.2, child: Image.memory(widget.bytes, fit: BoxFit.cover)),
          ),
          const SizedBox(height: 18),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.auto_awesome, color: AppColors.green),
                const SizedBox(width: 8),
                const Text('تحليل الذكاء الاصطناعي', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const Spacer(),
                Text('$pct%', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: AppColors.green)),
              ]),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(value: progress, minHeight: 8, color: AppColors.green, backgroundColor: AppColors.greenSoft),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < _steps.length; i++) _stepRow(i),
            ]),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.pop(context);
            },
            child: const Text('إلغاء التحليل', style: TextStyle(color: AppColors.red, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _stepRow(int i) {
    final stepAt = (i + 1) / (_steps.length + 1);
    final done = progress >= stepAt + 0.12;
    final active = !done && progress >= stepAt - 0.12;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        done
            ? const Icon(Icons.check_circle, color: AppColors.green, size: 22)
            : active
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                : const Icon(Icons.radio_button_unchecked, color: AppColors.border, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(_steps[i],
              style: TextStyle(fontWeight: active ? FontWeight.w800 : FontWeight.w500, color: done || active ? AppColors.text : AppColors.muted)),
        ),
      ]),
    );
  }
}
