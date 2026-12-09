import 'package:flutter/material.dart';

import '../models/farm_profile.dart';
import '../screens/connect_screen.dart';
import '../screens/fleet_screen.dart';
import '../services/farm_controller.dart';
import '../theme.dart';
import 'common.dart';

/// قائمة سفلية لتبديل المزرعة أو إضافة مزرعة جديدة
Future<void> showFarmSwitcher(BuildContext context) {
  final c = FarmScope.read(context);
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Row(children: [
              const Expanded(child: Text('مزارعي', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
              if (c.profiles.length > 1)
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const FleetScreen()));
                  },
                  icon: const Icon(Icons.dashboard_outlined),
                  label: const Text('لوحة المزارع'),
                ),
            ]),
          ),
          ...c.profiles.map((p) {
            final sel = p.id == c.current?.id;
            return ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              tileColor: sel ? AppColors.greenSoft : null,
              leading: IconBubble(
                p.mode == ConnMode.cloud ? Icons.public : (p.mode == ConnMode.local ? Icons.wifi : Icons.play_circle_outline),
                size: 40,
              ),
              title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(p.modeLabel),
              trailing: sel ? const Icon(Icons.check_circle, color: AppColors.green) : null,
              onTap: () {
                Navigator.pop(ctx);
                if (!sel) c.selectFarm(p);
              },
            );
          }),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const ConnectScreen()));
            },
            icon: const Icon(Icons.add),
            label: const Text('إضافة مزرعة'),
          ),
        ]),
      ),
    ),
  );
}
