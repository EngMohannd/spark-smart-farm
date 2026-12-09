import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// الري حسب الطقس: التوقعات وتأثيرها + الإعدادات
class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key});

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  Map<String, dynamic>? draft;
  final lat = TextEditingController();
  final lon = TextEditingController();
  bool saving = false;

  static const _places = [
    ('غزة', 31.50, 34.47),
    ('خانيونس', 31.34, 34.30),
    ('رفح', 31.29, 34.25),
    ('دير البلح', 31.42, 34.35),
    ('جباليا', 31.53, 34.48),
    ('أريحا', 31.86, 35.46),
    ('نابلس', 32.22, 35.26),
    ('الخليل', 31.53, 35.10),
  ];

  @override
  void dispose() {
    lat.dispose();
    lon.dispose();
    super.dispose();
  }

  double _n(String k, double d) => (draft![k] as num?)?.toDouble() ?? d;

  Future<void> _save(FarmController c) async {
    final la = double.tryParse(lat.text.trim()), lo = double.tryParse(lon.text.trim());
    if (la == null || lo == null || la.abs() > 90 || lo.abs() > 180) {
      showResult(context, {'ok': false, 'msg': 'الإحداثيات غير صحيحة'});
      return;
    }
    draft!['lat'] = la;
    draft!['lon'] = lo;
    setState(() => saving = true);
    final r = await c.saveConfig({'wx': draft});
    if (r['ok'] == true) await c.send({'cmd': 'wx_refresh'});
    if (!mounted) return;
    setState(() => saving = false);
    showResult(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final cfg = c.section('wx');
    if (draft == null && cfg.isNotEmpty) {
      draft = jsonDecode(jsonEncode(cfg)) as Map<String, dynamic>;
      lat.text = '${draft!['lat'] ?? 31.5}';
      lon.text = '${draft!['lon'] ?? 34.47}';
    }
    final outdoor = ((draft?['outdoor'] ?? 0) as num).toInt();

    return Scaffold(
      appBar: AppBar(title: const Text('الري حسب الطقس')),
      bottomNavigationBar: draft == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FilledButton(
                  onPressed: saving ? null : () => _save(c),
                  child: saving
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : const Text('حفظ وتحديث التوقعات'),
                ),
              ),
            ),
      body: draft == null
          ? const EmptyState(icon: Icons.cloud_sync_outlined, title: 'بانتظار إعدادات الجهاز', subtitle: 'حدّث برنامج ESP32 للإصدار 1.3 أو أحدث')
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              children: [
                if (st != null) WeatherCard(st: st, zoneName: c.zoneName),
                SectionTitle(Icons.settings_outlined, 'الإعدادات'),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تعديل الري حسب الطقس', style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: const Text('يحتاج اتصال الجهاز بالإنترنت (توقعات Open-Meteo المجانية)'),
                      value: draft!['en'] == true,
                      onChanged: (v) => setState(() => draft!['en'] = v),
                    ),
                    const Divider(),
                    const Text('موقع المزرعة', style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _places
                          .map((p) => ActionChip(
                                label: Text(p.$1),
                                onPressed: () => setState(() {
                                  lat.text = '${p.$2}';
                                  lon.text = '${p.$3}';
                                }),
                              ))
                          .toList(),
                    ),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: lat,
                          textDirection: TextDirection.ltr,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                          decoration: const InputDecoration(labelText: 'خط العرض'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: lon,
                          textDirection: TextDirection.ltr,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                          decoration: const InputDecoration(labelText: 'خط الطول'),
                        ),
                      ),
                    ]),
                  ]),
                ),
                SectionTitle(Icons.umbrella_outlined, 'المطر (القطاعات المكشوفة)'),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('اختر القطاعات المكشوفة للمطر — البيوت المحمية لا يُتخطى ريها',
                        style: TextStyle(fontSize: 13, color: AppColors.muted)),
                    for (var z = 0; z < 3; z++)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(c.zoneName(z)),
                        value: (outdoor & (1 << z)) != 0,
                        onChanged: (v) => setState(() => draft!['outdoor'] = v == true ? outdoor | (1 << z) : outdoor & ~(1 << z)),
                      ),
                    NumberStepper(
                      label: 'تخطي الري إذا زاد المطر عن',
                      value: _n('rainSkipMm', 4),
                      step: 1,
                      min: 1,
                      max: 30,
                      unit: 'مم',
                      onChanged: (v) => setState(() => draft!['rainSkipMm'] = v),
                    ),
                    NumberStepper(
                      label: 'وباحتمال لا يقل عن',
                      value: _n('rainProb', 60),
                      step: 10,
                      min: 10,
                      max: 100,
                      unit: '%',
                      onChanged: (v) => setState(() => draft!['rainProb'] = v.round()),
                    ),
                  ]),
                ),
                SectionTitle(Icons.wb_sunny_outlined, 'التبخر والحرارة (كل القطاعات)'),
                AppCard(
                  child: Column(children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تعديل المدة حسب التبخر ET0', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('المدة × (ET0 المتوقع ÷ المرجعي)، بين 60% و140%'),
                      value: draft!['etAdjust'] == true,
                      onChanged: (v) => setState(() => draft!['etAdjust'] = v),
                    ),
                    NumberStepper(
                      label: 'ET0 المرجعي',
                      value: _n('et0Ref', 5),
                      step: 0.5,
                      min: 1,
                      max: 10,
                      decimals: 1,
                      unit: 'مم',
                      onChanged: (v) => setState(() => draft!['et0Ref'] = v),
                    ),
                    NumberStepper(
                      label: 'يوم حار من',
                      value: _n('heatT', 35),
                      min: 25,
                      max: 50,
                      unit: '°م',
                      onChanged: (v) => setState(() => draft!['heatT'] = v),
                    ),
                    NumberStepper(
                      label: 'زيادة المدة في اليوم الحار',
                      value: _n('heatBoost', 20),
                      step: 5,
                      min: 0,
                      max: 60,
                      unit: '%',
                      onChanged: (v) => setState(() => draft!['heatBoost'] = v.round()),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
                const Text(
                  'الري التلقائي يبقى مرتبطاً بحساس رطوبة التربة. عند الجفاف الحرج يُروى القطاع حتى لو كان المطر متوقعاً. '
                  'إذا انقطع الإنترنت أكثر من 12 ساعة يعود الري للمدد العادية.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.6),
                ),
              ],
            ),
    );
  }
}

