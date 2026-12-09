import 'package:flutter/material.dart';

import '../models/farm_state.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  int filter = 0; // 0 الكل، 1 حرجة، 2 تنبيهات، 3 معلومات

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final list = c.alerts.where((a) => switch (filter) {
          1 => a.severity == 2,
          2 => a.severity == 1,
          3 => a.severity == 0,
          _ => true,
        }).toList();

    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('التنبيهات', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
              Text('أحداث المزرعة وإشعارات النظام', style: TextStyle(color: AppColors.muted)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: ChoicePills<int>(
              values: const [0, 1, 2, 3],
              selected: filter,
              label: (i) => const ['الكل', 'حرجة', 'تنبيهات', 'معلومات'][i],
              onSelected: (i) => setState(() => filter = i),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(icon: Icons.notifications_off_outlined, title: 'لا توجد تنبيهات', subtitle: 'كل شيء هادئ في المزرعة')
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _AlertTile(a: list[i], st: c.state),
                  ),
          ),
        ]),
      ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  final FarmAlert a;
  final FarmState? st;
  const _AlertTile({required this.a, required this.st});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.severity(a.severity);
    final icon = switch (a.severity) {
      2 => Icons.error_outline_rounded,
      1 => Icons.warning_amber_rounded,
      _ => Icons.info_outline_rounded,
    };
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconBubble(icon, color: color, bg: AppColors.severitySoft(a.severity)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              StatusChip(a.severityLabel, color: color, bg: AppColors.severitySoft(a.severity)),
              const Spacer(),
              Text(agoLabel(a.ageSeconds(st)), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
            const SizedBox(height: 8),
            Text(a.msg, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.4)),
          ]),
        ),
      ]),
    );
  }
}
