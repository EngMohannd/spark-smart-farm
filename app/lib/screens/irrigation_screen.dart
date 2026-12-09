import 'package:flutter/material.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'fertigation_screen.dart';

/// يبني تحديثاً جزئياً لقطاع واحد بالصيغة التي يفهمها الجهاز
Map<String, dynamic> zonePatch(int zone, Map<String, dynamic> patch) =>
    {'zones': List.generate(zone + 1, (k) => k == zone ? patch : <String, dynamic>{})};

const _dayNames = ['ح', 'ن', 'ث', 'ر', 'خ', 'ج', 'س']; // الأحد..السبت

class IrrigationScreen extends StatefulWidget {
  const IrrigationScreen({super.key});

  @override
  State<IrrigationScreen> createState() => _IrrigationScreenState();
}

class _IrrigationScreenState extends State<IrrigationScreen> {
  int zone = 0;
  int minutes = 10;
  bool busy = false;
  RangeValues? _range;

  Future<void> _do(Future<Map<String, dynamic>> f) async {
    setState(() => busy = true);
    final r = await f;
    if (!mounted) return;
    setState(() => busy = false);
    showResult(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final zc = c.zoneCfg(zone);
    final mode = (zc['mode'] as num?)?.toInt() ?? st?.zoneMode(zone) ?? 0;
    final minM = (zc['minM'] as num?)?.toDouble() ?? 35.0;
    final maxM = (zc['maxM'] as num?)?.toDouble() ?? 60.0;
    final running = st != null && st.activeZone == zone + 1;
    final queued = st?.queued(zone) ?? false;
    final schedules = (zc['sch'] is List) ? (zc['sch'] as List).whereType<Map>().toList() : <Map>[];

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: [
            Row(children: [
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('الري', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
                  Text('تحكم يدوي أو تلقائي بكل قطاع', style: TextStyle(color: AppColors.muted)),
                ]),
              ),
              IconButton.outlined(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FertigationScreen())),
                icon: const Icon(Icons.science_outlined),
                tooltip: 'التسميد الآلي',
              ),
            ]),
            const SizedBox(height: 16),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ChoicePills<int>(
                values: const [0, 1, 2],
                selected: zone,
                label: (z) => c.zoneName(z),
                leading: (z, sel) => Icon(Icons.eco_outlined, size: 18, color: sel ? Colors.white : AppColors.text),
                onSelected: (z) => setState(() {
                  zone = z;
                  _range = null;
                }),
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Row(children: [
                SoilRing(value: st?.soilOf(zone)),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.zoneName(zone), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Text('المدى المستهدف ${minM.round()}–${maxM.round()}%', style: const TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 10),
                    StatusChip(
                      running
                          ? 'يُروى · متبقٍ ${(st!.secondsLeft / 60).ceil()} د'
                          : (queued ? 'في دور الانتظار' : 'المضخة متوقفة'),
                      color: running ? Colors.white : AppColors.text,
                      bg: running ? AppColors.blue : const Color(0xFFE9EDEB),
                      icon: running ? Icons.water_drop : null,
                    ),
                    if ((st?.lastLiters(zone) ?? 0) > 0) ...[
                      const SizedBox(height: 8),
                      Text('آخر ري: ${fmt(st!.lastLiters(zone), 0)} لتر',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    ],
                  ]),
                ),
              ]),
            ),
            if (running) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: st!.runDuration == 0 ? null : 1 - st.secondsLeft / st.runDuration,
                  color: AppColors.blue,
                  backgroundColor: AppColors.blueSoft,
                ),
              ),
            ],
            const SizedBox(height: 16),
            PillSegments(
              labels: zoneModeNames,
              icons: const [Icons.tune_rounded, Icons.bolt_rounded, Icons.calendar_month_outlined],
              selected: mode.clamp(0, 2),
              onChanged: (m) => _do(c.setZoneMode(zone + 1, m)),
            ),
            const SizedBox(height: 8),
            Text(
              switch (mode) {
                1 => 'يروي تلقائياً عندما تقل الرطوبة عن ${minM.round()}% ويتوقف عند ${maxM.round()}%',
                2 => 'يروي حسب المواعيد أدناه، ويتخطى الموعد إذا كانت التربة رطبة',
                _ => 'تشغيل وإيقاف يدوي فقط من التطبيق',
              },
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            if (mode == 1) ...[
              const SizedBox(height: 12),
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('حدود رطوبة التربة', style: TextStyle(fontWeight: FontWeight.w800)),
                  RangeSlider(
                    values: _range ?? RangeValues(minM, maxM),
                    min: 5,
                    max: 95,
                    divisions: 90,
                    labels: RangeLabels('${(_range?.start ?? minM).round()}%', '${(_range?.end ?? maxM).round()}%'),
                    onChanged: (v) => setState(() => _range = v),
                    onChangeEnd: (v) async {
                      final r = await c.saveConfig(zonePatch(zone, {'minM': v.start.round(), 'maxM': v.end.round()}));
                      if (mounted) {
                        setState(() => _range = null);
                        showResult(this.context, r);
                      }
                    },
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 18),
            const Row(children: [
              Icon(Icons.schedule_rounded, size: 20, color: AppColors.muted),
              SizedBox(width: 8),
              Text('مدة الري', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 10),
            ChoicePills<int>(
              values: const [5, 10, 15, 20, 30],
              selected: minutes,
              label: (m) => '$m د',
              onSelected: (m) => setState(() => minutes = m),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: running || queued ? AppColors.red : AppColors.blue),
              onPressed: busy || st == null
                  ? null
                  : () => _do(running || queued ? c.stop(zone + 1) : c.irrigate(zone + 1, minutes)),
              icon: busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : Icon(running || queued ? Icons.stop_circle_outlined : Icons.water_drop_outlined),
              label: Text(running ? 'إيقاف الري' : (queued ? 'إلغاء الانتظار' : 'ابدأ الري الآن')),
            ),
            SectionTitle(
              Icons.calendar_month_outlined,
              'المواعيد',
              trailing: TextButton.icon(
                onPressed: () {
                  final idx = schedules.indexWhere((s) => s['en'] != true);
                  _editSchedule(context, idx < 0 ? schedules.length - 1 : idx, schedules, forceEnable: true);
                },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('إضافة'),
              ),
            ),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: [
                  for (var i = 0; i < schedules.length; i++)
                    if (schedules[i]['en'] == true || i < 2) _scheduleTile(context, i, schedules),
                  if (schedules.isEmpty)
                    const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد مواعيد — اتصل بالجهاز أولاً')),
                ],
              ),
            ),
            if (mode != 2 && schedules.any((s) => s['en'] == true))
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('ملاحظة: المواعيد تعمل فقط عند اختيار الوضع "مجدول".',
                    style: TextStyle(fontSize: 12, color: AppColors.amber)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _scheduleTile(BuildContext context, int i, List<Map> schedules) {
    final s = schedules[i];
    final h = (s['h'] as num?)?.toInt() ?? 0;
    final m = (s['m'] as num?)?.toInt() ?? 0;
    final dur = (s['dur'] as num?)?.toInt() ?? 10;
    final days = (s['days'] as num?)?.toInt() ?? 127;
    final en = s['en'] == true;
    final t = TimeOfDay(hour: h, minute: m);
    final daysText = days == 127
        ? 'كل يوم'
        : List.generate(7, (d) => (days & (1 << d)) != 0 ? _dayNames[d] : null).whereType<String>().join(' ');
    return Column(children: [
      if (i > 0) const Divider(height: 1),
      InkWell(
        onTap: () => _editSchedule(context, i, schedules),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            const IconBubble(Icons.event_note_outlined, color: AppColors.blue, bg: AppColors.blueSoft),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.format(context), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                Text('$dur دقائق · $daysText', style: const TextStyle(color: AppColors.muted)),
              ]),
            ),
            Switch(value: en, onChanged: (v) => _saveSchedule(i, schedules, {'en': v})),
          ]),
        ),
      ),
    ]);
  }

  Future<void> _saveSchedule(int i, List<Map> schedules, Map<String, dynamic> patch) async {
    final c = FarmScope.read(context);
    final list = schedules.map((e) => Map<String, dynamic>.from(e)).toList();
    list[i].addAll(patch);
    final r = await c.saveConfig(zonePatch(zone, {'sch': list}));
    if (mounted) showResult(context, r);
  }

  Future<void> _editSchedule(BuildContext context, int i, List<Map> schedules, {bool forceEnable = false}) async {
    if (i < 0 || i >= schedules.length) return;
    final s = schedules[i];
    var time = TimeOfDay(hour: (s['h'] as num?)?.toInt() ?? 6, minute: (s['m'] as num?)?.toInt() ?? 0);
    var dur = (s['dur'] as num?)?.toInt() ?? 10;
    var days = (s['days'] as num?)?.toInt() ?? 127;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('موعد ري ${c(context).zoneName(zone)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.access_time),
              title: const Text('الوقت'),
              trailing: Text(time.format(ctx), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              onTap: () async {
                final t = await showTimePicker(context: ctx, initialTime: time);
                if (t != null) set(() => time = t);
              },
            ),
            NumberStepper(label: 'المدة', value: dur.toDouble(), min: 1, max: 120, unit: 'د', onChanged: (v) => set(() => dur = v.round())),
            const SizedBox(height: 8),
            const Text('الأيام', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(7, (d) {
                final on = (days & (1 << d)) != 0;
                return GestureDetector(
                  onTap: () => set(() => days ^= (1 << d)),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: on ? AppColors.green : AppColors.greenSoft,
                    child: Text(_dayNames[d], style: TextStyle(color: on ? Colors.white : AppColors.green, fontWeight: FontWeight.w800)),
                  ),
                );
              }),
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ الموعد')),
          ]),
        ),
      ),
    );
    if (ok == true) {
      await _saveSchedule(i, schedules, {
        'h': time.hour,
        'm': time.minute,
        'dur': dur,
        'days': days == 0 ? 127 : days,
        if (forceEnable) 'en': true,
      });
    }
  }

  FarmController c(BuildContext context) => FarmScope.read(context);
}
