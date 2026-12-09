import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/disease_kb.dart';
import '../../services/crop_doctor_ai.dart';
import '../../services/diagnosis_service.dart';
import '../../services/farm_controller.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

class DiagnosisResultScreen extends StatefulWidget {
  final Uint8List bytes;
  final DiagnosisOutput output;
  final String crop;
  final String part;
  final int? zone;
  const DiagnosisResultScreen({super.key, required this.bytes, required this.output, required this.crop, required this.part, this.zone});

  @override
  State<DiagnosisResultScreen> createState() => _DiagnosisResultScreenState();
}

class _DiagnosisResultScreenState extends State<DiagnosisResultScreen> {
  int tab = 0;
  late final Disease disease = _resolve();
  final Set<String> _done = {};

  DiagnosisOutput get out => widget.output;

  Disease _resolve() {
    final ai = out.ai;
    if (ai != null) return ai.toDisease();
    return out.top.disease ??
        Disease(
          key: 'unknown',
          nameAr: out.top.label,
          nameEn: out.top.label,
          scientific: '—',
          severity: 1,
          recovery: '—',
          overview: const ['لم يُعثر على وصف لهذا التصنيف في قاعدة المعرفة', 'استشر مهندساً زراعياً'],
          plan: const [],
          prevention: const [],
        );
  }

  @override
  void initState() {
    super.initState();
    final d = disease;
    final snap = out.snap ?? (widget.zone != null ? FarmSnapshot(zone: widget.zone) : null);
    DiagnosisService.instance.addHistory(
      ScanRecord(d.key, d.nameAr, widget.crop, out.confidence, DateTime.now(), severity: d.severity, cloud: out.isCloud, snap: snap),
    );
  }

  /// الإجراءات المقترحة على المزرعة: من تقرير الذكاء الاصطناعي، أو من القراءات عند غيابه
  List<String> get _actions {
    final a = <String>[...?out.ai?.farmActions];
    final snap = out.snap;
    if (out.ai == null && snap != null && !disease.healthy && snap.fungalLevel >= 1) a.add('fan_on');
    if (widget.zone == null) a.removeWhere((x) => x == 'irrigate_now');
    return a.toSet().toList();
  }

