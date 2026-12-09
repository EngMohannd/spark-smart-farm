import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../services/report_service.dart';
import '../services/season_store.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// تقرير الاستهلاك والتكلفة: من السجل اليومي في ESP32 + أسعار المستخدم + سجل الحصاد
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  int range = 7; // 7 أو 30
  List<DayRec>? all;
  CostPrices prices = CostPrices();
  List<HarvestEntry> harvest = [];
  String? error;
  bool exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _reload() async {
    setState(() {
      all = null;
      error = null;
    });
    await _load();
  }

  Future<void> _load() async {
    final c = FarmScope.read(context);
    final p = await CostPrices.load();
    final id = c.current?.id;
    final h = id == null ? <HarvestEntry>[] : await SeasonStore.instance.load(id);
    final d = await c.daylog(31);
    if (!mounted) return;
    setState(() {
      prices = p;
      harvest = h;
      all = d;
      if (d.isEmpty) error = 'لا يوجد سجل يومي بعد. حدّث برنامج ESP32 للإصدار 1.2 وانتظر حتى يُضبط الوقت عبر الإنترنت.';
    });
  }

  CostSummary? get summary {
    final a = all;
    if (a == null || a.isEmpty) return null;
    final days = a.length > range ? a.sublist(a.length - range) : a;
    final from = days.first.date;
    final h = harvest.where((e) => !e.date.isBefore(from)).toList();
    return CostSummary(days, prices, h);
  }

  Future<void> _export(FarmController c, CostSummary s) async {
    setState(() => exporting = true);
    try {
      final bytes = await ReportPdf.build(
        farmName: c.state?.name.isNotEmpty == true ? c.state!.name : (c.current?.name ?? 'مزرعة سبارك'),
        s: s,
        zoneNames: [for (var z = 0; z < 3; z++) c.zoneName(z)],
      );
      final d = DateTime.now();
      await Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: 'spark-farm-report-${d.year}-${d.month}-${d.day}.pdf');
    } catch (e) {
      if (mounted) showResult(context, {'ok': false, 'msg': 'تعذر إنشاء التقرير: $e'});
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final s = summary;
    final cur = prices.currency;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الاستهلاك والتكلفة'),
        actions: [
          IconButton(tooltip: 'الأسعار', icon: const Icon(Icons.price_change_outlined), onPressed: _editPrices),
          IconButton(tooltip: 'تحديث', icon: const Icon(Icons.refresh_rounded), onPressed: _reload),
        ],
      ),
      bottomNavigationBar: s == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FilledButton.icon(
                  onPressed: exporting ? null : () => _export(c, s),
                  icon: exporting
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('تصدير تقرير PDF ومشاركته'),
                ),
              ),
            ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : s == null
              ? EmptyState(icon: Icons.insert_chart_outlined, title: 'لا توجد بيانات', subtitle: error)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                  children: [
                    PillSegments(
                      labels: const ['آخر 7 أيام', 'آخر 30 يوماً'],
                      selected: range == 7 ? 0 : 1,
                      onChanged: (i) => setState(() => range = i == 0 ? 7 : 30),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      _stat('التكلفة الإجمالية', '${s.total.toStringAsFixed(0)} $cur', AppColors.green),
                      _stat('متوسط اليوم', '${s.avgPerDay.toStringAsFixed(1)} $cur', AppColors.text),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      _stat('الماء', '${(s.liters / 1000).toStringAsFixed(2)} م³', AppColors.blue),
                      _stat(s.hasMeasured ? 'الطاقة (مقاسة)' : 'الطاقة (تقديرية)', '${s.kwh.toStringAsFixed(1)} kWh', AppColors.amber),
                    ]),
                    if (s.harvestKg > 0) ...[
                      const SizedBox(height: 8),
                      Row(children: [
                        _stat('تكلفة الكيلو', '${s.costPerKg!.toStringAsFixed(2)} $cur', AppColors.green),
                        _stat('ماء لكل كيلو', '${s.litersPerKg!.toStringAsFixed(0)} لتر', AppColors.blue),
                      ]),
                    ],
                    SectionTitle(Icons.bar_chart_rounded, 'التكلفة اليومية'),
                    AppCard(child: _Bars(values: s.days.map(s.dayCost).toList(), labels: s.days.map((d) => '${d.date.day}').toList())),
                    SectionTitle(Icons.pie_chart_outline_rounded, 'توزيع التكلفة'),
                    AppCard(
                      child: Column(children: [
                        _row(Icons.water_drop_outlined, 'الماء', '${s.liters.toStringAsFixed(0)} لتر', s.waterCost, s.total, cur),
                        _row(Icons.science_outlined, 'السماد A + B', '${(s.ml(0) + s.ml(1)).toStringAsFixed(0)} مل', s.fertCost, s.total, cur),
                        _row(Icons.opacity_rounded, 'خافض pH', '${s.ml(2).toStringAsFixed(0)} مل', s.acidCost, s.total, cur),
                        _row(Icons.bolt_rounded, 'الكهرباء', '${s.kwh.toStringAsFixed(1)} kWh', s.energyCost, s.total, cur),
                      ]),
                    ),
                    SectionTitle(Icons.grid_view_rounded, 'الماء حسب القطاع'),
                    AppCard(
                      child: Column(children: [
                        for (var z = 0; z < 3; z++)
                          _row(Icons.grass_rounded, c.zoneName(z), '', s.zoneLiters[z], s.liters, 'لتر', decimals: 0),
                      ]),
                    ),
                    SectionTitle(Icons.settings_input_component_outlined, 'تشغيل الأجهزة'),
                    AppCard(
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        StatusChip('المضخة ${s.pumpH.toStringAsFixed(1)} س', icon: Icons.water_drop_outlined),
                        StatusChip('المروحة ${s.fanH.toStringAsFixed(1)} س', icon: Icons.air_rounded),
                        StatusChip('الإنارة ${s.lightH.toStringAsFixed(1)} س', icon: Icons.lightbulb_outline_rounded),
                        StatusChip('الضباب ${s.mistH.toStringAsFixed(1)} س', icon: Icons.cloud_outlined),
                        if (s.solarKwh > 0) StatusChip('شحن شمسي ${s.solarKwh.toStringAsFixed(1)} kWh', icon: Icons.solar_power_outlined),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'الأسعار الحالية: ماء ${prices.waterM3} $cur/م³ · سماد ${prices.fertA}/${prices.fertB} $cur/لتر · حمض ${prices.acid} $cur/لتر · كهرباء ${prices.kwh} $cur/kWh. عدّلها من زر الأسعار.',
                      style: const TextStyle(fontSize: 12, color: AppColors.muted, height: 1.5),
                    ),
                  ],
                ),
    );
  }

  Widget _stat(String label, String value, Color color) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(children: [
            Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
      );

  Widget _row(IconData icon, String title, String sub, double value, double total, String unit, {int decimals = 1}) {
    final frac = total <= 0 ? 0.0 : (value / total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        IconBubble(icon, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(sub.isEmpty ? title : '$title · $sub', style: const TextStyle(fontWeight: FontWeight.w700))),
              Text('${value.toStringAsFixed(decimals)} $unit', style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: frac, minHeight: 6, color: AppColors.green, backgroundColor: AppColors.border),
            ),
          ]),
        ),
      ]),
    );
  }

  Future<void> _editPrices() async {
    final p = prices;
    final fields = <(String, String, double)>[
      ('water', 'الماء (${p.currency} لكل م³)', p.waterM3),
      ('a', 'سماد A (لكل لتر مركز)', p.fertA),
      ('b', 'سماد B (لكل لتر مركز)', p.fertB),
      ('acid', 'خافض pH (لكل لتر)', p.acid),
      ('kwh', 'الكهرباء (لكل kWh، صفر للطاقة الشمسية)', p.kwh),
      ('pumpW', 'قدرة المضخة (واط)', p.pumpW),
      ('fanW', 'قدرة المروحة (واط)', p.fanW),
      ('lightW', 'قدرة الإنارة (واط)', p.lightW),
      ('mistW', 'قدرة الضباب (واط)', p.mistW),
    ];
    final ctrls = {for (final f in fields) f.$1: TextEditingController(text: f.$3.toString())};
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('أسعار حساب التكلفة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: ctrls[f.$1],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: f.$2),
                ),
              ),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ]),
        ),
      ),
    );
    double v(String k, double def) => double.tryParse(ctrls[k]!.text.trim().replaceAll(',', '.')) ?? def;
    if (ok == true) {
      final np = CostPrices(
        waterM3: v('water', p.waterM3),
        fertA: v('a', p.fertA),
        fertB: v('b', p.fertB),
        acid: v('acid', p.acid),
        kwh: v('kwh', p.kwh),
        pumpW: v('pumpW', p.pumpW),
        fanW: v('fanW', p.fanW),
        lightW: v('lightW', p.lightW),
        mistW: v('mistW', p.mistW),
        currency: p.currency,
      );
      await np.save();
      if (mounted) setState(() => prices = np);
    }
    for (final c in ctrls.values) {
      c.dispose();
    }
  }
}

/// أعمدة بسيطة للقيم اليومية
class _Bars extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  const _Bars({required this.values, required this.labels});

  @override
  Widget build(BuildContext context) {
    final mx = values.fold(0.0, (a, b) => b > a ? b : a);
    final showEvery = values.length > 14 ? 5 : 1;
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Tooltip(
                    message: values[i].toStringAsFixed(1),
                    child: Container(
                      height: mx <= 0 ? 2 : 2 + 118 * values[i] / mx,
                      decoration: BoxDecoration(
                        color: i == values.length - 1 ? AppColors.greenLight : AppColors.green,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 14,
                    child: (i % showEvery == 0 || i == values.length - 1)
                        ? Text(labels[i], style: const TextStyle(fontSize: 10, color: AppColors.muted))
                        : null,
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