/// بطاقة الطقس (الرئيسية وشاشة الطقس)
class WeatherCard extends StatelessWidget {
  final FarmState st;
  final String Function(int) zoneName;
  final VoidCallback? onTap;
  const WeatherCard({super.key, required this.st, required this.zoneName, this.onTap});

  @override
  Widget build(BuildContext context) {
    final w = st.weather;
    if (!w.enabled) return const SizedBox.shrink();
    if (!w.ok) {
      return AppCard(
        onTap: onTap,
        color: AppColors.amberSoft,
        child: Row(children: [
          const Icon(Icons.cloud_off_outlined, color: AppColors.amber),
          const SizedBox(width: 10),
          Expanded(child: Text('لا توجد توقعات حديثة${w.error.isNotEmpty ? ' (${w.error})' : ''} — الري بالمدد العادية')),
        ]),
      );
    }
    final pct = ((w.factor - 1) * 100).round();
    final skipped = [for (var z = 0; z < 3; z++) if (w.skipZone(z)) zoneName(z)];
    IconData icon(int i) => w.rain[i] >= 1 ? Icons.grain_rounded : (w.tmax[i] >= 30 ? Icons.wb_sunny_rounded : Icons.wb_cloudy_outlined);
    Widget day(String label, int i) => Expanded(
          child: Column(children: [
            Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            Icon(icon(i), color: w.rain[i] >= 1 ? AppColors.blue : AppColors.amber, size: 30),
            Text('${w.tmax[i].toStringAsFixed(0)}°', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            Text('مطر ${w.rain[i].toStringAsFixed(1)} مم · ${w.prob[i].toStringAsFixed(0)}%', style: const TextStyle(fontSize: 11)),
            Text('ET0 ${w.et0[i].toStringAsFixed(1)}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          ]),
        );
    return AppCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [day('اليوم', 0), day('غداً', 1)]),
        const Divider(height: 20),
        Row(children: [
          const Icon(Icons.tune_rounded, size: 18, color: AppColors.green),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              pct == 0 ? 'مدد الري اليوم كما هي' : 'مدد الري اليوم ${pct > 0 ? '+' : ''}$pct% حسب الطقس',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ]),
        if (skipped.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              const Icon(Icons.umbrella_rounded, size: 18, color: AppColors.blue),
              const SizedBox(width: 6),
              Expanded(child: Text('يُتخطى ري ${skipped.join('، ')} اليوم بسبب المطر', style: const TextStyle(color: AppColors.blue))),
            ]),
          ),
      ]),
    );
  }
}
