import 'package:flutter/material.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key});

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  int zone = 1;
  double ecRef = 1.413;
  String? busy;

  Future<void> _cal(String key, Map<String, dynamic> args) async {
    setState(() => busy = key);
    final r = await FarmScope.read(context).calibrate(args);
    if (!mounted) return;
    setState(() => busy = null);
    showResult(context, r);
  }

  Widget _btn(String key, String label, Map<String, dynamic> args, {Color color = AppColors.green}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size.fromHeight(46)),
            onPressed: busy != null ? null : () => _cal(key, args),
            child: busy == key
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : Text(label, style: const TextStyle(fontSize: 14)),
          ),
        ),
      );

  Widget _step(String n, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 11, backgroundColor: AppColors.greenSoft, child: Text(n, style: const TextStyle(fontSize: 12, color: AppColors.green))),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 13, height: 1.5))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final st = FarmScope.of(context).state;
    return Scaffold(
      appBar: AppBar(title: const Text('معايرة الحساسات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
        children: [
          SectionTitle(Icons.grass_rounded, 'رطوبة التربة'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ChoicePills<int>(values: const [1, 2, 3], selected: zone, label: (z) => 'القطاع $z', onSelected: (z) => setState(() => zone = z)),
              const SizedBox(height: 12),
              Text('القراءة الحالية: ${fmt(st?.soilOf(zone - 1), 0)}%', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _step('1', 'أخرج الحساس وجففه واتركه في الهواء ثم اضغط "جاف".'),
              _step('2', 'اغمس الحساس في كوب ماء حتى الخط المرسوم ثم اضغط "مبلل".'),
              const SizedBox(height: 6),
              Row(children: [
                _btn('dry', 'جاف (0%)', {'sensor': 'soil', 'zone': zone, 'point': 'dry'}, color: const Color(0xFF8A5A2B)),
                _btn('wet', 'مبلل (100%)', {'sensor': 'soil', 'zone': zone, 'point': 'wet'}, color: AppColors.blue),
              ]),
            ]),
          ),
          SectionTitle(Icons.science_outlined, 'حساس pH'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('القراءة الحالية: ${fmt(st?.ph, 2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _step('1', 'اشطف المجس بماء مقطر وضعه في محلول pH 7 وانتظر دقيقة حتى تستقر القراءة ثم اضغط "pH 7".'),
              _step('2', 'اشطفه مجدداً وضعه في محلول pH 4 وانتظر ثم اضغط "pH 4".'),
              const SizedBox(height: 6),
              Row(children: [
                _btn('ph7', 'pH 7', {'sensor': 'ph', 'point': 7}),
                _btn('ph4', 'pH 4', {'sensor': 'ph', 'point': 4}, color: const Color(0xFF7B4FA6)),
              ]),
            ]),
          ),
          SectionTitle(Icons.bolt_rounded, 'حساس الموصلية EC'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('القراءة الحالية: ${fmt(st?.ec, 2)} mS/cm', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _step('1', 'ضع المجس ومجس الحرارة DS18B20 في محلول معايرة معروف (عادة 1.413 mS/cm) وانتظر دقيقة.'),
              NumberStepper(label: 'قيمة المحلول', value: ecRef, step: 0.001, min: 0.1, max: 20, decimals: 3, unit: 'mS', onChanged: (v) => setState(() => ecRef = v)),
              Row(children: [_btn('ec', 'معايرة EC', {'sensor': 'ec', 'value': ecRef}, color: AppColors.amber)]),
            ]),
          ),
          SectionTitle(Icons.propane_tank_outlined, 'مستوى الخزان'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('المستوى الحالي: ${fmt(st?.level, 0)}%', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _step('1', 'عندما يكون الخزان فارغاً (أو عند أدنى مستوى مقبول) اضغط "فارغ".'),
              _step('2', 'بعد تعبئته بالكامل اضغط "ممتلئ".'),
              const SizedBox(height: 6),
              Row(children: [
                _btn('empty', 'فارغ', {'sensor': 'tank', 'point': 'empty'}, color: AppColors.muted),
                _btn('full', 'ممتلئ', {'sensor': 'tank', 'point': 'full'}, color: AppColors.blue),
              ]),
            ]),
          ),
        ],
      ),
    );
  }
}
