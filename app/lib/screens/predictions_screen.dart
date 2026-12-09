import 'package:flutter/material.dart';

import '../services/farm_controller.dart';
import '../services/insights.dart';
import '../services/prediction_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'assistant_screen.dart';

/// التوقعات المبكرة: مشاكل محتملة قبل حدوثها من اتجاهات الحساسات والطقس والطاقة
class PredictionsScreen extends StatefulWidget {
  const PredictionsScreen({super.key});

  @override
  State<PredictionsScreen> createState() => _PredictionsScreenState();
}

class _PredictionsScreenState extends State<PredictionsScreen> {
  List<Prediction>? items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await loadPredictions(FarmScope.read(context));
    if (mounted) setState(() => items = l);
  }

  static IconData _icon(String k) => switch (k) {
        'tank' => Icons.propane_tank_outlined,
        'soil' => Icons.grass_rounded,
        'fungal' => Icons.coronavirus_outlined,
        'ec' => Icons.bolt_rounded,
        'ph' => Icons.science_outlined,
        'power' => Icons.battery_alert_rounded,
        'heat' => Icons.wb_sunny_rounded,
        _ => Icons.thermostat_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final l = items;
    return Scaffold(
      appBar: AppBar(
        title: const Text('التوقعات المبكرة'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              setState(() => items = null);
              _load();
            },
          ),
        ],
      ),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
              children: [
                if (l.where((p) => p.level > 0).isEmpty)
                  const AppCard(
                    color: AppColors.greenSoft,
                    child: Row(children: [
                      Icon(Icons.verified_outlined, color: AppColors.green, size: 30),
                      SizedBox(width: 10),
                      Expanded(child: Text('لا توجد مشاكل متوقعة في الساعات القادمة', style: TextStyle(fontWeight: FontWeight.w800))),
                    ]),
                  ),
                for (final p in l)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: AppCard(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        IconBubble(
                          _icon(p.kind),
                          color: p.level == 2 ? AppColors.red : (p.level == 1 ? AppColors.amber : AppColors.green),
                          bg: p.level == 2 ? AppColors.redSoft : (p.level == 1 ? AppColors.amberSoft : AppColors.greenSoft),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(p.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            Text(p.detail, style: const TextStyle(height: 1.5, color: AppColors.muted)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AssistantScreen(initial: 'اشرح لي التوقعات الحالية وماذا أفعل أولاً')),
                  ),
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('اسأل المساعد الزراعي عنها'),
                ),
                const SizedBox(height: 10),
                const Text(
                  'تُحسب من اتجاه قراءات آخر ساعات (خزان، تربة، EC، pH، رطوبة، حرارة) وتوقعات الطقس وسجل الطاقة. هي تقديرات تساعدك على الاستعداد، لا ضمانات.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.6),
                ),
              ],
            ),
    );
  }
}
