import 'package:flutter/material.dart';

/// ألوان مأخوذة من تصميم واجهات "مزرعة سبارك"
class AppColors {
  static const green = Color(0xFF1E6B45);
  static const greenDark = Color(0xFF15553A);
  static const greenLight = Color(0xFF2E8B57);
  static const greenSoft = Color(0xFFE6F2EA);
  static const blue = Color(0xFF2366A8);
  static const blueSoft = Color(0xFFE4EDF7);
  static const bg = Color(0xFFF4F6F5);
  static const card = Colors.white;
  static const text = Color(0xFF17251D);
  static const muted = Color(0xFF6B7A72);
  static const border = Color(0xFFE3E8E5);
  static const red = Color(0xFFC0392B);
  static const redSoft = Color(0xFFFBE9E7);
  static const amber = Color(0xFFCC8A12);
  static const amberSoft = Color(0xFFFDF3E1);
  static const switchOff = Color(0xFF7D8A83);

  static const heroGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFF15553A), Color(0xFF2B8A57)],
  );

  static Color severity(int s) => s == 2 ? red : (s == 1 ? amber : blue);
  static Color severitySoft(int s) => s == 2 ? redSoft : (s == 1 ? amberSoft : blueSoft);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.green, primary: AppColors.green, surface: AppColors.bg),
    scaffoldBackgroundColor: AppColors.bg,
  );
  return base.copyWith(
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.green : AppColors.switchOff),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.green, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.green,
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
