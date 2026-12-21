import 'package:bus_app_commuter/core/theme/theme_mode_cubit.dart';
import 'package:bus_app_commuter/core/theme/theme_preferences_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('ThemeModeCubit', () {
    test('defaults to ThemeMode.system', () async {
      final storage = InMemoryThemeStorage();
      final cubit = ThemeModeCubit(storage: storage);

      expect(cubit.state, ThemeMode.system);
      await cubit.close();
    });

    test('hydrate restores saved ThemeMode from storage', () async {
      final storage = InMemoryThemeStorage(initialMode: ThemeMode.dark);
      final cubit = ThemeModeCubit(storage: storage);

      await cubit.hydrate();

      expect(cubit.state, ThemeMode.dark);
      await cubit.close();
    });

    test('cycleThemeMode transitions system -> light -> dark -> system and persists',
        () async {
      final storage = InMemoryThemeStorage();
      final cubit = ThemeModeCubit(storage: storage);

      await cubit.cycleThemeMode();
      expect(cubit.state, ThemeMode.light);
      expect(storage.storedMode, ThemeMode.light);

      await cubit.cycleThemeMode();
      expect(cubit.state, ThemeMode.dark);
      expect(storage.storedMode, ThemeMode.dark);

      await cubit.cycleThemeMode();
      expect(cubit.state, ThemeMode.system);
      expect(storage.storedMode, ThemeMode.system);

      await cubit.close();
    });
  });

  group('SharedPreferencesThemeStorage codec', () {
    test('encodes and decodes all ThemeMode values', () {
      for (final mode in ThemeMode.values) {
        final encoded = SharedPreferencesThemeStorage.encode(mode);
        expect(SharedPreferencesThemeStorage.decode(encoded), mode);
      }
      expect(SharedPreferencesThemeStorage.decode('unknown'), isNull);
      expect(SharedPreferencesThemeStorage.decode(null), isNull);
    });
  });
}