  Future<void> _runAction(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تنفيذ على المزرعة'),
        content: Text('${farmActionNames[id]}؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('نفّذ')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final ctrl = FarmScope.read(context);
    final z = widget.zone;
    final Map<String, dynamic> r = switch (id) {
      'fan_on' => await ctrl.setActuator('fan', true, hold: 120),
      'mist_off' => await ctrl.setActuator('mist', false, hold: 240),
      'pause_irrigation' => await ctrl.stop(z),
      'irrigate_now' => await ctrl.irrigate(z ?? 1, 10),
      _ => {'ok': false, 'msg': 'إجراء غير معروف'},
    };
    if (!mounted) return;
    if (r['ok'] == true) setState(() => _done.add(id));
    showResult(context, r, okText: 'تم: ${farmActionNames[id]}');
  }

  @override
  Widget build(BuildContext context) {
    final d = disease;
    final conf = out.confidence;
    final lowConf = conf < 0.6;
    final sevColor = d.healthy ? AppColors.green : (d.severity >= 3 ? AppColors.red : AppColors.amber);
    final List<(String, double)> others = out.ai != null
        ? out.ai!.alternatives.where((a) => a.p >= 0.01).take(3).map((a) => (a.nameAr, a.p)).toList()
        : out.ranked.skip(1).where((c) => c.p >= 0.01).take(3).map((c) => (c.disease?.nameAr ?? c.label, c.p)).toList();
    final connected = FarmScope.of(context).state != null;
    final actions = _actions;

    return Scaffold(
      appBar: AppBar(
        title: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('نتيجة التشخيص', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text('${widget.crop} · ${widget.part}${widget.zone != null ? ' · القطاع ${widget.zone}' : ''}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: StatusChip(
              out.engineLabel,
              icon: out.isCloud ? Icons.cloud_done_outlined : Icons.phone_android_rounded,
              color: out.isCloud ? AppColors.blue : AppColors.green,
              bg: out.isCloud ? AppColors.blueSoft : AppColors.greenSoft,
            ),
          ),
          const SizedBox(height: 10),
          if (out.simulated) _note('نتيجة تجريبية للعرض: لا يوجد نموذج محلي ولا مفتاح للتشخيص السحابي. أضف المفتاح من إعدادات طبيب النبات.'),
          if (out.cloudError != null) _note('تعذر التشخيص السحابي (${out.cloudError}) فاستُخدم التشخيص دون إنترنت.'),
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: AspectRatio(aspectRatio: 1.5, child: Image.memory(widget.bytes, fit: BoxFit.cover)),
          ),
          const SizedBox(height: 16),
          Text(d.nameAr, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: d.healthy ? AppColors.green : AppColors.text)),
          Text('${d.nameEn} · ${d.scientific}',
              textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: const TextStyle(color: AppColors.muted)),
          if ((out.ai?.pathogen ?? '').isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Align(alignment: AlignmentDirectional.centerStart, child: StatusChip(out.ai!.pathogen))),
          const SizedBox(height: 14),
          Row(children: [
            _kpi('الثقة', '${(conf * 100).round()}%', lowConf ? AppColors.amber : AppColors.green),
            _kpi('الخطورة', d.severityLabel, sevColor),
            _kpi('المساحة المصابة', d.healthy ? '—' : '≈ ${(out.area * 100).round()}%', AppColors.text),
          ]),
          if (lowConf)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('الثقة منخفضة — أعد التصوير بإضاءة أفضل وورقة واحدة واضحة.', style: TextStyle(color: AppColors.amber, fontSize: 13)),
            ),
          if (others.isNotEmpty) ...[
            SectionTitle(Icons.list_alt_rounded, 'احتمالات أخرى'),
            AppCard(
              child: Column(
                children: others
                    .map((c) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            Expanded(child: Text(c.$1, style: const TextStyle(fontWeight: FontWeight.w600))),
                            SizedBox(
                              width: 90,
                              child: LinearProgressIndicator(
                                value: c.$2,
                                minHeight: 6,
                                color: AppColors.muted,
                                backgroundColor: AppColors.border,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text('${(c.$2 * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w800)),
                          ]),
                        ))
                    .toList(),
              ),
            ),
          ],
          if (out.snap != null) ...[
            SectionTitle(Icons.sensors_rounded, 'ظروف المزرعة وقت التصوير'),
            FarmContextCard(snap: out.snap!, analysis: out.ai?.environment),
          ],
          if (actions.isNotEmpty && connected && !d.healthy) ...[
            SectionTitle(Icons.bolt_rounded, 'إجراءات مقترحة على المزرعة'),
            AppCard(
              child: Column(
                children: actions
                    .map((a) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: IconBubble(_actionIcon(a)),
                          title: Text(farmActionNames[a]!, style: const TextStyle(fontWeight: FontWeight.w700)),
                          trailing: _done.contains(a)
                              ? const Icon(Icons.check_circle, color: AppColors.green)
                              : FilledButton.tonal(onPressed: () => _runAction(a), child: const Text('نفّذ')),
                        ))
                    .toList(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          PillSegments(labels: const ['الأعراض', 'العلاج', 'الوقاية'], selected: tab, onChanged: (i) => setState(() => tab = i)),
          const SizedBox(height: 12),
          if (tab == 1 && d.protocols.isNotEmpty) ...[
            ...d.protocols.map((p) => Padding(padding: const EdgeInsets.only(bottom: 10), child: ProtocolCard(p))),
          ],
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: switch (tab) {
                0 => d.overview.map(_bullet).toList(),
                1 => d.plan.isEmpty
                    ? [_bullet(d.healthy ? 'لا يحتاج علاجاً — استمر بالمراقبة' : 'اتبع البروتوكول أعلاه واستشر مهندساً زراعياً')]
                    : d.plan
                        .expand((p) => [
                              Padding(
                                padding: const EdgeInsets.only(top: 6, bottom: 2),
                                child: Text('${p.title} · ${p.when}', style: const TextStyle(fontWeight: FontWeight.w800)),
                              ),
                              ...p.steps.map(_bullet),
                            ])
                        .toList(),
                _ => d.prevention.isEmpty ? [_bullet('حافظ على النظافة والتهوية الجيدة')] : d.prevention.map(_bullet).toList(),
              },
            ),
          ),
          const SizedBox(height: 18),
          if (!d.healthy)
            FilledButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TreatmentPlanScreen(disease: d, crop: widget.crop))),
              icon: const Icon(Icons.medical_services_outlined),
              label: const Text('عرض خطة العلاج'),
            ),
        ],
      ),
    );
  }

  IconData _actionIcon(String a) => switch (a) {
        'fan_on' => Icons.air_rounded,
        'mist_off' => Icons.cloud_off_rounded,
        'pause_irrigation' => Icons.water_drop_outlined,
        _ => Icons.water_rounded,
      };

  Widget _note(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          color: AppColors.amberSoft,
          child: Row(children: [
            const Icon(Icons.info_outline, color: AppColors.amber),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 13, height: 1.5))),
          ]),
        ),
      );

  Widget _kpi(String label, String value, Color color) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(children: [
            Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
          ]),
        ),
      );
}

