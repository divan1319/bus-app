import 'package:bus_app_commuter/core/theme/app_design_tokens.dart';
import 'package:bus_app_commuter/core/theme/app_theme.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_variant.dart';
import 'package:bus_app_commuter/features/routes/presentation/utils/route_color_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('AppTheme', () {
    test('light and dark themes provide pure monochrome palettes and semantic extensions',
        () {
      final light = AppTheme.light;
      final dark = AppTheme.dark;

      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.colorScheme.primary, AppTheme.inkPrimaryLight);
      expect(dark.colorScheme.primary, AppTheme.inkPrimaryDark);

      final lightSemantics = light.extension<AppSemanticColors>();
      final darkSemantics = dark.extension<AppSemanticColors>();
      expect(lightSemantics, isNotNull);
      expect(darkSemantics, isNotNull);
      expect(lightSemantics!.warningContainer, isNot(darkSemantics!.warningContainer));
      expect(lightSemantics.floatingSurface, isNot(darkSemantics.floatingSurface));

      final mid = lightSemantics.lerp(darkSemantics, 0.5);
      expect(mid.floatingSurface, isNot(lightSemantics.floatingSurface));
      expect(mid.floatingSurface, isNot(darkSemantics.floatingSurface));
    });
  });

  group('RouteColorUtils adaptive helpers', () {
    test('lifts dark route colors for readability in dark mode', () {
      const darkBlue = Color(0xFF1D4ED8);
      final adaptedDark = RouteColorUtils.adaptiveForBrightness(
        darkBlue,
        Brightness.dark,
      );
      final hsl = HSLColor.fromColor(adaptedDark);
      expect(hsl.lightness, greaterThanOrEqualTo(0.56));
    });

    test('adapts inbound direction differently from outbound in dark mode', () {
      final outColor = RouteColorUtils.adaptiveForDirection(
        '#1D4ED8',
        RouteDirection.outbound,
        Brightness.dark,
      );
      final inColor = RouteColorUtils.adaptiveForDirection(
        '#1D4ED8',
        RouteDirection.inbound,
        Brightness.dark,
      );
      expect(outColor, isNot(inColor));
      expect(HSLColor.fromColor(inColor).lightness, greaterThanOrEqualTo(0.56));
    });

    test('contrastForeground selects white on dark and ink on light colors', () {
      expect(RouteColorUtils.contrastForeground(const Color(0xFF09090B)), Colors.white);
      expect(
        RouteColorUtils.contrastForeground(const Color(0xFFFAFAFA)),
        AppTheme.inkPrimaryLight,
      );
    });
  });
}
