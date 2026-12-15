import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class EnnvoColors {
  static const Color primaryBlue = Color(0xFF0A84FF);
  static const Color royalBlue = Color(0xFF2563EB);
  static const Color deepRoyalBlue = Color(0xFF1D4ED8);
  static const Color darkRoyalBlue = Color(0xFF1E40AF);
  static const Color skyAccent = Color(0xFF38BDF8);
  static const Color skyDeep = Color(0xFF0284C7);
  static const Color softBlueWash = Color(0xFFF0F7FF);

  static const Color lightCanvas = Color(0xFFFFFFFF);
  static const Color lightFeedBg = Color(0xFFF4F8FF);
  static const Color lightSurface = Color(0xFFF8FAFC);
  static const Color lightDivider = Color(0xFFE2E8F0);
  static const Color lightTextPrimary = Color(0xFF0F172A);
  static const Color lightTextMuted = Color(0xFF64748B);

  static const Color darkCanvas = Color(0xFF080A0F);
  static const Color darkNavBg = Color(0xFF0B0B0E);
  static const Color darkSurface = Color(0xFF11151E);
  static const Color darkCard = Color(0xFF161B26);
  static const Color darkDivider = Color(0x1AFFFFFF);
  static const Color darkTextPrimary = Color(0xFFF8FAFC);
  static const Color darkTextMuted = Color(0xFF94A3B8);

  static const Color goldBookmark = Color(0xFFFACC15);
  static const Color unreadRed = Color(0xFFFE2C55);
  static const Color danger = Color(0xFFE11D48);
  static const Color success = Color(0xFF10B981);
}

SystemUiOverlayStyle ennvoSystemOverlayStyle({required bool isDarkSurface}) {
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: isDarkSurface ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDarkSurface ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: isDarkSurface ? Colors.black : Colors.white,
    systemNavigationBarDividerColor: isDarkSurface ? Colors.transparent : const Color(0xFFF1F5F9),
    systemNavigationBarIconBrightness: isDarkSurface ? Brightness.light : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

class EnnvoTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: EnnvoColors.lightCanvas,
      colorScheme: const ColorScheme.light(
        primary: EnnvoColors.primaryBlue,
        secondary: EnnvoColors.skyAccent,
        surface: EnnvoColors.lightCanvas,
        error: EnnvoColors.danger,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: EnnvoColors.lightCanvas,
        foregroundColor: EnnvoColors.lightTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: EnnvoColors.lightTextPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.2,
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontWeight: FontWeight.w500,
          letterSpacing: -0.4,
          color: EnnvoColors.lightTextPrimary,
        ),
        titleMedium: TextStyle(
          fontWeight: FontWeight.w500,
          color: EnnvoColors.lightTextPrimary,
        ),
        bodyMedium: TextStyle(
          fontWeight: FontWeight.w400,
          color: EnnvoColors.lightTextPrimary,
        ),
        bodySmall: TextStyle(
          fontWeight: FontWeight.w400,
          color: EnnvoColors.lightTextMuted,
        ),
      ),
      dividerColor: EnnvoColors.lightDivider,
    );
  }

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: EnnvoColors.darkCanvas,
      colorScheme: const ColorScheme.dark(
        primary: EnnvoColors.primaryBlue,
        secondary: EnnvoColors.skyAccent,
        surface: EnnvoColors.darkSurface,
        error: EnnvoColors.danger,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: EnnvoColors.darkCanvas,
        foregroundColor: EnnvoColors.darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: EnnvoColors.darkTextPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.2,
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontWeight: FontWeight.w500,
          letterSpacing: -0.4,
          color: EnnvoColors.darkTextPrimary,
        ),
        titleMedium: TextStyle(
          fontWeight: FontWeight.w500,
          color: EnnvoColors.darkTextPrimary,
        ),
        bodyMedium: TextStyle(
          fontWeight: FontWeight.w400,
          color: EnnvoColors.darkTextPrimary,
        ),
        bodySmall: TextStyle(
          fontWeight: FontWeight.w400,
          color: EnnvoColors.darkTextMuted,
        ),
      ),
      dividerColor: EnnvoColors.darkDivider,
    );
  }
}
