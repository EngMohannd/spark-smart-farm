import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// الطاقة الشمسية والبطارية: الحالة الحية + إعدادات وضع التوفير
class PowerScreen extends StatefulWidget {
  const PowerScreen({super.key});

  @override
  State<PowerScreen> createState() => _PowerScreenState();
}

class _PowerScreenState extends State<PowerScreen> {
  Map<String, dynamic>? draft;
  bool saving = false;

  static const _presets = [
    ('رصاص-حمض 12V', 11.8, 12.7),
    ('ليثيوم LiFePO4 12V', 12.0, 13.4),
    ('رصاص-حمض 24V', 23.6, 25.4),
    ('ليثيوم LiFePO4 24V', 24.0, 26.8),
  ];

  double _n(String k, double d) => (draft![k] as num?)?.toDouble() ?? d;

  Future<void> _save(FarmController c) async {
    setState(() => saving = true);
    final r = await c.saveConfig({'power': draft});
    if (!mounted) return;
    setState(() => saving = false);
    showResult(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final st = c.state;
    final cfg = c.section('power');
    if (draft == null && cfg.isNotEmpty) draft = jsonDecode(jsonEncode(cfg)) as Map<String, dynamic>;

    return Scaffold(
      appBar: AppBar(title: const Text('الطاقة الشمسية والبطارية')),
      bottomNavigationBar: draft == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FilledButton(
                  onPressed: saving ? null : () => _save(c),
                  child: saving ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('حفظ الإعدادات'),
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        children: [
          if (st != null) PowerCard(st: st, expanded: true),
          if (draft == null)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(icon: Icons.cloud_sync_outlined, title: 'بانتظار إعدادات الجهاز', subtitle: 'حدّث برنامج ESP32 للإصدار 1.2 أو أحدث'),
            )
          else ...[
            SectionTitle(Icons.settings_outlined, 'الإعدادات'),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تفعيل مراقبة الطاقة', style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text('يتطلب حساس INA219 على ناقل I2C (العنوان 0x40)'),
                  value: draft!['en'] == true,
                  onChanged: (v) => setState(() => draft!['en'] = v),
                ),
                const Divider(),
                const Text('نوع البطارية', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _presets.map((p) {
                    final sel = (_n('vEmpty', 0) - p.$2).abs() < 0.05 && (_n('vFull', 0) - p.$3).abs() < 0.05;
                    return ChoiceChip(
                      label: Text(p.$1),
                      selected: sel,
                      onSelected: (_) => setState(() {
                        draft!['vEmpty'] = p.$2;
                        draft!['vFull'] = p.$3;
                      }),
                    );
                  }).toList(),
                ),
                NumberStepper(
                  label: 'جهد البطارية فارغة',
                  value: _n('vEmpty', 11.8),
                  step: 0.1,
                  min: 5,
                  max: 60,
                  decimals: 1,
                  unit: 'V',
                  onChanged: (v) => setState(() => draft!['vEmpty'] = v),
                ),
                NumberStepper(
                  label: 'جهد البطارية ممتلئة',
                  value: _n('vFull', 12.7),
                  step: 0.1,
                  min: 5,
                  max: 60,
                  decimals: 1,
                  unit: 'V',
                  onChanged: (v) => setState(() => draft!['vFull'] = v),
                ),
                const Divider(),
                NumberStepper(
                  label: 'وضع التوفير تحت',
                  value: _n('saveAt', 40),
                  step: 5,
                  min: 10,
                  max: 80,
                  unit: '%',
                  onChanged: (v) => setState(() => draft!['saveAt'] = v.round()),
                ),
                NumberStepper(
                  label: 'الوضع الحرج تحت',
                  value: _n('critAt', 20),
                  step: 5,
                  min: 5,
                  max: 60,
                  unit: '%',
                  onChanged: (v) => setState(() => draft!['critAt'] = v.round()),
                ),
                NumberStepper(
                  label: 'مقاومة الشنت',
                  value: _n('shuntOhm', 0.1),
                  step: 0.01,
                  min: 0.01,
                  max: 1,
                  decimals: 2,
                  unit: 'Ω',
                  onChanged: (v) => setState(() => draft!['shuntOhm'] = v),
                ),
              ]),
            ),
            SectionTitle(Icons.rule_rounded, 'ماذا يحدث في كل وضع'),
            const AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _ModeRow(AppColors.green, 'طبيعي', 'كل الأتمتة تعمل كما هي.'),
                _ModeRow(AppColors.amber, 'توفير الطاقة',
                    'مدة الري 60% من المعتاد، المروحة تعمل بعد 3 درجات زيادة، والضباب والإنارة متوقفان.'),
                _ModeRow(AppColors.red, 'حرج',
                    'لا مروحة ولا ضباب ولا إنارة ولا جرعات سماد جديدة. الري فقط للقطاع الجاف جداً ولمدة 5 دقائق.'),
                SizedBox(height: 6),
                Text('التحكم اليدوي من التطبيق يبقى متاحاً في كل الأوضاع.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeRow extends StatelessWidget {
  final Color color;
  final String title, body;
  const _ModeRow(this.color, this.title, this.body);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 5), child: CircleAvatar(radius: 5, backgroundColor: color)),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$title: ', style: const TextStyle(fontWeight: FontWeight.w800)),
              TextSpan(text: body),
            ]), style: const TextStyle(height: 1.5)),
          ),
        ]),
      );
}

