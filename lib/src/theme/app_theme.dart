import 'dart:io';

import 'package:flutter/material.dart';

/// The look of the app: cobalt and cyan from the app icon, on cool paper by day
/// and on deep navy by night.
///
/// The two arrows of the icon also carry meaning: everything that leaves this
/// device is `primary` (cobalt), everything that arrives is `secondary` (cyan).
ThemeData buildAppTheme(Brightness brightness, {Locale? locale}) {
  final light = brightness == Brightness.light;
  final colors = light ? _day : _night;
  final base = ThemeData(
    colorScheme: colors,
    fontFamily: _windowsFont(locale),
    fontFamilyFallback: Platform.isWindows ? _windowsFonts : null,
  );
  final text = base.textTheme;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 14);

  OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );

  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    extensions: [light ? AppPalette.day : AppPalette.night],
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: shape, padding: buttonPadding),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        padding: buttonPadding,
        side: BorderSide(color: colors.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: shape),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: inputBorder(colors.outlineVariant),
      enabledBorder: inputBorder(colors.outlineVariant),
      focusedBorder: inputBorder(colors.primary, 2),
    ),
    chipTheme: ChipThemeData(
      shape: shape,
      side: BorderSide(color: colors.outlineVariant),
      backgroundColor: colors.surfaceContainerLowest,
      selectedColor: colors.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      indicatorColor: colors.primaryContainer,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: colors.surfaceContainerLowest,
      indicatorColor: colors.primaryContainer,
      selectedIconTheme: IconThemeData(color: colors.onPrimaryContainer),
      selectedLabelTextStyle: text.labelLarge?.copyWith(
        color: colors.primary,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: text.labelLarge?.copyWith(
        color: colors.onSurfaceVariant,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(99),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
  );
}

/// Colours that have no place in [ColorScheme].
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.online,
    required this.heroStart,
    required this.heroEnd,
  });

  static const day = AppPalette(
    online: Color(0xFF12915A),
    heroStart: Color(0xFF1D52E8),
    heroEnd: Color(0xFF0B2387),
  );
  static const night = AppPalette(
    online: Color(0xFF4CD498),
    heroStart: Color(0xFF1C41B4),
    heroEnd: Color(0xFF0C1A52),
  );

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? day;

  final Color online;

  /// The gradient of the app icon, used behind the pairing code.
  final Color heroStart;
  final Color heroEnd;

  @override
  AppPalette copyWith({Color? online, Color? heroStart, Color? heroEnd}) =>
      AppPalette(
        online: online ?? this.online,
        heroStart: heroStart ?? this.heroStart,
        heroEnd: heroEnd ?? this.heroEnd,
      );

  @override
  AppPalette lerp(AppPalette? other, double t) => AppPalette(
    online: Color.lerp(online, other?.online, t)!,
    heroStart: Color.lerp(heroStart, other?.heroStart, t)!,
    heroEnd: Color.lerp(heroEnd, other?.heroEnd, t)!,
  );
}

final _day =
    ColorScheme.fromSeed(
      seedColor: const Color(0xFF1546D6),
      brightness: Brightness.light,
    ).copyWith(
      primary: const Color(0xFF1546D6),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFDDE6FF),
      onPrimaryContainer: const Color(0xFF0A2A8F),
      secondary: const Color(0xFF007A96),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFD0F2FA),
      onSecondaryContainer: const Color(0xFF00485A),
      error: const Color(0xFFC0262D),
      surface: const Color(0xFFF2F5FB),
      onSurface: const Color(0xFF0E1B3D),
      onSurfaceVariant: const Color(0xFF55627F),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF7F9FD),
      surfaceContainer: const Color(0xFFF0F3FA),
      surfaceContainerHigh: const Color(0xFFE7ECF6),
      surfaceContainerHighest: const Color(0xFFDEE5F2),
      outline: const Color(0xFFA9B5CC),
      outlineVariant: const Color(0xFFDAE1EE),
      surfaceTint: Colors.transparent,
    );

final _night =
    ColorScheme.fromSeed(
      seedColor: const Color(0xFF1546D6),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF8DAEFF),
      onPrimary: const Color(0xFF06205F),
      primaryContainer: const Color(0xFF21397E),
      onPrimaryContainer: const Color(0xFFDCE6FF),
      secondary: const Color(0xFF5AD7F2),
      onSecondary: const Color(0xFF00323E),
      secondaryContainer: const Color(0xFF0E4252),
      onSecondaryContainer: const Color(0xFFC6F3FE),
      error: const Color(0xFFFF9C96),
      surface: const Color(0xFF0B1122),
      onSurface: const Color(0xFFE7ECFA),
      onSurfaceVariant: const Color(0xFF9BA8C7),
      surfaceContainerLowest: const Color(0xFF131C33),
      surfaceContainerLow: const Color(0xFF0F172B),
      surfaceContainer: const Color(0xFF18223C),
      surfaceContainerHigh: const Color(0xFF202C4A),
      surfaceContainerHighest: const Color(0xFF293658),
      outline: const Color(0xFF52618A),
      outlineVariant: const Color(0xFF283454),
      surfaceTint: Colors.transparent,
    );

/// Chinese, Japanese and Korean share code points but not letter shapes, so
/// each language needs its own system font. Without a fixed font Windows also
/// mixes several fonts within one word.
String? _windowsFont(Locale? locale) {
  if (!Platform.isWindows) return null;
  return switch (locale) {
    Locale(languageCode: 'zh', scriptCode: 'Hant') => 'Microsoft JhengHei UI',
    Locale(languageCode: 'zh') => 'Microsoft YaHei UI',
    Locale(languageCode: 'ja') => 'Yu Gothic UI',
    Locale(languageCode: 'ko') => 'Malgun Gothic',
    _ => 'Segoe UI',
  };
}

/// For device and file names in another language than the app.
const _windowsFonts = [
  'Segoe UI',
  'Microsoft YaHei UI',
  'Yu Gothic UI',
  'Malgun Gothic',
];
