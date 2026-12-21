import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/route_variant.dart';

/// Visual styling helpers ensuring Ida (outbound) and Vuelta (inbound) variants
/// are clearly distinguishable on the map and readable across Light & Dark themes.
abstract final class RouteColorUtils {
  /// Default vibrant transit fallback when a route color hex is missing/invalid.
  static const Color fallbackRouteColor = Color(0xFF2563EB);

  /// Parses a `#RRGGBB` or `RRGGBB` hex string, falling back to
  /// [fallbackRouteColor] if invalid.
  static Color parseHex(String hex) {
    final normalized = hex.replaceFirst('#', '').trim();
    if (normalized.length == 6) {
      final value = int.tryParse('FF$normalized', radix: 16);
      if (value != null) {
        return Color(value);
      }
    } else if (normalized.length == 8) {
      final value = int.tryParse(normalized, radix: 16);
      if (value != null) {
        return Color(value);
      }
    }
    return fallbackRouteColor;
  }

  /// Returns a visually distinct color for [direction] relative to [baseHex].
  ///
  /// - `outbound` (`Ida`): base route color.
  /// - `inbound` (`Vuelta`): complementary darkened/shifted accent so it stands
  ///   apart clearly from `outbound`.
  /// - `loop` (`Circuito`): base route color.
  static Color colorForDirection(String baseHex, RouteDirection direction) {
    final base = parseHex(baseHex);
    if (direction != RouteDirection.inbound) {
      return base;
    }
    final hsl = HSLColor.fromColor(base);
    final shiftedHue = (hsl.hue + 145) % 360;
    final shiftedLightness = (hsl.lightness * 0.82).clamp(0.24, 0.45);
    return hsl
        .withHue(shiftedHue)
        .withSaturation((hsl.saturation + 0.1).clamp(0.45, 0.9))
        .withLightness(shiftedLightness)
        .toColor();
  }

  /// Adapts [color] for crisp legibility on light or dark surfaces.
  ///
  /// In dark mode, deep saturated colors are lifted in lightness so route
  /// lines, badges, borders, and stop timelines remain vibrant and readable on
  /// obsidian surfaces.
  static Color adaptiveForBrightness(Color color, Brightness brightness) {
    if (brightness == Brightness.light) {
      final hsl = HSLColor.fromColor(color);
      if (hsl.lightness > 0.52) {
        return hsl.withLightness(0.42).toColor();
      }
      return color;
    }

    final hsl = HSLColor.fromColor(color);
    final liftedLightness =
        hsl.lightness < 0.56 ? (hsl.lightness + 0.24).clamp(0.56, 0.70) : hsl.lightness;
    final balancedSaturation = hsl.saturation.clamp(0.45, 0.88);
    return hsl
        .withSaturation(balancedSaturation)
        .withLightness(liftedLightness)
        .toColor();
  }

  /// Convenience helper combining [colorForDirection] and [adaptiveForBrightness].
  static Color adaptiveForDirection(
    String baseHex,
    RouteDirection direction,
    Brightness brightness,
  ) {
    return adaptiveForBrightness(
      colorForDirection(baseHex, direction),
      brightness,
    );
  }

  /// Picks an accessible foreground ink (`white` or deep obsidian) over [background].
  static Color contrastForeground(Color background) {
    return ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : AppTheme.inkPrimaryLight;
  }

  /// Whether the polyline for [direction] should be rendered dashed.
  static bool isDashed(RouteDirection direction) =>
      direction == RouteDirection.inbound;
}
