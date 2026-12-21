import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_design_tokens.dart';

/// Pure Monochrome Minimalist Material 3 theme ("Paper & Ink" / "Obsidian & Chalk")
/// where interface chrome stays crisp neutral black & white so bus routes and
/// live transit status stand out effortlessly.
abstract final class AppTheme {
  static const Color primary = Color(0xFF09090B); // Rich Obsidian Ink
  static const Color primaryDark = Color(0xFFFAFAFA); // Pure Chalk White
  static const Color secondary = Color(0xFF3F3F46); // Zinc 700
  static const Color tertiary = Color(0xFF71717A); // Zinc 500

  static const Color canvasLight = Color(0xFFFAFAFA);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceSubtleLight = Color(0xFFF4F4F5);
  static const Color surfaceMutedLight = Color(0xFFE4E4E7);
  static const Color borderLight = Color(0xFFE4E4E7);
  static const Color borderStrongLight = Color(0xFFD4D4D8);
  static const Color inkPrimaryLight = Color(0xFF09090B);
  static const Color inkSecondaryLight = Color(0xFF52525B);

  static const Color canvasDark = Color(0xFF09090B);
  static const Color surfaceDark = Color(0xFF111113);
  static const Color surfaceSubtleDark = Color(0xFF18181B);
  static const Color surfaceMutedDark = Color(0xFF27272A);
  static const Color borderDark = Color(0xFF27272A);
  static const Color borderStrongDark = Color(0xFF3F3F46);
  static const Color inkPrimaryDark = Color(0xFFFAFAFA);
  static const Color inkSecondaryDark = Color(0xFFA1A1AA);

  /// Safely resolves [AppSemanticColors] even if a widget is mounted inside a
  /// bare [MaterialApp] during isolated widget tests.
  static AppSemanticColors semanticsOf(BuildContext context) {
    final ext = Theme.of(context).extension<AppSemanticColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? AppSemanticColors.dark
        : AppSemanticColors.light;
  }

  /// Edge-to-edge transparent system bars matching the current [brightness].
  static SystemUiOverlayStyle systemUiOverlayStyle(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static ThemeData get light {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: inkPrimaryLight,
      onPrimary: surfaceLight,
      primaryContainer: surfaceSubtleLight,
      onPrimaryContainer: inkPrimaryLight,
      secondary: secondary,
      onSecondary: surfaceLight,
      secondaryContainer: surfaceSubtleLight,
      onSecondaryContainer: inkPrimaryLight,
      tertiary: tertiary,
      onTertiary: surfaceLight,
      tertiaryContainer: surfaceSubtleLight,
      onTertiaryContainer: inkPrimaryLight,
      error: Color(0xFFDC2626),
      onError: surfaceLight,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF991B1B),
      surface: surfaceLight,
      onSurface: inkPrimaryLight,
      surfaceContainerLowest: surfaceLight,
      surfaceContainerLow: surfaceSubtleLight,
      surfaceContainer: Color(0xFFF1F1F3),
      surfaceContainerHigh: surfaceMutedLight,
      surfaceContainerHighest: Color(0xFFD4D4D8),
      onSurfaceVariant: inkSecondaryLight,
      outline: borderStrongLight,
      outlineVariant: borderLight,
      shadow: Color(0x1F09090B),
      scrim: Color(0x4709090B),
      inverseSurface: surfaceDark,
      onInverseSurface: inkPrimaryDark,
      inversePrimary: inkPrimaryDark,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBackground: canvasLight,
      semantics: AppSemanticColors.light,
    );
  }

  static ThemeData get dark {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: inkPrimaryDark,
      onPrimary: canvasDark,
      primaryContainer: surfaceMutedDark,
      onPrimaryContainer: inkPrimaryDark,
      secondary: Color(0xFFD4D4D8),
      onSecondary: canvasDark,
      secondaryContainer: surfaceSubtleDark,
      onSecondaryContainer: inkPrimaryDark,
      tertiary: Color(0xFFA1A1AA),
      onTertiary: canvasDark,
      tertiaryContainer: surfaceSubtleDark,
      onTertiaryContainer: inkPrimaryDark,
      error: Color(0xFFF87171),
      onError: canvasDark,
      errorContainer: Color(0xFF2C1113),
      onErrorContainer: Color(0xFFFECACA),
      surface: surfaceDark,
      onSurface: inkPrimaryDark,
      surfaceContainerLowest: canvasDark,
      surfaceContainerLow: surfaceSubtleDark,
      surfaceContainer: Color(0xFF1F1F23),
      surfaceContainerHigh: surfaceMutedDark,
      surfaceContainerHighest: Color(0xFF3F3F46),
      onSurfaceVariant: inkSecondaryDark,
      outline: borderStrongDark,
      outlineVariant: borderDark,
      shadow: Color(0x80000000),
      scrim: Color(0x73000000),
      inverseSurface: surfaceLight,
      onInverseSurface: inkPrimaryLight,
      inversePrimary: inkPrimaryLight,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBackground: canvasDark,
      semantics: AppSemanticColors.dark,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Color scaffoldBackground,
    required AppSemanticColors semantics,
  }) {
    final baseTextTheme = scheme.brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;

    final textTheme = baseTextTheme.copyWith(
      titleLarge: baseTextTheme.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: scheme.onSurface,
      ),
      titleMedium: baseTextTheme.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
        color: scheme.onSurface,
      ),
      titleSmall: baseTextTheme.titleSmall?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: scheme.onSurface,
      ),
      bodyLarge: baseTextTheme.bodyLarge?.copyWith(
        fontSize: 15,
        height: 1.35,
        color: scheme.onSurface,
      ),
      bodyMedium: baseTextTheme.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.35,
        color: scheme.onSurface,
      ),
      bodySmall: baseTextTheme.bodySmall?.copyWith(
        fontSize: 12,
        height: 1.3,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: baseTextTheme.labelLarge?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: scheme.onSurface,
      ),
      labelMedium: baseTextTheme.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
      labelSmall: baseTextTheme.labelSmall?.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: scheme.onSurfaceVariant,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBackground,
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      extensions: <ThemeExtension<dynamic>>[semantics],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: systemUiOverlayStyle(scheme.brightness),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.allMd,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        hintStyle: TextStyle(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
          fontSize: 14,
          fontWeight: FontWeight.w400,
        ),
        labelStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.allSm,
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.surfaceContainerHigh,
          disabledForegroundColor: scheme.onSurfaceVariant,
          elevation: 0,
          minimumSize: const Size.fromHeight(46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.allSm,
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          minimumSize: const Size.fromHeight(46),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.allSm,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outlineVariant),
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.allSm,
          ),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.allXs,
          ),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurface,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primary,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.allPill,
        ),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: semantics.floatingSurface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: CircleBorder(
          side: BorderSide(color: semantics.floatingBorder),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: scheme.onInverseSurface,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.allSm,
        ),
        elevation: 4,
      ),
    );
  }
}
