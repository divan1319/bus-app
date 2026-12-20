import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/live_map/presentation/bloc/live_buses_cubit.dart';
import '../../features/live_map/presentation/screens/home_map_screen.dart';
import '../../features/routes/presentation/bloc/route_search_bloc.dart';
import '../../features/routes/presentation/bloc/routes_cubit.dart';
import '../../features/trip_tracking/presentation/bloc/trip_tracking_bloc.dart';
import '../config/app_config.dart';
import '../di/injection.dart';
import '../location/location_service.dart';

/// Builds the root [HomeMapScreen] wired with its required BLoC providers.
Widget buildHomeMapScreen(BuildContext context) {
  return MultiBlocProvider(
    providers: [
      BlocProvider<RoutesCubit>(create: (_) => sl<RoutesCubit>()),
      BlocProvider<RouteSearchBloc>(create: (_) => sl<RouteSearchBloc>()),
      BlocProvider<LiveBusesCubit>(create: (_) => sl<LiveBusesCubit>()),
      BlocProvider<TripTrackingBloc>(create: (_) => sl<TripTrackingBloc>()),
    ],
    child: HomeMapScreen(
      appConfig: sl<AppConfig>(),
      locationService: sl<LocationService>(),
    ),
  );
}

/// Creates the application [GoRouter] instance.
///
/// Defaults `/` to [HomeMapScreen] wrapped in `MultiBlocProvider` using [sl].
GoRouter createAppRouter({
  String initialLocation = '/',
  WidgetBuilder? homeBuilder,
  List<RouteBase> extraRoutes = const [],
}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/',
        name: 'home',
        builder: (context, state) => homeBuilder != null
            ? homeBuilder(context)
            : buildHomeMapScreen(context),
      ),
      ...extraRoutes,
    ],
  );
}

/// Minimal placeholder screen used before feature screens are wired into `/`.
class HomePlaceholderPage extends StatelessWidget {
  const HomePlaceholderPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bus App'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.directions_bus_rounded,
                size: 56,
                color: colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'Transporte público colaborativo',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'San Salvador Centro',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
