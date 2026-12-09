import 'package:flutter/material.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// وصفات جاهزة تقريبية (يُنصح بمراجعة مهندس زراعي حسب مرحلة النمو وجودة المياه)
const _presets = [
  ('طماطم', 2.5, 5.8, 6.3),
  ('خيار', 2.0, 5.8, 6.2),
  ('فلفل', 2.2, 5.8, 6.3),
  ('فراولة', 1.6, 5.6, 6.2),
  ('خس', 1.2, 5.8, 6.5),
  ('أعشاب', 1.4, 5.8, 6.5),
];

class FertigationScreen extends StatefulWidget {
  const FertigationScreen({super.key});

  @override
  State<FertigationScreen> createState() => _FertigationScreenState();
}

class _FertigationScreenState extends State<FertigationScreen> {
  Map<String, dynamic>? draft; // نسخة قابلة للتعديل من وصفة التسميد
  String dosePump = 'A';
  double doseMl = 5;
  bool saving = false;

  Map<String, dynamic> _fert(FarmController c) => draft ?? Map<String, dynamic>.from(c.section('fert'));

  double _v(Map<String, dynamic> f, String k, double def) => (f[k] as num?)?.toDouble() ?? def;

  void _edit(FarmController c, String k, dynamic v) {
    setState(() {
      draft ??= Map<String, dynamic>.from(c.section('fert'));
      draft![k] = v;
    });
  }

