import '../../features/live_map/data/repositories/live_buses_repository_impl.dart';
import '../../features/live_map/domain/repositories/live_buses_repository.dart';
import '../../features/live_map/presentation/bloc/live_buses_cubit.dart';
import '../../features/routes/data/repositories/routes_repository_impl.dart';
import '../../features/routes/domain/repositories/routes_repository.dart';
import '../../features/routes/domain/usecases/get_routes.dart';
import '../../features/routes/domain/usecases/get_variant_detail.dart';
import '../../features/routes/domain/usecases/search_direct_routes.dart';
import '../../features/routes/domain/usecases/search_places.dart';
import '../../features/routes/domain/usecases/search_routes.dart';
import '../../features/routes/presentation/bloc/route_search_bloc.dart';
import '../../features/routes/presentation/bloc/routes_cubit.dart';
import '../../features/trip_tracking/data/repositories/telemetry_repository_impl.dart';
import '../../features/trip_tracking/data/services/flutter_background_tracking_service.dart';
import '../../features/trip_tracking/domain/repositories/telemetry_repository.dart';
import '../../features/trip_tracking/domain/services/background_tracking_service.dart';
import '../../features/trip_tracking/presentation/bloc/trip_tracking_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../location/geolocator_location_service.dart';
import '../location/location_service.dart';
import '../network/api_client.dart';
import '../network/sse_client.dart';
import '../theme/theme_mode_cubit.dart';
import '../theme/theme_preferences_storage.dart';

/// Shared service locator instance for core and feature dependencies.
final GetIt sl = GetIt.instance;

/// Registers both core singletons and feature dependencies.
void configureDependencies({
  AppConfig? config,
  ThemeMode initialThemeMode = ThemeMode.system,
  ThemePreferencesStorage? themeStorage,
}) {
  configureCoreDependencies(
    config: config,
    initialThemeMode: initialThemeMode,
    themeStorage: themeStorage,
  );
  configureFeatureDependencies();
}

/// Registers core singletons. Safe to call once at startup (or after
/// [resetDependencies] in tests).
void configureCoreDependencies({
  AppConfig? config,
  ThemeMode initialThemeMode = ThemeMode.system,
  ThemePreferencesStorage? themeStorage,
}) {
  final resolvedConfig = config ?? AppConfig.fromEnvironment();

  if (!sl.isRegistered<AppConfig>()) {
    sl.registerSingleton<AppConfig>(resolvedConfig);
  }
  if (!sl.isRegistered<ThemePreferencesStorage>()) {
    sl.registerLazySingleton<ThemePreferencesStorage>(
      () => themeStorage ?? SharedPreferencesThemeStorage(),
    );
  }
  if (!sl.isRegistered<ThemeModeCubit>()) {
    sl.registerSingleton<ThemeModeCubit>(
      ThemeModeCubit(
        storage: sl<ThemePreferencesStorage>(),
        initialMode: initialThemeMode,
      ),
    );
  }
  if (!sl.isRegistered<ApiClient>()) {
    sl.registerLazySingleton<ApiClient>(
      () => ApiClient(config: sl<AppConfig>()),
    );
  }
  if (!sl.isRegistered<SseClient>()) {
    sl.registerLazySingleton<SseClient>(
      () => SseClient(config: sl<AppConfig>()),
    );
  }
  if (!sl.isRegistered<LocationService>()) {
    sl.registerLazySingleton<LocationService>(
      () => const GeolocatorLocationService(),
    );
  }
  if (!sl.isRegistered<BackgroundTrackingService>()) {
    sl.registerLazySingleton<BackgroundTrackingService>(
      () => FlutterBackgroundTrackingService(),
    );
  }
}

/// Registers feature repositories, use cases, and BLoC/Cubit factories.
void configureFeatureDependencies() {
  if (!sl.isRegistered<RoutesRepository>()) {
    sl.registerLazySingleton<RoutesRepository>(
      () => RoutesRepositoryImpl(sl<ApiClient>()),
    );
  }
  if (!sl.isRegistered<GetRoutes>()) {
    sl.registerLazySingleton<GetRoutes>(
      () => GetRoutes(sl<RoutesRepository>()),
    );
  }
  if (!sl.isRegistered<GetVariantDetail>()) {
    sl.registerLazySingleton<GetVariantDetail>(
      () => GetVariantDetail(sl<RoutesRepository>()),
    );
  }
  if (!sl.isRegistered<SearchPlaces>()) {
    sl.registerLazySingleton<SearchPlaces>(
      () => SearchPlaces(sl<RoutesRepository>()),
    );
  }
  if (!sl.isRegistered<SearchDirectRoutes>()) {
    sl.registerLazySingleton<SearchDirectRoutes>(
      () => SearchDirectRoutes(sl<RoutesRepository>()),
    );
  }
  if (!sl.isRegistered<SearchRoutes>()) {
    sl.registerLazySingleton<SearchRoutes>(
      () => SearchRoutes(sl<RoutesRepository>()),
    );
  }
  if (!sl.isRegistered<LiveBusesRepository>()) {
    sl.registerLazySingleton<LiveBusesRepository>(
      () => LiveBusesRepositoryImpl(sl<SseClient>()),
    );
  }
  if (!sl.isRegistered<TelemetryRepository>()) {
    sl.registerLazySingleton<TelemetryRepository>(
      () => TelemetryRepositoryImpl(sl<ApiClient>()),
    );
  }

  if (!sl.isRegistered<RoutesCubit>()) {
    sl.registerFactory<RoutesCubit>(
      () => RoutesCubit(
        getRoutes: sl<GetRoutes>(),
        getVariantDetail: sl<GetVariantDetail>(),
      ),
    );
  }
  if (!sl.isRegistered<RouteSearchBloc>()) {
    sl.registerFactory<RouteSearchBloc>(
      () => RouteSearchBloc(
        searchPlaces: sl<SearchPlaces>(),
        searchDirectRoutes: sl<SearchDirectRoutes>(),
        searchRoutes: sl<SearchRoutes>(),
      ),
    );
  }
  if (!sl.isRegistered<LiveBusesCubit>()) {
    sl.registerFactory<LiveBusesCubit>(
      () => LiveBusesCubit(repository: sl<LiveBusesRepository>()),
    );
  }
  if (!sl.isRegistered<TripTrackingBloc>()) {
    sl.registerFactory<TripTrackingBloc>(
      () => TripTrackingBloc(
        locationService: sl<LocationService>(),
        telemetryRepository: sl<TelemetryRepository>(),
        backgroundTrackingService: sl<BackgroundTrackingService>(),
        apiBaseUrl: sl<AppConfig>().apiBaseUrl,
      ),
    );
  }
}

/// Resets all registered dependencies (primarily for tests).
Future<void> resetDependencies() => sl.reset();
