import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'theme_preferences_storage.dart';

/// Manages the active [ThemeMode] and persists user overrides.
class ThemeModeCubit extends Cubit<ThemeMode> {
  ThemeModeCubit({
    required this._storage,
    ThemeMode initialMode = ThemeMode.system,
  }) : super(initialMode);

  final ThemePreferencesStorage _storage;

  /// Loads any saved preference from storage and emits it if present.
  Future<void> hydrate() async {
    final saved = await _storage.readThemeMode();
    if (!isClosed && saved != null && saved != state) {
      emit(saved);
    }
  }

  /// Updates the active [ThemeMode] immediately and persists it asynchronously.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode != state) {
      emit(mode);
    }
    await _storage.writeThemeMode(mode);
  }

  /// Cycles through `system -> light -> dark -> system`.
  Future<void> cycleThemeMode() {
    final next = switch (state) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    return setThemeMode(next);
  }
}

/// UI presentation helpers for [ThemeMode].
extension ThemeModeDisplayX on ThemeMode {
  String get displayLabel => switch (this) {
        ThemeMode.system => 'Automático',
        ThemeMode.light => 'Claro',
        ThemeMode.dark => 'Oscuro',
      };

  IconData get icon => switch (this) {
        ThemeMode.system => Icons.brightness_auto_rounded,
        ThemeMode.light => Icons.light_mode_rounded,
        ThemeMode.dark => Icons.dark_mode_rounded,
      };
}
