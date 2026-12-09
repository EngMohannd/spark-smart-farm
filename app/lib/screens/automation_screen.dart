import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// تعديل كل قواعد الأتمتة: القطاعات، المناخ، الخزان، حدود التنبيهات
class AutomationScreen extends StatefulWidget {
  const AutomationScreen({super.key});

  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
  Map<String, dynamic>? draft;
  bool saving = false;

  Map<String, dynamic> _copy(Map<String, dynamic> m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

  Map<String, dynamic> _sec(String k) => (draft![k] is Map) ? (draft![k] as Map).cast<String, dynamic>() : <String, dynamic>{};

  double _n(Map<String, dynamic> m, String k, double def) => (m[k] as num?)?.toDouble() ?? def;

  void _set(Map<String, dynamic> m, String k, dynamic v) => setState(() => m[k] = v);

  Future<void> _save(FarmController c) async {
    setState(() => saving = true);
    final d = draft!;
    final patch = <String, dynamic>{
      'zones': d['zones'],
      'climate': d['climate'],
      'tank': d['tank'],
      'alerts': d['alerts'],
    };
    final r = await c.saveConfig(patch);
    if (!mounted) return;
    setState(() => saving = false);
    showResult(context, r);
    if (r['ok'] == true) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    if (draft == null && c.config.isNotEmpty) draft = _copy(c.config);
    if (draft == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('قواعد الأتمتة')),
        body: const EmptyState(icon: Icons.cloud_sync_outlined, title: 'بانتظار إعدادات الجهاز', subtitle: 'تأكد من اتصال وحدة التحكم'),
      );
    }
    final zones = (draft!['zones'] as List?) ?? [];
    final cl = _sec('climate'), tank = _sec('tank'), al = _sec('alerts');

