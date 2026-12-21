import 'dart:typed_data';

import 'package:bus_app_commuter/core/config/app_config.dart';
import 'package:bus_app_commuter/core/error/failure.dart';
import 'package:bus_app_commuter/core/error/result.dart';
import 'package:bus_app_commuter/core/location/location_service.dart';
import 'package:bus_app_commuter/core/map/flutter_map_adapter.dart';
import 'package:bus_app_commuter/core/map/map_models.dart';
import 'package:bus_app_commuter/core/network/api_client.dart';
import 'package:bus_app_commuter/core/theme/app_theme.dart';
import 'package:bus_app_commuter/core/theme/theme_mode_cubit.dart';
import 'package:bus_app_commuter/core/theme/theme_preferences_storage.dart';
import 'package:bus_app_commuter/features/live_map/domain/entities/live_bus.dart';
import 'package:bus_app_commuter/features/live_map/domain/repositories/live_buses_repository.dart';
import 'package:bus_app_commuter/features/live_map/presentation/bloc/live_buses_cubit.dart';
import 'package:bus_app_commuter/features/live_map/presentation/screens/home_map_screen.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/bus_route.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/bus_stop.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/place_result.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_search_bundle.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_suggestion.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_transfer_suggestion.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_variant.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_variant_detail.dart';
import 'package:bus_app_commuter/features/routes/domain/repositories/routes_repository.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/get_routes.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/get_variant_detail.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/search_direct_routes.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/search_places.dart';
import 'package:bus_app_commuter/features/routes/presentation/bloc/route_search_bloc.dart';
import 'package:bus_app_commuter/features/routes/presentation/bloc/routes_cubit.dart';
import 'package:bus_app_commuter/features/trip_tracking/domain/repositories/telemetry_repository.dart';
import 'package:bus_app_commuter/features/trip_tracking/presentation/bloc/trip_tracking_bloc.dart';
import 'package:bus_app_commuter/features/trip_tracking/presentation/widgets/trip_tracking_bar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal 1x1 transparent PNG used so map widget tests never hit the network.
final Uint8List _transparentTilePng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _MemoryTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_transparentTilePng);
  }
}

class _FakeRoutesRepository implements RoutesRepository {
  @override
  Future<Result<List<BusRoute>>> getRoutes() async {
    return const Success([
      BusRoute(
        id: 1,
        code: '42',
        name: 'Centro - Salvador del Mundo',
        description: 'Alameda Roosevelt',
        colorHex: '#1D4ED8',
        isActive: true,
        variants: [
          RouteVariant(
            id: 1,
            routeId: 1,
            direction: RouteDirection.outbound,
            label: 'Hacia Salvador del Mundo',
            isActive: true,
          ),
          RouteVariant(
            id: 2,
            routeId: 1,
            direction: RouteDirection.inbound,
            label: 'Hacia Centro Histórico',
            isActive: true,
          ),
        ],
      ),
    ]);
  }

  @override
  Future<Result<RouteVariantDetail>> getVariantDetail(int variantId) async {
    return Success(
      RouteVariantDetail(
        id: variantId,
        routeId: 1,
        routeCode: '42',
        routeName: 'Centro - Salvador del Mundo',
        colorHex: '#1D4ED8',
        direction: variantId == 2
            ? RouteDirection.inbound
            : RouteDirection.outbound,
        label: 'Hacia Salvador del Mundo',
        isActive: true,
        points: const [
          GeoPoint(lat: 13.6970, lng: -89.2182),
          GeoPoint(lat: 13.6985, lng: -89.2240),
        ],
        stops: const [],
      ),
    );
  }

  @override
  Future<Result<List<PlaceResult>>> searchPlaces(String query) async =>
      const Success([]);

  @override
  Future<Result<List<RouteSuggestion>>> searchDirectRoutes({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
  }) async =>
      const Success([]);

  @override
  Future<Result<RouteSearchBundle>> searchRoutes({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
    bool includeTransfers = true,
  }) async =>
      const Success(RouteSearchBundle());
}

class _FakeLiveBusesRepository implements LiveBusesRepository {
  @override
  Stream<List<LiveBus>> watchVariant(int variantId) => const Stream.empty();
}

