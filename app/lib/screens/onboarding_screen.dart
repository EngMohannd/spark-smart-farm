import 'package:flutter/material.dart';

import '../services/farm_controller.dart';
import '../theme.dart';

class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const features = [
      (Icons.monitor_heart_outlined, 'مراقبة الحساسات لحظة بلحظة'),
      (Icons.settings_remote_outlined, 'تحكم عن بعد وأتمتة ذكية للري والتسميد'),
      (Icons.document_scanner_outlined, 'تشخيص الأمراض بالذكاء الاصطناعي'),
      (Icons.agriculture_outlined, 'إدارة أكثر من مزرعة بحساب واحد'),
    ];
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 12),
            Container(
              height: 240,
              decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(32)),
              child: Stack(children: [
                Positioned(
                  top: -20,
                  left: -20,
                  child: Icon(Icons.eco, size: 180, color: Colors.white.withValues(alpha: 0.08)),
                ),
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), shape: BoxShape.circle),
                      child: const Icon(Icons.spa_rounded, color: Colors.white, size: 64),
                    ),
                    const SizedBox(height: 14),
                    const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.water_drop, color: Colors.white70, size: 20),
                      SizedBox(width: 14),
                      Icon(Icons.thermostat, color: Colors.white70, size: 20),
                      SizedBox(width: 14),
                      Icon(Icons.wifi, color: Colors.white70, size: 20),
                      SizedBox(width: 14),
                      Icon(Icons.science_outlined, color: Colors.white70, size: 20),
                    ]),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 28),
            const Text('مزرعتك الذكية\nبين إيديك',
                style: TextStyle(fontSize: 32, height: 1.25, fontWeight: FontWeight.w900, color: AppColors.text)),
            const SizedBox(height: 12),
            const Text(
              'راقب مزارعك وتحكم بالري والتسميد والأجهزة عن بعد، وشخّص أمراض النباتات بكاميرا جوالك.',
              style: TextStyle(fontSize: 16, height: 1.6, color: AppColors.muted),
            ),
            const SizedBox(height: 20),
            ...features.map((f) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(10)),
                      child: Icon(f.$1, color: AppColors.green, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(f.$2, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  ]),
                )),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: () => _go(context),
              child: const Text('ابدأ الآن'),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => _go(context),
              child: const Text('عندي مزرعة متصلة، تسجيل الدخول',
                  style: TextStyle(fontSize: 15, color: AppColors.green, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  void _go(BuildContext context) {
    // RootGate سيعرض شاشة إضافة المزرعة تلقائياً
    FarmScope.read(context).completeOnboarding();
  }
}
