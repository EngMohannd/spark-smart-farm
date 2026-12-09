import 'package:flutter/material.dart';

import '../data/crops.dart';
import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../services/season_store.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// الموسم: المحصول وتاريخ الزراعة ومرحلة النمو لكل قطاع + سجل الحصاد
class SeasonScreen extends StatefulWidget {
  const SeasonScreen({super.key});

  @override
  State<SeasonScreen> createState() => _SeasonScreenState();
}

class _SeasonScreenState extends State<SeasonScreen> {
  List<HarvestEntry> harvest = [];
  String? farmId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final id = FarmScope.read(context).current?.id;
    if (id != null && id != farmId) {
      farmId = id;
      _load();
    }
  }

  Future<void> _load() async {
    final l = await SeasonStore.instance.load(farmId!);
    if (mounted) setState(() => harvest = l);
  }

  int _dayFromCfg(Map<String, dynamic> z) {
    final p = (z['planted'] as num?)?.toInt() ?? 0;
    if (p <= 0) return -1;
    return (DateTime.now().millisecondsSinceEpoch ~/ 1000 - p) ~/ 86400;
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    return Scaffold(
      appBar: AppBar(title: const Text('الموسم ومراحل النمو')),
      floatingActionButton: farmId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _addHarvest(c),
              icon: const Icon(Icons.add),
              label: const Text('تسجيل حصاد'),
            ),
      body: c.config.isEmpty
          ? const EmptyState(icon: Icons.cloud_sync_outlined, title: 'بانتظار إعدادات الجهاز', subtitle: 'تأكد من اتصال وحدة التحكم')
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 96),
              children: [
                for (var z = 0; z < 3; z++) ...[
                  _zoneCard(c, z, st),
                  const SizedBox(height: 12),
                ],
                const AppCard(
                  color: AppColors.blueSoft,
                  child: Text(
                    'عند تفعيل "تلقائي حسب المرحلة" يغيّر الجهاز حدود رطوبة التربة للقطاع مع تقدم عمر النبات، '
                    'ويغيّر هدف EC و pH للخزان إذا اخترت أن يتبع الخزان هذا القطاع. القيم إرشادية ويمكنك تعديلها لاحقاً.',
                    style: TextStyle(fontSize: 13, height: 1.6),
                  ),
                ),
                SectionTitle(Icons.inventory_2_outlined, 'سجل الحصاد'),
                if (harvest.isEmpty)
                  const AppCard(child: Text('لا يوجد حصاد مسجل بعد. سجّل الكميات ليظهر لك تكلفة الكيلو في تقرير الاستهلاك.'))
                else ...[
                  _harvestSummary(c),
                  const SizedBox(height: 10),
                  AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Column(
                      children: harvest
                          .take(30)
                          .map((h) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const IconBubble(Icons.shopping_basket_outlined),
                                title: Text('${h.kg.toStringAsFixed(1)} كغ · ${c.zoneName(h.zone - 1)}',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text([
                                  '${h.date.day}/${h.date.month}/${h.date.year}',
                                  if (h.pricePerKg > 0) '${h.pricePerKg.toStringAsFixed(1)} ₪/كغ',
                                  if (h.note.isNotEmpty) h.note,
                                ].join(' · ')),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline, color: AppColors.muted),
                                  onPressed: () async {
                                    await SeasonStore.instance.remove(farmId!, h);
                                    _load();
                                  },
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _harvestSummary(FarmController c) {
    final perZone = List<double>.filled(3, 0);
    var revenue = 0.0;
    for (final h in harvest) {
      if (h.zone >= 1 && h.zone <= 3) perZone[h.zone - 1] += h.kg;
      revenue += h.kg * h.pricePerKg;
    }
    return Row(children: [
      for (var z = 0; z < 3; z++)
        Expanded(
          child: AppCard(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              Text('${perZone[z].toStringAsFixed(0)} كغ', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              Text(c.zoneName(z), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ),
      if (revenue > 0)
        Expanded(
          child: AppCard(
            color: AppColors.greenSoft,
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              Text('${revenue.toStringAsFixed(0)} ₪', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              const Text('قيمة المبيعات', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ),
    ]);
  }

  Widget _zoneCard(FarmController c, int z, FarmState? st) {
    final zc = c.zoneCfg(z);
    final crop = cropByKey(zc['crop'] as String?);
    final info = st?.seasonOf(z);
    final day = info?.active == true ? info!.day : _dayFromCfg(zc);
    final stage = crop == null ? -1 : crop.stageFor(day);
    final tankFollows = (st?.stageZone ?? (c.section('fert')['stageZone'] as num?)?.toInt() ?? 0) == z + 1;
    final auto = zc['stageAuto'] == true;

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => _edit(c, z),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(crop?.emoji ?? '🌱', style: const TextStyle(fontSize: 30)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.zoneName(z), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                Text(
                  crop == null
                      ? 'لم يُحدد محصول — اضغط للإعداد'
                      : (day < 0 ? '${crop.nameAr} · حدّد تاريخ الزراعة' : '${crop.nameAr} · اليوم $day · ${crop.stages[stage].name}'),
                  style: const TextStyle(color: AppColors.muted),
                ),
              ]),
            ),
            const Icon(Icons.edit_outlined, color: AppColors.muted),
          ]),
          if (crop != null && day >= 0) ...[
            const SizedBox(height: 12),
            _Timeline(crop: crop, day: day),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              StatusChip('EC ${crop.stages[stage].ec}', icon: Icons.bolt_rounded),
              StatusChip('pH ${crop.stages[stage].phMin}–${crop.stages[stage].phMax}', icon: Icons.science_outlined),
              StatusChip('تربة ${crop.stages[stage].minM}–${crop.stages[stage].maxM}%', icon: Icons.water_drop_outlined),
              if (auto) const StatusChip('تلقائي حسب المرحلة', icon: Icons.auto_mode_rounded, color: AppColors.green, bg: AppColors.greenSoft),
              if (tankFollows) const StatusChip('الخزان يتبعه', icon: Icons.propane_tank_outlined, color: AppColors.blue, bg: AppColors.blueSoft),
            ]),
          ],
        ]),
      ),
    );
  }

  Future<void> _edit(FarmController c, int z) async {
    final zc = c.zoneCfg(z);
    String crop = (zc['crop'] as String?) ?? '';
    final p = (zc['planted'] as num?)?.toInt() ?? 0;
    DateTime? planted = p > 0 ? DateTime.fromMillisecondsSinceEpoch(p * 1000) : null;
    bool auto = zc['stageAuto'] == true;
    final curStageZone = (c.section('fert')['stageZone'] as num?)?.toInt() ?? 0;
    bool follow = curStageZone == z + 1;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('موسم ${c.zoneName(z)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                ChoiceChip(label: const Text('بدون'), selected: crop.isEmpty, onSelected: (_) => setS(() => crop = '')),
                for (final cr in crops)
                  ChoiceChip(label: Text('${cr.emoji} ${cr.nameAr}'), selected: crop == cr.key, onSelected: (_) => setS(() => crop = cr.key)),
              ]),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const IconBubble(Icons.event_outlined),
                title: const Text('تاريخ الزراعة', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(planted == null ? 'غير محدد' : '${planted!.day}/${planted!.month}/${planted!.year}'),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: planted ?? DateTime.now(),
                    firstDate: DateTime.now().subtract(const Duration(days: 400)),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setS(() => planted = d);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('رطوبة التربة تلقائياً حسب المرحلة', style: TextStyle(fontWeight: FontWeight.w700)),
                value: auto,
                onChanged: crop.isEmpty ? null : (v) => setS(() => auto = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('هدف EC و pH للخزان يتبع هذا القطاع', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('خزان السماد واحد، فيتبع قطاعاً واحداً فقط'),
                value: follow,
                onChanged: crop.isEmpty ? null : (v) => setS(() => follow = v),
              ),
              const SizedBox(height: 8),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;

    final zonePatch = <String, dynamic>{
      'crop': crop,
      'planted': crop.isEmpty || planted == null ? 0 : planted!.millisecondsSinceEpoch ~/ 1000,
      'stageAuto': crop.isNotEmpty && auto,
    };
    int stageZone = curStageZone;
    if (follow && crop.isNotEmpty) {
      stageZone = z + 1;
    } else if (curStageZone == z + 1) {
      stageZone = 0;
    }
    final r = await c.saveConfig({
      'zones': [for (var i = 0; i < 3; i++) i == z ? zonePatch : <String, dynamic>{}],
      'fert': {'stageZone': stageZone},
    });
    if (mounted) showResult(context, r, okText: 'حُفظ موسم ${c.zoneName(z)}');
  }

  Future<void> _addHarvest(FarmController c) async {
    int zone = 1;
    final kg = TextEditingController();
    final price = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('تسجيل حصاد'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PillSegments(labels: const ['ق1', 'ق2', 'ق3'], selected: zone - 1, onChanged: (i) => setS(() => zone = i + 1)),
              TextField(controller: kg, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الكمية (كغ)')),
              TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'سعر البيع ₪/كغ (اختياري)')),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    final k = double.tryParse(kg.text.trim().replaceAll(',', '.')) ?? 0;
    final pr = double.tryParse(price.text.trim().replaceAll(',', '.')) ?? 0;
    final n = note.text.trim();
    kg.dispose();
    price.dispose();
    note.dispose();
    if (ok != true || k <= 0 || farmId == null) return;
    await SeasonStore.instance.add(farmId!, HarvestEntry(zone: zone, date: DateTime.now(), kg: k, pricePerKg: pr, note: n));
    _load();
  }
}

/// شريط مراحل النمو مع موقع اليوم الحالي
class _Timeline extends StatelessWidget {
  final CropInfo crop;
  final int day;
  const _Timeline({required this.crop, required this.day});

  @override
  Widget build(BuildContext context) {
    final cur = crop.stageFor(day);
    final starts = <int>[];
    var acc = 0;
    for (final s in crop.stages) {
      starts.add(acc);
      acc = s.until + 1;
    }
    return Row(
      children: [
        for (var i = 0; i < crop.stages.length; i++)
          Builder(builder: (_) {
            final s = crop.stages[i];
            final from = starts[i];
            final len = (s.until - from + 1).clamp(8, 90);
            final done = i < cur;
            final active = i == cur;
            final frac = active ? ((day - from) / (s.until - from + 1)).clamp(0.0, 1.0) : (done ? 1.0 : 0.0);
            return Expanded(
              flex: len,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: frac,
                      minHeight: 8,
                      color: AppColors.green,
                      backgroundColor: AppColors.border,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontWeight: active ? FontWeight.w900 : FontWeight.w500, color: active ? AppColors.text : AppColors.muted)),
                ]),
              ),
            );
          }),
      ],
    );
  }
}
