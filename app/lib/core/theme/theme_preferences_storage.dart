import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persistence contract for the user's preferred [ThemeMode].
abstract interface class ThemePreferencesStorage {
  Future<ThemeMode?> readThemeMode();

  Future<void> writeThemeMode(ThemeMode mode);
}

/// Persists [ThemeMode] across launches using `shared_preferences`.
class SharedPreferencesThemeStorage implements ThemePreferencesStorage {
  SharedPreferencesThemeStorage({SharedPreferencesAsync? preferences})
      : _preferences = preferences ?? SharedPreferencesAsync();

  static const String storageKey = 'app_theme_mode';

  final SharedPreferencesAsync _preferences;

  @override
  Future<ThemeMode?> readThemeMode() async {
    try {
      final raw = await _preferences.getString(storageKey);
      return decode(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {
    try {
      await _preferences.setString(storageKey, encode(mode));
    } catch (_) {
      // Ignore storage write errors so theme switching remains responsive.
    }
  }

  static String encode(ThemeMode mode) => switch (mode) {
        ThemeMode.system => 'system',
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
      };

  static ThemeMode? decode(String? raw) => switch (raw) {
        'system' => ThemeMode.system,
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => null,
      };
}

/// Lightweight in-memory storage used in unit and widget tests.
class InMemoryThemeStorage implements ThemePreferencesStorage {
  InMemoryThemeStorage({ThemeMode? initialMode}) : _mode = initialMode;

  ThemeMode? _mode;

  ThemeMode? get storedMode => _mode;

  @override
  Future<ThemeMode?> readThemeMode() async => _mode;

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {
    _mode = mode;
  }
}