/// بطاقة الطاقة (تُستخدم في الرئيسية وشاشة الطاقة)
class PowerCard extends StatelessWidget {
  final FarmState st;
  final bool expanded;
  final VoidCallback? onTap;
  const PowerCard({super.key, required this.st, this.expanded = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    if (!st.powerEnabled) {
      return expanded
          ? const AppCard(
              color: AppColors.amberSoft,
              child: Text('مراقبة الطاقة غير مفعّلة. وصّل حساس INA219 ثم فعّلها من الإعدادات أدناه.', style: TextStyle(height: 1.5)),
            )
          : const SizedBox.shrink();
    }
    final pct = st.battPct;
    final mode = st.powerMode;
    final color = !st.powerOk ? AppColors.muted : (mode == 2 ? AppColors.red : (mode == 1 ? AppColors.amber : AppColors.green));
    final charging = (st.battA ?? 0) > 0.05;
    final icon = !st.powerOk
        ? Icons.battery_unknown_rounded
        : charging
            ? Icons.battery_charging_full_rounded
            : ((pct ?? 0) > 60 ? Icons.battery_full_rounded : ((pct ?? 0) > 25 ? Icons.battery_4_bar_rounded : Icons.battery_alert_rounded));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: color, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(st.powerOk ? 'البطارية ${fmt(pct, 0)}%' : 'حساس الطاقة لا يستجيب',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                Text(
                  st.powerOk
                      ? '${charging ? 'تشحن من الألواح' : 'تفريغ'} · ${fmt(st.battV, 1)}V · ${fmt(st.battW?.abs(), 0)}W'
                      : 'تحقق من توصيل INA219',
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ]),
            ),
            StatusChip(st.powerModeLabel, color: color, bg: color.withValues(alpha: 0.12)),
          ]),
          if (st.powerOk) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: (pct ?? 0) / 100, minHeight: 8, color: color, backgroundColor: AppColors.border),
            ),
          ],
          if (expanded && st.powerOk) ...[
            const SizedBox(height: 12),
            Row(children: [
              _mini('شحن اليوم', '${fmt(st.whIn, 0)} Wh', Icons.solar_power_outlined),
              _mini('استهلاك اليوم', '${fmt(st.whOut, 0)} Wh', Icons.power_outlined),
              _mini('التيار', '${fmt(st.battA, 1)} A', Icons.bolt_rounded),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _mini(String l, String v, IconData i) => Expanded(
        child: Column(children: [
          Icon(i, color: AppColors.green, size: 20),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w900)),
          Text(l, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ]),
      );
}
