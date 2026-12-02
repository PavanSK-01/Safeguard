import 'package:flutter/material.dart';

/// Colour tokens for the Rider Guard identity.
///
/// The nine brand colours below are the exact values taken from the supplied
/// brand board. Everything else is a dark-theme surface derived from them, so
/// no unrelated accent colour is introduced.
class AppColors {
  const AppColors._();

  // --- brand board ---------------------------------------------------------
  static const Color blackMetal = Color(0xFF050605); // main background
  static const Color innerSpace = Color(0xFF285E5E); // brand teal
  static const Color fennel = Color(0xFF88D19D); // accent + success
  static const Color unbleached = Color(0xFFFCFAF6); // primary text
  static const Color tinFoil = Color(0xFFABB2B2); // secondary text
  static const Color puebloRose = Color(0xFFE87570); // danger + errors
  static const Color goldenWash = Color(0xFFFFFDC7); // warning highlight
  static const Color shadedSteel = Color(0xFF4A4A4A); // neutral elements
  static const Color silverPhoenix = Color(0xFFEAE9F6); // optional accent

  // --- derived dark surfaces (teal-tinted, darkest to lightest) ------------
  static const Color background = blackMetal;
  static const Color surface = Color(0xFF0B1A1A); // main cards
  static const Color surfaceRaised = Color(0xFF123031); // elevated / secondary
  static const Color surfaceSunken = Color(0xFF081312); // insets inside cards
  static const Color outline = Color(0xFF1C3A3A);

  // --- semantic roles ------------------------------------------------------
  static const Color accent = fennel;
  static const Color success = fennel;
  static const Color warning = goldenWash;
  static const Color danger = puebloRose;
  static const Color neutral = shadedSteel;
  static const Color textPrimary = unbleached;
  static const Color textSecondary = tinFoil;
}

/// The 8-point spacing scale, corner radii and touch-target sizes.
class AppMetrics {
  const AppMetrics._();

  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;

  static const double screenPadding = 20;
  static const double cardRadius = 20; // main cards: 18–22
  static const double secondaryRadius = 16; // secondary cards: 14–18
  static const double buttonRadius = 16; // buttons: 14–18
  static const double badgeRadius = 999; // small badges: fully rounded
  static const double borderWidth = 1;

  /// Minimum interactive target (accessibility floor).
  static const double minTouchTarget = 48;

  /// Height of the one prominent primary action.
  static const double primaryActionHeight = 56;
}

/// Typography. DM Sans is bundled locally; no runtime font download is used.
class AppTypography {
  const AppTypography._();

  static const String family = 'DMSans';

  /// Lining, equal-width digits for times, distances and accuracy values.
  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// Applies [tabular] to any style, so numbers never jitter.
  static TextStyle numeric(TextStyle? style) =>
      (style ?? const TextStyle()).copyWith(fontFeatures: tabular);
}

/// Builds the single, dark Material 3 theme used across the application.
///
/// Rider Guard is a dark utility: it is opened outdoors, briefly, and must not
/// glare. A light variant is deliberately not offered.
class RiderGuardTheme {
  const RiderGuardTheme._();

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: AppColors.fennel,
      onPrimary: AppColors.blackMetal,
      secondary: AppColors.innerSpace,
      onSecondary: AppColors.unbleached,
      surface: AppColors.surface,
      onSurface: AppColors.unbleached,
      error: AppColors.puebloRose,
      onError: AppColors.blackMetal,
      outline: AppColors.outline,
    );

    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: AppTypography.family,
    );

    final textTheme = _textTheme(base.textTheme);
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppMetrics.buttonRadius),
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.background,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
          side: const BorderSide(
            color: AppColors.outline,
            width: AppMetrics.borderWidth,
          ),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize:
              const Size.fromHeight(AppMetrics.primaryActionHeight),
          backgroundColor: AppColors.fennel,
          foregroundColor: AppColors.blackMetal,
          shape: buttonShape,
          textStyle: const TextStyle(
            fontFamily: AppTypography.family,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(AppMetrics.minTouchTarget),
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(
            color: AppColors.outline,
            width: AppMetrics.borderWidth,
          ),
          shape: buttonShape,
          textStyle: const TextStyle(
            fontFamily: AppTypography.family,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.fennel,
          minimumSize: const Size(48, AppMetrics.minTouchTarget),
          textStyle: const TextStyle(
            fontFamily: AppTypography.family,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.blackMetal
              : AppColors.tinFoil,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.fennel
              : AppColors.surfaceSunken,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.fennel
              : AppColors.outline,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: AppColors.fennel,
        titleTextStyle: textTheme.titleMedium,
        subtitleTextStyle: textTheme.bodySmall,
        minVerticalPadding: AppMetrics.space12,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.outline,
        space: AppMetrics.space24,
        thickness: AppMetrics.borderWidth,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: AppColors.outline,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceRaised,
        contentTextStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppMetrics.secondaryRadius),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStateProperty.all(
            const TextStyle(
              fontFamily: AppTypography.family,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.fennel,
      ),
    );
  }

  /// Explicit type scale. Headings are not all equally prominent, and body
  /// text is kept calm and readable.
  static TextTheme _textTheme(TextTheme base) {
    return base.copyWith(
      headlineMedium: const TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: -0.2,
      ),
      headlineSmall: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.25,
        letterSpacing: -0.2,
      ),
      titleLarge: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        height: 1.3,
      ),
      titleMedium: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.35,
      ),
      titleSmall: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      bodyLarge: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.45,
      ),
      bodyMedium: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.45,
      ),
      bodySmall: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w400,
        height: 1.4,
      ),
      labelLarge: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
      labelSmall: const TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.3,
      ),
    ).apply(
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    );
  }
}
