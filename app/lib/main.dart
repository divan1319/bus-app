import 'package:flutter/widgets.dart';

import 'app.dart';
import 'core/di/injection.dart';
import 'features/trip_tracking/domain/services/background_tracking_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureDependencies();
  await sl<BackgroundTrackingService>().initialize();
  runApp(const BusCommuterApp());
}
