import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'models/farm_state.dart';
import 'screens/alerts_screen.dart';
import 'screens/cameras_screen.dart';
import 'screens/connect_screen.dart';
import 'screens/home_screen.dart';
import 'screens/irrigation_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/sensors_screen.dart';
import 'screens/settings_screen.dart';
import 'services/farm_controller.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = FarmController();
  controller.init();
  runApp(SparkFarmApp(controller: controller));
}

class SparkFarmApp extends StatelessWidget {
  final FarmController controller;
  const SparkFarmApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return FarmScope(
      controller: controller,
      child: MaterialApp(
        title: 'مزرعة سبارك الذكية',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const RootGate(),
      ),
    );
  }
}

/// يقرر: شاشة الترحيب ← إضافة مزرعة ← التطبيق الرئيسي
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    if (!c.ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!c.onboarded && c.profiles.isEmpty) return const OnboardingScreen();
    if (c.current == null) return const ConnectScreen(isFirst: true);
    return const MainShell();
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int index = 0;
  StreamSubscription<FarmAlert>? _sub;
  StreamSubscription<String>? _camSub;
  int _seenAlerts = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sub ??= FarmScope.read(context).newAlerts.listen((a) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: AppColors.severity(a.severity),
        content: Row(children: [
          Icon(a.severity == 2 ? Icons.error_outline : Icons.warning_amber_rounded, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(a.msg)),
        ]),
        action: SnackBarAction(label: 'عرض', textColor: Colors.white, onPressed: () => setState(() => index = 3)),
        duration: const Duration(seconds: 5),
      ));
    });
    _camSub ??= FarmScope.read(context).camAlerts.listen((m) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: AppColors.red,
        content: Row(children: [
          const Icon(Icons.photo_camera_outlined, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(m)),
        ]),
        action: SnackBarAction(
          label: 'الكاميرات',
          textColor: Colors.white,
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CamerasScreen())),
        ),
        duration: const Duration(seconds: 6),
      ));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _camSub?.cancel();
    super.dispose();
  }

  void goTo(int i) => setState(() => index = i);

  @override
  Widget build(BuildContext context) {
    final c = FarmScope.of(context);
    final newest = c.alerts.isEmpty ? 0 : c.alerts.first.id;
    if (index == 3) _seenAlerts = newest;
    final hasUnread = newest > _seenAlerts && c.alerts.isNotEmpty && c.alerts.first.severity >= 1;

    return Scaffold(
      body: IndexedStack(index: index, children: [
        HomeScreen(onNavigate: goTo),
        const IrrigationScreen(),
        const SensorsScreen(),
        const AlertsScreen(),
        const SettingsScreen(),
      ]),
      bottomNavigationBar: _BottomNav(index: index, onTap: goTo, alertDot: hasUnread),
    );
  }
}

class _BottomNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final bool alertDot;
  const _BottomNav({required this.index, required this.onTap, required this.alertDot});

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'الرئيسية'),
    (Icons.water_drop_outlined, Icons.water_drop, 'الري'),
    (Icons.monitor_heart_outlined, Icons.monitor_heart, 'الحساسات'),
    (Icons.notifications_none_rounded, Icons.notifications_rounded, 'التنبيهات'),
    (Icons.tune_rounded, Icons.tune_rounded, 'الإعدادات'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          child: Row(
            children: List.generate(_items.length, (i) {
              final sel = i == index;
              final it = _items[i];
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onTap(i),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Stack(clipBehavior: Clip.none, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                        decoration: BoxDecoration(
                          color: sel ? AppColors.greenSoft : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(sel ? it.$2 : it.$1, color: sel ? AppColors.green : AppColors.muted),
                      ),
                      if (i == 3 && alertDot)
                        const Positioned(
                          top: 2,
                          left: 16,
                          child: CircleAvatar(radius: 5, backgroundColor: AppColors.red),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    Text(it.$3,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                          color: sel ? AppColors.green : AppColors.muted,
                        )),
                  ]),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
