import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/di/injection.dart';
import 'core/theme/theme_preferences_storage.dart';
import 'features/trip_tracking/domain/services/background_tracking_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final themeStorage = SharedPreferencesThemeStorage();
  final savedThemeMode = await themeStorage.readThemeMode() ?? ThemeMode.system;

  configureDependencies(
    initialThemeMode: savedThemeMode,
    themeStorage: themeStorage,
  );
  await sl<BackgroundTrackingService>().initialize();
  runApp(const BusCommuterApp());
}