class _FakeTelemetryRepository implements TelemetryRepository {
  @override
  Future<Result<void>> sendPing({
    required String sessionId,
    required int variantId,
    required double lat,
    required double lng,
    required double speed,
    required double heading,
    required DateTime timestamp,
  }) async =>
      const Success(null);

  @override
  Future<Result<void>> stopSession(String sessionId) async =>
      const Success(null);
}

class _FakeLocationService implements LocationService {
  @override
  Future<LocationPermissionStatus> checkPermission() async =>
      LocationPermissionStatus.denied;

  @override
  Future<Result<LocationPoint>> getCurrentPosition() async =>
      const Err(PermissionFailure());

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Stream<LocationPoint> positionStream({int distanceFilterMeters = 15}) =>
      const Stream.empty();

  @override
  Future<LocationPermissionStatus> requestPermission() async =>
      LocationPermissionStatus.denied;
}

void main() {
  testWidgets('HomeMapScreen renders map, search bar, tracking bar, and catalog',
      (tester) async {
    final routesRepo = _FakeRoutesRepository();
    final locationService = _FakeLocationService();

    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<RoutesCubit>(
              create: (_) => RoutesCubit(
                getRoutes: GetRoutes(routesRepo),
                getVariantDetail: GetVariantDetail(routesRepo),
              ),
            ),
            BlocProvider<RouteSearchBloc>(
              create: (_) => RouteSearchBloc(
                searchPlaces: SearchPlaces(routesRepo),
                searchDirectRoutes: SearchDirectRoutes(routesRepo),
              ),
            ),
            BlocProvider<LiveBusesCubit>(
              create: (_) => LiveBusesCubit(
                repository: _FakeLiveBusesRepository(),
              ),
            ),
            BlocProvider<TripTrackingBloc>(
              create: (_) => TripTrackingBloc(
                locationService: locationService,
                telemetryRepository: _FakeTelemetryRepository(),
              ),
            ),
          ],
          child: HomeMapScreen(
            appConfig: AppConfig.fromEnvironment(),
            locationService: locationService,
            tileProvider: _MemoryTileProvider(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text('¿A dónde vas? Buscar rutas'), findsOneWidget);
    expect(find.text('Rutas disponibles'), findsOneWidget);
  });

  testWidgets('FlutterMapAdapter shows OSM attribution and live bus slot',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutterMapAdapter(
            initialCenter: const GeoPoint(
              lat: AppConfig.sanSalvadorLat,
              lng: AppConfig.sanSalvadorLng,
            ),
            tileProvider: _MemoryTileProvider(),
            liveBusLayerBuilder: (_) => const FlutterMapLiveBusLayer(
              markers: [
                LiveBusMarker(
                  id: 'bus-1',
                  position: GeoPoint(
                    lat: AppConfig.sanSalvadorLat,
                    lng: AppConfig.sanSalvadorLng,
                  ),
                  color: Color(0xFF1D4ED8),
                  label: '42',
                  freshnessSeconds: 12,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('hace 12 s'), findsOneWidget);
  });

  testWidgets('FlutterMapLiveBusLayer renders Alta, Media, and Baja confidence badges',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FlutterMap(
            options: MapOptions(
              initialCenter: LatLng(
                AppConfig.sanSalvadorLat,
                AppConfig.sanSalvadorLng,
              ),
              initialZoom: 14,
            ),
            children: [
              FlutterMapLiveBusLayer(
                markers: [
                  LiveBusMarker(
                    id: 'bus-high',
                    position: GeoPoint(
                      lat: AppConfig.sanSalvadorLat,
                      lng: AppConfig.sanSalvadorLng,
                    ),
                    color: Color(0xFF1D4ED8),
                    label: '42',
                    reportCount: 3,
                    confidence: 1.0,
                    freshnessSeconds: 5,
                  ),
                  LiveBusMarker(
                    id: 'bus-med',
                    position: GeoPoint(
                      lat: AppConfig.sanSalvadorLat + 0.002,
                      lng: AppConfig.sanSalvadorLng + 0.002,
                    ),
                    color: Color(0xFF0F766E),
                    label: '101',
                    reportCount: 2,
                    confidence: 0.66,
                  ),
                  LiveBusMarker(
                    id: 'bus-low',
                    position: GeoPoint(
                      lat: AppConfig.sanSalvadorLat - 0.002,
                      lng: AppConfig.sanSalvadorLng - 0.002,
                    ),
                    color: Color(0xFF6D28D9),
                    label: '52',
                    reportCount: 1,
                    confidence: 0.33,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Alta · 3'), findsOneWidget);
    expect(find.text('Media · 2'), findsOneWidget);
    expect(find.text('Baja · 1'), findsOneWidget);
  });

  group('ApiClient.mapDioException', () {
    RequestOptions options() => RequestOptions(path: '/api/v1/telemetry/ping');

    test('maps 422 immobile envelope to ImmobileFailure', () {
      final err = DioException(
        requestOptions: options(),
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: options(),
          statusCode: 422,
          data: <String, dynamic>{
            'status': 'immobile',
            'stationary_seconds': 185,
            'error': <String, dynamic>{
              'code': 'immobile',
              'message': 'Session paused due to prolonged immobility',
            },
          },
        ),
      );

      final failure = ApiClient.mapDioException(err);
      expect(failure, isA<ImmobileFailure>());
      expect((failure as ImmobileFailure).stationarySeconds, 185);
    });

    test('maps 422 off_route envelope to OffRouteFailure', () {
      final err = DioException(
        requestOptions: options(),
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: options(),
          statusCode: 422,
          data: <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'off_route',
              'message': 'Fuera del corredor',
              'distance_meters': 184.5,
            },
          },
        ),
      );

      final failure = ApiClient.mapDioException(err);
      expect(failure, isA<OffRouteFailure>());
      expect((failure as OffRouteFailure).distanceMeters, 184.5);
    });

    test('maps 429 rate_limited with Retry-After header to RateLimitFailure',
        () {
      final err = DioException(
        requestOptions: options(),
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: options(),
          statusCode: 429,
          headers: Headers.fromMap(const {
            'retry-after': ['15'],
          }),
          data: <String, dynamic>{
            'error': <String, dynamic>{
              'code': 'rate_limited',
              'message': 'Espera antes de enviar otro ping',
            },
          },
        ),
      );

      final failure = ApiClient.mapDioException(err);
      expect(failure, isA<RateLimitFailure>());
      expect((failure as RateLimitFailure).retryAfterSeconds, 15);
    });
  });

  test('AppConfig uses San Salvador defaults and real user agent', () {
    final config = AppConfig.fromEnvironment();
    expect(config.userAgentPackageName, 'org.busapp.commuter');
    expect(config.defaultCenterLat, 13.6929);
    expect(config.defaultCenterLng, -89.2182);
    expect(config.defaultZoom, 13.5);
    expect(config.tileUrl, AppConfig.defaultTileUrl);
  });

  testWidgets('HomeMapScreen toggles theme mode persistently and supports dark mode',
      (tester) async {
    final routesRepo = _FakeRoutesRepository();
    final locationService = _FakeLocationService();
    final themeStorage = InMemoryThemeStorage();
    final themeCubit = ThemeModeCubit(storage: themeStorage);
    addTearDown(themeCubit.close);

    await tester.pumpWidget(
      BlocProvider<ThemeModeCubit>.value(
        value: themeCubit,
        child: BlocBuilder<ThemeModeCubit, ThemeMode>(
          builder: (context, mode) {
            return MaterialApp(
              themeMode: mode,
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              home: MultiBlocProvider(
                providers: [
                  BlocProvider<RoutesCubit>(
                    create: (_) => RoutesCubit(
                      getRoutes: GetRoutes(routesRepo),
                      getVariantDetail: GetVariantDetail(routesRepo),
                    ),
                  ),
                  BlocProvider<RouteSearchBloc>(
                    create: (_) => RouteSearchBloc(
                      searchPlaces: SearchPlaces(routesRepo),
                      searchDirectRoutes: SearchDirectRoutes(routesRepo),
                    ),
                  ),
                  BlocProvider<LiveBusesCubit>(
                    create: (_) => LiveBusesCubit(
                      repository: _FakeLiveBusesRepository(),
                    ),
                  ),
                  BlocProvider<TripTrackingBloc>(
                    create: (_) => TripTrackingBloc(
                      locationService: locationService,
                      telemetryRepository: _FakeTelemetryRepository(),
                    ),
                  ),
                ],
                child: HomeMapScreen(
                  appConfig: AppConfig.fromEnvironment(),
                  locationService: locationService,
                  tileProvider: _MemoryTileProvider(),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byIcon(Icons.brightness_auto_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.brightness_auto_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(themeCubit.state, ThemeMode.light);
    expect(themeStorage.storedMode, ThemeMode.light);

    await tester.tap(find.byIcon(Icons.light_mode_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(themeCubit.state, ThemeMode.dark);
    expect(themeStorage.storedMode, ThemeMode.dark);
    expect(find.byIcon(Icons.dark_mode_rounded), findsOneWidget);
  });

  testWidgets(
      'Selecting a route shows focused detail view with stop timeline and floating callout',
      (tester) async {
    final routesRepo = _FakeRoutesWithStopsRepository();
    final locationService = _FakeLocationService();
    final routesCubit = RoutesCubit(
      getRoutes: GetRoutes(routesRepo),
      getVariantDetail: GetVariantDetail(routesRepo),
    );
    addTearDown(routesCubit.close);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MultiBlocProvider(
          providers: [
            BlocProvider<RoutesCubit>.value(value: routesCubit),
            BlocProvider<RouteSearchBloc>(
              create: (_) => RouteSearchBloc(
                searchPlaces: SearchPlaces(routesRepo),
                searchDirectRoutes: SearchDirectRoutes(routesRepo),
              ),
            ),
            BlocProvider<LiveBusesCubit>(
              create: (_) => LiveBusesCubit(
                repository: _FakeLiveBusesRepository(),
              ),
            ),
            BlocProvider<TripTrackingBloc>(
              create: (_) => TripTrackingBloc(
                locationService: locationService,
                telemetryRepository: _FakeTelemetryRepository(),
              ),
            ),
          ],
          child: HomeMapScreen(
            appConfig: AppConfig.fromEnvironment(),
            locationService: locationService,
            tileProvider: _MemoryTileProvider(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await routesCubit.selectRoute(routesCubit.state.routes.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('Centro - Salvador del Mundo'), findsOneWidget);
    expect(find.text('Iniciar viaje (anónimo)'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Paradas (2)'), findsOneWidget);
    expect(find.text('Plaza Salvador del Mundo'), findsOneWidget);

    await tester.tap(find.text('Plaza Salvador del Mundo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Frente al monumento'), findsWidgets);
  });

  testWidgets('TripTrackingBar renders active and warning states cleanly in dark mode',
      (tester) async {
    final bloc = TripTrackingBloc(
      locationService: _FakeLocationService(),
      telemetryRepository: _FakeTelemetryRepository(),
    );
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: BlocProvider<TripTrackingBloc>.value(
            value: bloc,
            child: const TripTrackingBar(
              selectedVariantId: 1,
              selectedVariantLabel: 'Ruta 42 (Ida)',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Iniciar viaje (anónimo)'), findsOneWidget);

    bloc.emit(
      const TripActive(
        sessionId: 'sess-1',
        variantId: 1,
        pingsSent: 4,
        backgroundActive: true,
        isReconnecting: true,
        reconnectAttempt: 2,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Ruta 42 (Ida)'), findsOneWidget);
    expect(find.text('Detener'), findsOneWidget);
    expect(find.text('Sin red · reintentando (#2)'), findsOneWidget);

    bloc.emit(const TripPausedOffRoute(variantId: 1, distanceMeters: 210));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Viaje pausado: fuera de ruta'), findsOneWidget);

    bloc.emit(const TripPausedImmobile(variantId: 1, stationarySeconds: 180));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Viaje pausado por inmovilidad'), findsOneWidget);
  });

  testWidgets(
      'HomeMapScreen reopens route search automatically after picking origin on map, but not on cancel',
      (tester) async {
    final routesRepo = _FakeRoutesRepository();
    final locationService = _FakeLocationService();
    final searchBloc = RouteSearchBloc(
      searchPlaces: SearchPlaces(routesRepo),
      searchDirectRoutes: SearchDirectRoutes(routesRepo),
    );
    addTearDown(searchBloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<RoutesCubit>(
              create: (_) => RoutesCubit(
                getRoutes: GetRoutes(routesRepo),
                getVariantDetail: GetVariantDetail(routesRepo),
              ),
            ),
            BlocProvider<RouteSearchBloc>.value(value: searchBloc),
            BlocProvider<LiveBusesCubit>(
              create: (_) => LiveBusesCubit(
                repository: _FakeLiveBusesRepository(),
              ),
            ),
            BlocProvider<TripTrackingBloc>(
              create: (_) => TripTrackingBloc(
                locationService: locationService,
                telemetryRepository: _FakeTelemetryRepository(),
              ),
            ),
          ],
          child: HomeMapScreen(
            appConfig: AppConfig.fromEnvironment(),
            locationService: locationService,
            tileProvider: _MemoryTileProvider(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Open search card and activate map pick mode for Origin.
    await tester.tap(find.text('¿A dónde vas? Buscar rutas'));
    await tester.pumpAndSettle();
    expect(find.text('Buscar ruta'), findsOneWidget);

    await tester.tap(find.byTooltip('Elegir Origen en el mapa'));
    await tester.pumpAndSettle();
    expect(find.text('Buscar ruta'), findsNothing);
    expect(find.text('Toca el mapa para marcar tu origen'), findsOneWidget);

    // Pick origin on the map -> search card should reopen automatically with Origin filled.
    searchBloc.add(
      const SearchMapPointPicked(GeoPoint(lat: 13.6695, lng: -89.1921)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Buscar ruta'), findsOneWidget);
    expect(find.text('Origen (13.6695, -89.1921)'), findsOneWidget);

    // Activate map pick mode for Destination, then cancel -> search card stays closed
    // and closed pill summarizes the already selected Origin.
    await tester.tap(find.byTooltip('Elegir Destino en el mapa'));
    await tester.pumpAndSettle();
    expect(find.text('Buscar ruta'), findsNothing);
    expect(find.text('Toca el mapa para marcar tu destino'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Buscar ruta'), findsNothing);
    expect(
      find.text('Origen (13.6695, -89.1921) → ¿A dónde vas?'),
      findsOneWidget,
    );
  });

  testWidgets(
      'HomeMapScreen search card does not overflow when keyboard reduces viewport height',
      (tester) async {
    final routesRepo = _FakeRoutesRepository();
    final locationService = _FakeLocationService();
    final searchBloc = RouteSearchBloc(
      searchPlaces: SearchPlaces(routesRepo),
      searchDirectRoutes: SearchDirectRoutes(routesRepo),
    );
    addTearDown(searchBloc.close);

    const legA = RouteSuggestion(
      variantId: 1,
      routeId: 1,
      routeCode: '11-b',
      routeName: 'Santo Tomas - Centro',
      colorHex: '#6366F1',
      direction: RouteDirection.outbound,
      label: 'Santo Tomas - Centro',
      originWalkMeters: 10,
      destinationWalkMeters: 334,
      totalWalkMeters: 344,
      originFraction: 0.1,
      destinationFraction: 0.8,
    );
    const legB = RouteSuggestion(
      variantId: 2,
      routeId: 2,
      routeCode: '42',
      routeName: 'Centro - UCA',
      colorHex: '#3B82F6',
      direction: RouteDirection.outbound,
      label: 'Centro - UCA',
      originWalkMeters: 0,
      destinationWalkMeters: 66,
      totalWalkMeters: 66,
      originFraction: 0.2,
      destinationFraction: 0.7,
    );
    const legC = RouteSuggestion(
      variantId: 3,
      routeId: 3,
      routeCode: '101-A',
      routeName: 'Centro - Santa Tecla',
      colorHex: '#10B981',
      direction: RouteDirection.outbound,
      label: 'Centro - Santa Tecla',
      originWalkMeters: 145,
      destinationWalkMeters: 60,
      totalWalkMeters: 205,
      originFraction: 0.3,
      destinationFraction: 0.9,
    );

    searchBloc.emit(
      const RouteSearchState(
        origin: SearchPoint(
          label: 'Origen (13.6751, -89.1940)',
          lat: 13.6751,
          lng: -89.1940,
          isFromMap: true,
        ),
        destination: SearchPoint(
          label: 'Parque Cuscatlán',
          lat: 13.6970,
          lng: -89.2182,
        ),
        originQuery: 'Origen (13.6751, -89.1940)',
        destinationQuery: 'Parque Cuscatlán',
        routeStatus: RouteSearchStatus.loaded,
        suggestions: [legA],
        transfers: [
          RouteTransferSuggestion(
            firstLeg: legA,
            secondLeg: legB,
            transferPointName: 'Hospital Rosales',
            transferPoint: GeoPoint(lat: 13.698, lng: -89.205),
            originWalkMeters: 10,
            transferWalkMeters: 0,
            destinationWalkMeters: 66,
            totalWalkMeters: 77,
          ),
          RouteTransferSuggestion(
            firstLeg: legA,
            secondLeg: legC,
            transferPointName: 'Parque Cuscatlán',
            transferPoint: GeoPoint(lat: 13.697, lng: -89.218),
            originWalkMeters: 10,
            transferWalkMeters: 145,
            destinationWalkMeters: 60,
            totalWalkMeters: 215,
          ),
        ],
      ),
    );

    // Simulate a compact phone with a tall keyboard leaving only ~410px above it.
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(top: 32),
            viewInsets: const EdgeInsets.only(bottom: 340),
          ),
          child: child!,
        ),
        home: MultiBlocProvider(
          providers: [
            BlocProvider<RoutesCubit>(
              create: (_) => RoutesCubit(
                getRoutes: GetRoutes(routesRepo),
                getVariantDetail: GetVariantDetail(routesRepo),
              ),
            ),
            BlocProvider<RouteSearchBloc>.value(value: searchBloc),
            BlocProvider<LiveBusesCubit>(
              create: (_) => LiveBusesCubit(
                repository: _FakeLiveBusesRepository(),
              ),
            ),
            BlocProvider<TripTrackingBloc>(
              create: (_) => TripTrackingBloc(
                locationService: locationService,
                telemetryRepository: _FakeTelemetryRepository(),
              ),
            ),
          ],
          child: HomeMapScreen(
            appConfig: AppConfig.fromEnvironment(),
            locationService: locationService,
            tileProvider: _MemoryTileProvider(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Open the search card while keyboard viewInsets are active -> zero RenderFlex overflow.
    await tester.tap(find.text('Origen (13.6751, -89.1940) → Parque Cuscatlán'));
    await tester.pumpAndSettle();

    expect(find.text('Rutas sugeridas (1)'), findsOneWidget);
    expect(find.text('Con 1 transbordo (2)'), findsOneWidget);
  });
}

class _FakeRoutesWithStopsRepository extends _FakeRoutesRepository {
  @override
  Future<Result<RouteVariantDetail>> getVariantDetail(int variantId) async {
    return Success(
      RouteVariantDetail(
        id: variantId,
        routeId: 1,
        routeCode: '42',
        routeName: 'Centro - Salvador del Mundo',
        colorHex: '#1D4ED8',
        direction: variantId == 2
            ? RouteDirection.inbound
            : RouteDirection.outbound,
        label: 'Hacia Salvador del Mundo',
        isActive: true,
        points: const [
          GeoPoint(lat: 13.6970, lng: -89.2182),
          GeoPoint(lat: 13.6985, lng: -89.2240),
        ],
        stops: const [
          BusStop(
            id: 10,
            name: 'Parque Cuscatlán',
            lat: 13.6970,
            lng: -89.2182,
            sequenceOrder: 1,
            referenceNote: 'Costado norte',
          ),
          BusStop(
            id: 11,
            name: 'Plaza Salvador del Mundo',
            lat: 13.6985,
            lng: -89.2240,
            sequenceOrder: 2,
            referenceNote: 'Frente al monumento',
          ),
        ],
      ),
    );
  }
}