/// بطاقة قراءات المزرعة وقت التصوير + تقييم خطر الفطريات + تحليل الذكاء الاصطناعي
class FarmContextCard extends StatelessWidget {
  final FarmSnapshot snap;
  final String? analysis;
  const FarmContextCard({super.key, required this.snap, this.analysis});

  String _f(double? v, [int d = 1]) => v == null ? '—' : v.toStringAsFixed(d);

  @override
  Widget build(BuildContext context) {
    final lvl = snap.fungalLevel;
    final items = [
      ('الحرارة', '${_f(snap.temp)}°', Icons.thermostat_rounded),
      ('رطوبة الهواء', '${_f(snap.hum, 0)}%', Icons.water_drop_outlined),
      ('VPD', _f(snap.vpd, 2), Icons.speed_rounded),
      (snap.zone != null ? 'تربة ق${snap.zone}' : 'رطوبة التربة', '${_f(snap.soil, 0)}%', Icons.grass_rounded),
      ('EC', _f(snap.ec, 2), Icons.bolt_rounded),
      ('pH', _f(snap.ph, 1), Icons.science_outlined),
    ];
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: items
              .map((e) => Container(
                    width: 96,
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                    decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      Icon(e.$3, size: 18, color: AppColors.green),
                      const SizedBox(height: 2),
                      Text(e.$2, style: const TextStyle(fontWeight: FontWeight.w900)),
                      Text(e.$1, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    ]),
                  ))
              .toList(),
        ),
        const SizedBox(height: 12),
        StatusChip(
          switch (lvl) {
            2 => 'خطر فطري مرتفع${(snap.risk ?? 0) >= 1 ? ' · ${snap.risk!.toStringAsFixed(0)} ساعات مواتية' : ''}',
            1 => 'خطر فطري متوسط',
            _ => 'الظروف غير مواتية للفطريات',
          },
          icon: lvl == 0 ? Icons.verified_outlined : Icons.coronavirus_outlined,
          color: lvl == 2 ? AppColors.red : (lvl == 1 ? AppColors.amber : AppColors.green),
          bg: lvl == 2 ? AppColors.redSoft : (lvl == 1 ? AppColors.amberSoft : AppColors.greenSoft),
        ),
        if ((analysis ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.auto_awesome, size: 18, color: AppColors.blue),
            const SizedBox(width: 8),
            Expanded(child: Text(analysis!, style: const TextStyle(fontSize: 14, height: 1.6))),
          ]),
        ],
      ]),
    );
  }
}

/// بطاقة بروتوكول علاج: المادة الفعالة والجرعة وفترة الأمان قبل الحصاد
class ProtocolCard extends StatelessWidget {
  final Protocol p;
  const ProtocolCard(this.p, {super.key});

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const IconBubble(Icons.science_outlined),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.active, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text([p.type, if (p.trade.isNotEmpty) p.trade].join(' · '), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _cell('الجرعة', p.dosage)),
            const SizedBox(width: 8),
            Expanded(child: _cell('فترة الأمان قبل الحصاد', p.phiLabel)),
          ]),
          if (p.instructions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(p.instructions, style: const TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted)),
          ],
        ]),
      );

  Widget _cell(String l, String v) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w900)),
        ]),
      );
}

