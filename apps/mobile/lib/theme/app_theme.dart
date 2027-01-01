import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, kIsWeb;

class AppPalette {
  const AppPalette._();

  static const Color ink = Color(0xFF17212B);
  static const Color mutedInk = Color(0xFF52606D);
  static const Color paper = Color(0xFFF6F3EC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFD8D1C3);
  static const Color primary = Color(0xFF8E2F2F);
  static const Color primarySoft = Color(0xFFF2E4DF);
  static const Color teal = Color(0xFF146C66);
  static const Color success = Color(0xFF17643A);
  static const Color successSoft = Color(0xFFE6F4EC);
  static const Color warning = Color(0xFF7A4B00);
  static const Color warningSoft = Color(0xFFFBF0D9);
  static const Color error = Color(0xFFA31D14);
  static const Color errorSoft = Color(0xFFFCE8E5);
  static const Color info = Color(0xFF1557A4);
  static const Color infoSoft = Color(0xFFE8F0FB);
}

class AppTheme {
  const AppTheme._();

  /// 统一中文排版字体，避免桌面端按字形回退到多种字体导致“格式混乱”。
  static String? get _platformFontFamily {
    if (kIsWeb) {
      return null;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
        return 'Microsoft YaHei UI';
      case TargetPlatform.android:
        return 'sans-serif';
      default:
        return null;
    }
  }

  static const List<String> _fontFallback = <String>[
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
    'Noto Sans SC',
    'Source Han Sans SC',
    'sans-serif',
  ];

  static ThemeData light() {
    final fontFamily = _platformFontFamily;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppPalette.primary,
          brightness: Brightness.light,
        ).copyWith(
          primary: AppPalette.primary,
          onPrimary: Colors.white,
          secondary: AppPalette.teal,
          onSecondary: Colors.white,
          surface: AppPalette.surface,
          onSurface: AppPalette.ink,
          error: AppPalette.error,
          onError: Colors.white,
        );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppPalette.paper,
      focusColor: AppPalette.primarySoft,
      fontFamily: fontFamily,
      fontFamilyFallback: _fontFallback,
      visualDensity: VisualDensity.standard,
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: fontFamily,
        fontFamilyFallback: _fontFallback,
        bodyColor: AppPalette.ink,
        displayColor: AppPalette.ink,
      ),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamily: fontFamily,
        fontFamilyFallback: _fontFallback,
        bodyColor: AppPalette.ink,
        displayColor: AppPalette.ink,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppPalette.surface,
        foregroundColor: AppPalette.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: const DividerThemeData(
        color: AppPalette.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppPalette.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: AppPalette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: AppPalette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: AppPalette.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: AppPalette.error),
        ),
      ),
    );
  }
}