  Future<void> _save(FarmController c) async {
    if (draft == null) return;
    setState(() => saving = true);
    final patch = Map<String, dynamic>.from(draft!)..remove('mode');
    final r = await c.saveConfig({'fert': patch});
    if (!mounted) return;
    setState(() {
      saving = false;
      if (r['ok'] == true) draft = null;
    });
    showResult(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final f = _fert(c);
    final mode = st?.fertMode ?? (f['mode'] as num?)?.toInt() ?? 0;
    final ecT = _v(f, 'ecTarget', 1.8);
    final phMin = _v(f, 'phMin', 5.8), phMax = _v(f, 'phMax', 6.5);
    final pumps = (f['pumpMlMin'] is List) ? (f['pumpMlMin'] as List).map((e) => (e as num).toDouble()).toList() : [60.0, 60.0, 60.0];

    return Scaffold(
      appBar: AppBar(title: const Text('التسميد الآلي')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
        children: [
          const Text('ضبط الموصلية EC وحموضة pH للمحلول المغذي تلقائياً', style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 14),
          PillSegments(
            labels: const ['متوقف', 'تلقائي', 'يدوي', 'حقن'],
            selected: mode.clamp(0, 3),
            onChanged: (m) async {
              final r = await c.setFertMode(m);
              if (context.mounted) showResult(context, r, okText: 'وضع التسميد: ${fertModeNames[m]}');
            },
          ),
          const SizedBox(height: 8),
          Text(
            switch (mode) {
              1 => 'يقيس EC و pH في خزان المحلول ويحقن سماد A و B أو خافض pH بجرعات صغيرة ثم يخلط وينتظر الاستقرار.',
              2 => 'لا حقن تلقائي — الجرعات من الأزرار أدناه فقط.',
              3 => 'يحقن السماد مباشرة في خط الري بنسبة ثابتة لكل لتر (يحتاج حساس تدفق) للقطاعات المفعّل لها التسميد.',
              _ => 'التسميد متوقف. مضخات الجرعات لن تعمل تلقائياً.',
            },
            style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _Gauge(title: 'الموصلية EC', unit: 'mS/cm', value: st?.ec, target: ecT, lo: ecT - _v(f, 'ecHyst', .15), hi: ecT + 0.6, max: 4, dec: 2)),
            const SizedBox(width: 12),
            Expanded(child: _Gauge(title: 'الحموضة pH', unit: '', value: st?.ph, target: (phMin + phMax) / 2, lo: phMin, hi: phMax, max: 14, dec: 1)),
          ]),
          const SizedBox(height: 12),
          AppCard(
            child: Column(children: [
              Row(children: [
                const IconBubble(Icons.science_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(fertStateNames[st?.fertState] ?? '—', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    Text('آخر إجراء: ${st?.fertLast ?? '—'}', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                  ]),
                ),
              ]),
              const Divider(height: 24),
              Row(children: [
                _mini('سماد A اليوم', '${fmt(st?.doseToday.elementAtOrNull(0), 0)} مل'),
                _mini('سماد B اليوم', '${fmt(st?.doseToday.elementAtOrNull(1), 0)} مل'),
                _mini('خافض pH', '${fmt(st?.doseToday.elementAtOrNull(2), 0)} مل'),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                _mini('الخزان', '${fmt(st?.level, 0)}%'),
                _mini('حرارة المحلول', '${fmt(st?.waterTemp)}°'),
                _mini('الخلاط', (st?.isOn('mixer') ?? false) ? 'يعمل' : 'متوقف'),
              ]),
            ]),
          ),
          SectionTitle(Icons.menu_book_outlined, 'وصفة المحلول',
              trailing: draft != null
                  ? TextButton(onPressed: () => setState(() => draft = null), child: const Text('تراجع'))
                  : null),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: _presets
                  .map((p) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ActionChip(
                          avatar: const Icon(Icons.eco_outlined, size: 18, color: AppColors.green),
                          label: Text(p.$1),
                          onPressed: () {
                            _edit(c, 'ecTarget', p.$2);
                            _edit(c, 'phMin', p.$3);
                            _edit(c, 'phMax', p.$4);
                          },
                        ),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            child: Column(children: [
              NumberStepper(label: 'EC المستهدف', value: ecT, step: 0.1, min: 0.2, max: 5, decimals: 1, unit: 'mS', onChanged: (v) => _edit(c, 'ecTarget', v)),
              NumberStepper(label: 'هامش EC', value: _v(f, 'ecHyst', .15), step: 0.05, min: 0.05, max: 1, decimals: 2, onChanged: (v) => _edit(c, 'ecHyst', v)),
              NumberStepper(label: 'pH الأدنى', value: phMin, step: 0.1, min: 4, max: 8, decimals: 1, onChanged: (v) => _edit(c, 'phMin', v)),
              NumberStepper(label: 'pH الأعلى', value: phMax, step: 0.1, min: 4, max: 8.5, decimals: 1, onChanged: (v) => _edit(c, 'phMax', v)),
              const Divider(),
              NumberStepper(label: 'نسبة سماد A', value: _v(f, 'ratioA', 1), step: 0.5, min: 0, max: 5, decimals: 1, onChanged: (v) => _edit(c, 'ratioA', v)),
              NumberStepper(label: 'نسبة سماد B', value: _v(f, 'ratioB', 1), step: 0.5, min: 0, max: 5, decimals: 1, onChanged: (v) => _edit(c, 'ratioB', v)),
              NumberStepper(label: 'حجم الجرعة', value: _v(f, 'doseMl', 5), step: 1, min: 1, max: 50, unit: 'مل', onChanged: (v) => _edit(c, 'doseMl', v)),
              NumberStepper(label: 'جرعة خافض pH', value: _v(f, 'phDoseMl', 2), step: 0.5, min: 0.5, max: 20, decimals: 1, unit: 'مل', onChanged: (v) => _edit(c, 'phDoseMl', v)),
              NumberStepper(label: 'الحقن لكل لتر', value: _v(f, 'injMlPerL', 2), step: 0.5, min: 0.5, max: 20, decimals: 1, unit: 'مل/ل', onChanged: (v) => _edit(c, 'injMlPerL', v)),
              NumberStepper(label: 'زمن الخلط', value: _v(f, 'mixSec', 60), step: 10, min: 10, max: 600, unit: 'ث', onChanged: (v) => _edit(c, 'mixSec', v.round())),
              NumberStepper(label: 'انتظار الاستقرار', value: _v(f, 'settleSec', 120), step: 30, min: 30, max: 1800, unit: 'ث', onChanged: (v) => _edit(c, 'settleSec', v.round())),
              NumberStepper(label: 'حد الأمان بالساعة', value: _v(f, 'maxMlHour', 200), step: 10, min: 10, max: 2000, unit: 'مل', onChanged: (v) => _edit(c, 'maxMlHour', v)),
            ]),
          ),
          if (draft != null) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: saving ? null : () => _save(c),
              child: saving ? const CircularProgressIndicator(color: Colors.white) : const Text('حفظ الوصفة في الجهاز'),
            ),
          ],
          SectionTitle(Icons.opacity_rounded, 'جرعة يدوية'),
          AppCard(
            child: Column(children: [
              PillSegments(
                labels: const ['سماد A', 'سماد B', 'خافض pH'],
                selected: ['A', 'B', 'PH'].indexOf(dosePump),
                onChanged: (i) => setState(() => dosePump = ['A', 'B', 'PH'][i]),
              ),
              NumberStepper(label: 'الكمية', value: doseMl, step: 1, min: 1, max: 200, unit: 'مل', onChanged: (v) => setState(() => doseMl = v)),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: st == null
                    ? null
                    : () async {
                        final r = await c.dose(dosePump, doseMl);
                        if (context.mounted) showResult(context, r);
                      },
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('ابدأ الجرعة'),
              ),
            ]),
          ),
          SectionTitle(Icons.speed_rounded, 'معايرة مضخات الجرعات'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text(
                'شغّل المضخة دقيقة كاملة في كوب مدرّج (جرعة يدوية = معدل المضخة الحالي) وسجّل الكمية الفعلية بالمل.',
                style: TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5),
              ),
              for (var i = 0; i < 3; i++)
                NumberStepper(
                  label: ['مضخة A', 'مضخة B', 'مضخة pH'][i],
                  value: pumps.elementAtOrNull(i) ?? 60.0,
                  step: 1,
                  min: 5,
                  max: 500,
                  unit: 'مل/د',
                  onChanged: (v) {
                    final l = List<double>.from(pumps);
                    while (l.length < 3) {
                      l.add(60.0);
                    }
                    l[i] = v;
                    _edit(c, 'pumpMlMin', l);
                  },
                ),
            ]),
          ),
          const SizedBox(height: 16),
          const AppCard(
            color: AppColors.amberSoft,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.health_and_safety_outlined, color: AppColors.amber),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'الأمان: لا تُحقن أي جرعة إذا كان الخزان شبه فارغ، ولكل مضخة حد أقصى بالساعة، ولا تتجاوز الدفعة الواحدة 3 دقائق. '
                  'لا يوجد رافع pH تلقائي؛ ستصلك رسالة إذا انخفض pH.',
                  style: TextStyle(fontSize: 13, height: 1.5),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _mini(String label, String value) => Expanded(
        child: Column(children: [
          Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted), textAlign: TextAlign.center),
        ]),
      );
}