Widget _bullet(String t) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 7), child: CircleAvatar(radius: 3, backgroundColor: AppColors.green)),
        const SizedBox(width: 10),
        Expanded(child: Text(t, style: const TextStyle(fontSize: 15, height: 1.5))),
      ]),
    );

class TreatmentPlanScreen extends StatelessWidget {
  final Disease disease;
  final String crop;
  const TreatmentPlanScreen({super.key, required this.disease, required this.crop});

  @override
  Widget build(BuildContext context) {
    final d = disease;
    return Scaffold(
      appBar: AppBar(
        title: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('خطة العلاج', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text('${d.nameAr} · $crop', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          StatusChip('التعافي المتوقع: ${d.recovery}', icon: Icons.schedule, color: AppColors.green, bg: AppColors.greenSoft),
          const SizedBox(height: 14),
          for (var i = 0; i < d.plan.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppCard(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.green,
                    child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(d.plan[i].title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                        StatusChip(d.plan[i].when),
                      ]),
                      const SizedBox(height: 6),
                      ...d.plan[i].steps.map(_bullet),
                    ]),
                  ),
                ]),
              ),
            ),
          if (d.protocols.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('بروتوكولات العلاج الموثقة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            ),
            ...d.protocols.map((p) => Padding(padding: const EdgeInsets.only(bottom: 10), child: ProtocolCard(p))),
          ],
          const AppCard(
            color: AppColors.redSoft,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.warning_amber_rounded, color: AppColors.red),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'التزم بالجرعة وفترة الأمان قبل الحصاد المكتوبة على ملصق المبيد، واستشر مهندساً زراعياً قبل البدء.',
                  style: TextStyle(fontSize: 14, height: 1.5),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          if (d.plan.any((p) => p.steps.any((s) => s.contains('الرطوبة') || s.contains('التهوية'))))
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              onPressed: () async {
                final r = await FarmScope.read(context).setActuator('fan', true, hold: 120);
                if (context.mounted) showResult(context, r, okText: 'شُغّلت مروحة التهوية لمدة ساعتين');
              },
              icon: const Icon(Icons.air_rounded),
              label: const Text('شغّل التهوية الآن لتقليل الرطوبة'),
            ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TipsScreen(disease: d))),
            child: const Text('نصائح الوقاية والإرشادات'),
          ),
        ],
      ),
    );
  }
}

class TipsScreen extends StatefulWidget {
  final Disease disease;
  const TipsScreen({super.key, required this.disease});

  @override
  State<TipsScreen> createState() => _TipsScreenState();
}

class _TipsScreenState extends State<TipsScreen> {
  bool remind = false;

  @override
  void initState() {
    super.initState();
    DiagnosisService.instance.reminder().then((r) {
      if (mounted) setState(() => remind = r != null);
    });
  }

  @override
  Widget build(BuildContext context) {
    const icons = [Icons.water_drop_outlined, Icons.air_rounded, Icons.cleaning_services_outlined, Icons.autorenew_rounded];
    return Scaffold(
      appBar: AppBar(title: const Text('نصائح وإرشادات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          AppCard(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const IconBubble(Icons.alarm_rounded),
              title: const Text('ذكّرني بإعادة الفحص', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('بعد 7 أيام بتنبيه عند فتح شاشة التشخيص'),
              value: remind,
              onChanged: (v) async {
                await DiagnosisService.instance.setReminder(v ? DateTime.now().add(const Duration(days: 7)) : null);
                setState(() => remind = v);
              },
            ),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.95,
            children: [
              for (var i = 0; i < generalTips.length; i++)
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    IconBubble(icons[i % icons.length]),
                    const SizedBox(height: 10),
                    Text(generalTips[i].$1, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 4),
                    Expanded(child: Text(generalTips[i].$2, style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.5))),
                  ]),
                ),
            ],
          ),
          if (widget.disease.prevention.isNotEmpty) ...[
            SectionTitle(Icons.shield_outlined, 'وقاية خاصة بـ${widget.disease.nameAr}'),
            AppCard(child: Column(children: widget.disease.prevention.map(_bullet).toList())),
          ],
        ],
      ),
    );
  }
}