    return Scaffold(
      appBar: AppBar(title: const Text('قواعد الأتمتة')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: saving ? null : () => _save(c),
            child: saving ? const CircularProgressIndicator(color: Colors.white) : const Text('حفظ في وحدة التحكم'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        children: [
          SectionTitle(Icons.water_drop_outlined, 'القطاعات'),
          for (var i = 0; i < zones.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text((zones[i] as Map)['name']?.toString() ?? 'القطاع ${i + 1}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('ري عند أقل من ${(zones[i] as Map)['minM']}% حتى ${(zones[i] as Map)['maxM']}%'),
                    children: _zoneEditor((zones[i] as Map).cast<String, dynamic>()),
                  ),
                ),
              ),
            ),
          SectionTitle(Icons.air_rounded, 'المناخ'),
          AppCard(
            child: Column(children: [
              _sw('مروحة تلقائية', cl, 'fanAuto'),
              NumberStepper(label: 'تشغيل المروحة فوق', value: _n(cl, 'fanOn', 32), step: 0.5, min: 15, max: 45, decimals: 1, unit: '°م', onChanged: (v) => _set(cl, 'fanOn', v)),
              NumberStepper(label: 'هامش الإيقاف', value: _n(cl, 'fanHyst', 2), step: 0.5, min: 0.5, max: 8, decimals: 1, unit: '°م', onChanged: (v) => _set(cl, 'fanHyst', v)),
              const Divider(),
              _sw('ضباب/تبريد تلقائي', cl, 'mistAuto'),
              NumberStepper(label: 'عندما تقل الرطوبة عن', value: _n(cl, 'mistHumMin', 45), step: 1, min: 10, max: 90, unit: '%', onChanged: (v) => _set(cl, 'mistHumMin', v)),
              NumberStepper(label: 'أو تزيد الحرارة عن', value: _n(cl, 'mistTempOn', 34), step: 0.5, min: 20, max: 45, decimals: 1, unit: '°م', onChanged: (v) => _set(cl, 'mistTempOn', v)),
              NumberStepper(label: 'نبضة تشغيل', value: _n(cl, 'mistOnSec', 20), step: 5, min: 5, max: 300, unit: 'ث', onChanged: (v) => _set(cl, 'mistOnSec', v.round())),
              NumberStepper(label: 'ثم إيقاف', value: _n(cl, 'mistOffSec', 180), step: 10, min: 10, max: 1800, unit: 'ث', onChanged: (v) => _set(cl, 'mistOffSec', v.round())),
              const Divider(),
              _sw('إنارة تكميلية تلقائية', cl, 'lightAuto'),
              _timeRow(context, 'تبدأ', cl, 'lightOnH', 'lightOnM'),
              _timeRow(context, 'تنتهي', cl, 'lightOffH', 'lightOffM'),
              NumberStepper(label: 'فقط إذا قلّ الضوء عن', value: _n(cl, 'luxMin', 2000), step: 500, min: 0, max: 50000, unit: 'lux', onChanged: (v) => _set(cl, 'luxMin', v.round())),
            ]),
          ),
          SectionTitle(Icons.propane_tank_outlined, 'الخزان والحماية'),
          AppCard(
            child: Column(children: [
              _sw('تعبئة تلقائية للخزان', tank, 'autoFill'),
              NumberStepper(label: 'ابدأ التعبئة عند', value: _n(tank, 'fillStart', 25), step: 5, min: 5, max: 90, unit: '%', onChanged: (v) => _set(tank, 'fillStart', v.round())),
              NumberStepper(label: 'أوقف التعبئة عند', value: _n(tank, 'fillStop', 90), step: 5, min: 20, max: 100, unit: '%', onChanged: (v) => _set(tank, 'fillStop', v.round())),
              NumberStepper(label: 'أقل مستوى لتشغيل المضخة', value: _n(tank, 'minForPump', 10), step: 1, min: 0, max: 50, unit: '%', onChanged: (v) => _set(tank, 'minForPump', v.round())),
              const Divider(),
              _sw('حساس مستوى فوق صوتي', tank, 'ultrasonic'),
              NumberStepper(label: 'المسافة عند الفراغ', value: _n(tank, 'emptyCm', 100), step: 5, min: 25, max: 400, unit: 'سم', onChanged: (v) => _set(tank, 'emptyCm', v.round())),
              NumberStepper(label: 'المسافة عند الامتلاء', value: _n(tank, 'fullCm', 20), step: 5, min: 20, max: 300, unit: 'سم', onChanged: (v) => _set(tank, 'fullCm', v.round())),
              _sw('عوامة الحد الأدنى', tank, 'useFloat'),
              _sw('إيقاف المضخة عند انعدام التدفق', tank, 'flowCheck'),
              NumberStepper(label: 'نبضات حساس التدفق/لتر', value: _n(tank, 'flowPPL', 450), step: 10, min: 50, max: 5000, onChanged: (v) => _set(tank, 'flowPPL', v)),
            ]),
          ),
          SectionTitle(Icons.notifications_active_outlined, 'حدود التنبيهات'),
          AppCard(
            child: Column(children: [
              NumberStepper(label: 'حرارة مرتفعة', value: _n(al, 'tempHigh', 33), step: 0.5, min: 20, max: 50, decimals: 1, unit: '°م', onChanged: (v) => _set(al, 'tempHigh', v)),
              NumberStepper(label: 'حرارة منخفضة', value: _n(al, 'tempLow', 8), step: 0.5, min: -5, max: 20, decimals: 1, unit: '°م', onChanged: (v) => _set(al, 'tempLow', v)),
              NumberStepper(label: 'رطوبة هواء مرتفعة', value: _n(al, 'humHigh', 90), step: 1, min: 50, max: 100, unit: '%', onChanged: (v) => _set(al, 'humHigh', v)),
              NumberStepper(label: 'تربة جافة جداً', value: _n(al, 'soilCrit', 25), step: 1, min: 5, max: 60, unit: '%', onChanged: (v) => _set(al, 'soilCrit', v.round())),
              NumberStepper(label: 'انحراف EC المسموح', value: _n(al, 'ecMaxDev', 0.6), step: 0.1, min: 0.1, max: 3, decimals: 1, onChanged: (v) => _set(al, 'ecMaxDev', v)),
              _sw('صفارة الإنذار للحالات الحرجة', al, 'buzzer'),
            ]),
          ),
          const SizedBox(height: 10),
          const Text('تُحفظ القواعد داخل وحدة التحكم وتستمر بالعمل حتى لو انقطع الإنترنت أو أُغلق التطبيق.',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }

  List<Widget> _zoneEditor(Map<String, dynamic> z) => [
        NumberStepper(label: 'ابدأ الري تحت', value: _n(z, 'minM', 35), step: 1, min: 5, max: 90, unit: '%', onChanged: (v) => _set(z, 'minM', v.round())),
        NumberStepper(label: 'أوقف الري عند', value: _n(z, 'maxM', 60), step: 1, min: 10, max: 100, unit: '%', onChanged: (v) => _set(z, 'maxM', v.round())),
        NumberStepper(label: 'مدة الري الافتراضية', value: _n(z, 'defDur', 10), step: 1, min: 1, max: 120, unit: 'د', onChanged: (v) => _set(z, 'defDur', v.round())),
        NumberStepper(label: 'أقصى مدة للدورة', value: _n(z, 'maxDur', 30), step: 5, min: 1, max: 180, unit: 'د', onChanged: (v) => _set(z, 'maxDur', v.round())),
        NumberStepper(label: 'أقل فاصل بين دورتين', value: _n(z, 'minGap', 30), step: 5, min: 0, max: 720, unit: 'د', onChanged: (v) => _set(z, 'minGap', v.round())),
        _sw('حقن السماد لهذا القطاع (وضع الحقن)', z, 'fert'),
      ];

  Widget _sw(String label, Map<String, dynamic> m, String k) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        value: m[k] == true,
        onChanged: (v) => _set(m, k, v),
      );

  Widget _timeRow(BuildContext context, String label, Map<String, dynamic> m, String hk, String mk) {
    final t = TimeOfDay(hour: (m[hk] as num?)?.toInt() ?? 0, minute: (m[mk] as num?)?.toInt() ?? 0);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: Text(t.format(context), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      onTap: () async {
        final r = await showTimePicker(context: context, initialTime: t);
        if (r != null) {
          setState(() {
            m[hk] = r.hour;
            m[mk] = r.minute;
          });
        }
      },
    );
  }
}