class _Gauge extends StatelessWidget {
  final String title, unit;
  final double? value;
  final double target, lo, hi, max;
  final int dec;
  const _Gauge({required this.title, required this.unit, required this.value, required this.target, required this.lo, required this.hi, required this.max, this.dec = 1});

  @override
  Widget build(BuildContext context) {
    final v = value;
    final ok = v != null && v >= lo && v <= hi;
    final color = v == null ? AppColors.muted : (ok ? AppColors.green : AppColors.amber);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fmt(v, dec), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: color)),
          const SizedBox(width: 4),
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(unit, style: const TextStyle(color: AppColors.muted))),
        ]),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (ctx, box) {
          final w = box.maxWidth;
          double x(double val) => (val / max).clamp(0.0, 1.0) * w;
          return SizedBox(
            height: 14,
            child: Stack(children: [
              Positioned.fill(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xFFE6EAE8), borderRadius: BorderRadius.circular(4)),
                ),
              ),
              Positioned(
                right: x(lo),
                width: (x(hi) - x(lo)).clamp(2.0, w),
                top: 4,
                bottom: 4,
                child: Container(decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(4))),
              ),
              if (v != null)
                Positioned(
                  right: (x(v) - 3).clamp(0.0, w - 6),
                  top: 0,
                  bottom: 0,
                  width: 6,
                  child: Container(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
                ),
            ]),
          );
        }),
        const SizedBox(height: 6),
        Text('الهدف ${target.toStringAsFixed(dec)}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      ]),
    );
  }
}
