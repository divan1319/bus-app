import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/route_variant.dart';

/// Visual styling helpers ensuring Ida (outbound) and Vuelta (inbound) variants
/// are clearly distinguishable on the map and in chips.
abstract final class RouteColorUtils {
  /// Parses a `#RRGGBB` or `RRGGBB` hex string, falling back to [AppTheme.primary].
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
    return AppTheme.primary;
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
    // Shift hue noticeably and darken slightly for unambiguous Ida vs Vuelta.
    final shiftedHue = (hsl.hue + 145) % 360;
    final shiftedLightness = (hsl.lightness * 0.82).clamp(0.24, 0.45);
    return hsl
        .withHue(shiftedHue)
        .withSaturation((hsl.saturation + 0.1).clamp(0.45, 0.9))
        .withLightness(shiftedLightness)
        .toColor();
  }

  /// Whether the polyline for [direction] should be rendered dashed.
  static bool isDashed(RouteDirection direction) =>
      direction == RouteDirection.inbound;
}
