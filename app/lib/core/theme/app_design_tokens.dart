import 'package:material_ui/material_ui.dart';

/// Shared border radii for the pure monochrome minimalist design system.
abstract final class AppRadii {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 22;
  static const double sheet = 28;
  static const double pill = 999;

  static final BorderRadius allXs = BorderRadius.circular(xs);
  static final BorderRadius allSm = BorderRadius.circular(sm);
  static final BorderRadius allMd = BorderRadius.circular(md);
  static final BorderRadius allLg = BorderRadius.circular(lg);
  static final BorderRadius allPill = BorderRadius.circular(pill);
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(sheet),
  );
}

/// Shared spacing scale.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

/// Shared motion durations and easing curves for fluid transitions.
abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 380);
  static const Duration camera = Duration(milliseconds: 380);

  static const Curve curve = Curves.easeOutCubic;
  static const Curve emphasizedCurve = Curves.easeOutQuart;
}

/// Adaptive semantic tokens that stay disciplined in both Light and Dark mode
/// while keeping the chrome pure monochrome.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.live,
    required this.liveContainer,
    required this.onLiveContainer,
    required this.warning,
    required this.warningContainer,
    required this.warningBorder,
    required this.onWarningContainer,
    required this.danger,
    required this.dangerContainer,
    required this.onDangerContainer,
    required this.originPin,
    required this.destinationPin,
    required this.userLocation,
    required this.floatingSurface,
    required this.floatingBorder,
    required this.floatingShadow,
    required this.scrim,
    required this.skeletonBase,
    required this.skeletonHighlight,
    required this.routeCasing,
  });

  final Color live;
  final Color liveContainer;
  final Color onLiveContainer;
  final Color warning;
  final Color warningContainer;
  final Color warningBorder;
  final Color onWarningContainer;
  final Color danger;
  final Color dangerContainer;
  final Color onDangerContainer;
  final Color originPin;
  final Color destinationPin;
  final Color userLocation;
  final Color floatingSurface;
  final Color floatingBorder;
  final Color floatingShadow;
  final Color scrim;
  final Color skeletonBase;
  final Color skeletonHighlight;
  final Color routeCasing;

  /// Light mode semantic tokens ("Paper & Ink").
  static const AppSemanticColors light = AppSemanticColors(
    live: Color(0xFF15803D),
    liveContainer: Color(0xFFDCFCE7),
    onLiveContainer: Color(0xFF14532D),
    warning: Color(0xFFB45309),
    warningContainer: Color(0xFFFEF3C7),
    warningBorder: Color(0xFFF59E0B),
    onWarningContainer: Color(0xFF78350F),
    danger: Color(0xFFDC2626),
    dangerContainer: Color(0xFFFEE2E2),
    onDangerContainer: Color(0xFF991B1B),
    originPin: Color(0xFF0D9488),
    destinationPin: Color(0xFFDC2626),
    userLocation: Color(0xFF2563EB),
    floatingSurface: Color(0xF5FFFFFF),
    floatingBorder: Color(0xFFE4E4E7),
    floatingShadow: Color(0x1A09090B),
    scrim: Color(0x4709090B),
    skeletonBase: Color(0xFFE4E4E7),
    skeletonHighlight: Color(0xFFF4F4F5),
    routeCasing: Color(0xFFFFFFFF),
  );

  /// Dark mode semantic tokens ("Obsidian & Chalk").
  static const AppSemanticColors dark = AppSemanticColors(
    live: Color(0xFF4ADE80),
    liveContainer: Color(0xFF0D2818),
    onLiveContainer: Color(0xFFBBF7D0),
    warning: Color(0xFFFBBF24),
    warningContainer: Color(0xFF291D08),
    warningBorder: Color(0xFF92400E),
    onWarningContainer: Color(0xFFFDE68A),
    danger: Color(0xFFF87171),
    dangerContainer: Color(0xFF2C1113),
    onDangerContainer: Color(0xFFFECACA),
    originPin: Color(0xFF2DD4BF),
    destinationPin: Color(0xFFFB7185),
    userLocation: Color(0xFF60A5FA),
    floatingSurface: Color(0xEB111113),
    floatingBorder: Color(0xFF27272A),
    floatingShadow: Color(0x66000000),
    scrim: Color(0x73000000),
    skeletonBase: Color(0xFF27272A),
    skeletonHighlight: Color(0xFF3F3F46),
    routeCasing: Color(0xFF09090B),
  );

  @override
  AppSemanticColors copyWith({
    Color? live,
    Color? liveContainer,
    Color? onLiveContainer,
    Color? warning,
    Color? warningContainer,
    Color? warningBorder,
    Color? onWarningContainer,
    Color? danger,
    Color? dangerContainer,
    Color? onDangerContainer,
    Color? originPin,
    Color? destinationPin,
    Color? userLocation,
    Color? floatingSurface,
    Color? floatingBorder,
    Color? floatingShadow,
    Color? scrim,
    Color? skeletonBase,
    Color? skeletonHighlight,
    Color? routeCasing,
  }) {
    return AppSemanticColors(
      live: live ?? this.live,
      liveContainer: liveContainer ?? this.liveContainer,
      onLiveContainer: onLiveContainer ?? this.onLiveContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      warningBorder: warningBorder ?? this.warningBorder,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      onDangerContainer: onDangerContainer ?? this.onDangerContainer,
      originPin: originPin ?? this.originPin,
      destinationPin: destinationPin ?? this.destinationPin,
      userLocation: userLocation ?? this.userLocation,
      floatingSurface: floatingSurface ?? this.floatingSurface,
      floatingBorder: floatingBorder ?? this.floatingBorder,
      floatingShadow: floatingShadow ?? this.floatingShadow,
      scrim: scrim ?? this.scrim,
      skeletonBase: skeletonBase ?? this.skeletonBase,
      skeletonHighlight: skeletonHighlight ?? this.skeletonHighlight,
      routeCasing: routeCasing ?? this.routeCasing,
    );
  }

  @override
  AppSemanticColors lerp(
    covariant ThemeExtension<AppSemanticColors>? other,
    double t,
  ) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      live: Color.lerp(live, other.live, t) ?? live,
      liveContainer:
          Color.lerp(liveContainer, other.liveContainer, t) ?? liveContainer,
      onLiveContainer: Color.lerp(onLiveContainer, other.onLiveContainer, t) ??
          onLiveContainer,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t) ??
              warningContainer,
      warningBorder:
          Color.lerp(warningBorder, other.warningBorder, t) ?? warningBorder,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t) ??
              onWarningContainer,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t) ??
          dangerContainer,
      onDangerContainer:
          Color.lerp(onDangerContainer, other.onDangerContainer, t) ??
              onDangerContainer,
      originPin: Color.lerp(originPin, other.originPin, t) ?? originPin,
      destinationPin: Color.lerp(destinationPin, other.destinationPin, t) ??
          destinationPin,
      userLocation:
          Color.lerp(userLocation, other.userLocation, t) ?? userLocation,
      floatingSurface: Color.lerp(floatingSurface, other.floatingSurface, t) ??
          floatingSurface,
      floatingBorder: Color.lerp(floatingBorder, other.floatingBorder, t) ??
          floatingBorder,
      floatingShadow: Color.lerp(floatingShadow, other.floatingShadow, t) ??
          floatingShadow,
      scrim: Color.lerp(scrim, other.scrim, t) ?? scrim,
      skeletonBase:
          Color.lerp(skeletonBase, other.skeletonBase, t) ?? skeletonBase,
      skeletonHighlight:
          Color.lerp(skeletonHighlight, other.skeletonHighlight, t) ??
              skeletonHighlight,
      routeCasing: Color.lerp(routeCasing, other.routeCasing, t) ?? routeCasing,
    );
  }
}
