import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:bus_app_commuter/core/error/failure.dart';
import 'package:bus_app_commuter/core/error/result.dart';
import 'package:bus_app_commuter/core/location/location_service.dart';
import 'package:bus_app_commuter/core/network/backoff_policy.dart';
import 'package:bus_app_commuter/features/trip_tracking/domain/repositories/telemetry_repository.dart';
import 'package:bus_app_commuter/features/trip_tracking/domain/services/background_tracking_service.dart';
import 'package:bus_app_commuter/features/trip_tracking/presentation/bloc/trip_tracking_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockLocationService extends Mock implements LocationService {}

class _MockTelemetryRepository extends Mock implements TelemetryRepository {}

class _FakeBackgroundTrackingService implements BackgroundTrackingService {
  final StreamController<void> _stopRequestsController =
      StreamController<void>.broadcast();

  int permissionRequestCalls = 0;
  int startCalls = 0;
  int stopCalls = 0;
  int clearPausedAlertCalls = 0;
  TripNotificationPayload? lastInitialNotification;
  final List<TripNotificationPayload> notificationPayloads = [];
  final List<({String title, String body})> pausedAlerts = [];
  final List<bool> foregroundTransitions = [];
  bool _running = false;

  void emitStopFromNotification() {
    _running = false;
    _stopRequestsController.add(null);
  }

  Future<void> dispose() => _stopRequestsController.close();

  @override
  Stream<void> get stopRequests => _stopRequestsController.stream;

  @override
  bool get isRunning => _running;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestNotificationPermission() async {
    permissionRequestCalls++;
    return true;
  }

  @override
  Future<bool> startTracking({
    required String sessionId,
    required int variantId,
    required String apiBaseUrl,
    TripNotificationPayload? initialNotification,
  }) async {
    startCalls++;
    lastInitialNotification = initialNotification;
    _running = true;
    return true;
  }

  @override
  Future<void> updateNotification(TripNotificationPayload payload) async {
    notificationPayloads.add(payload);
  }

  @override
  Future<void> showPausedAlert({
    required String title,
    required String body,
  }) async {
    pausedAlerts.add((title: title, body: body));
  }

  @override
  Future<void> clearPausedAlert() async {
    clearPausedAlertCalls++;
  }

  @override
  Future<void> setAppInForeground(bool inForeground) async {
    foregroundTransitions.add(inForeground);
  }

  @override
  Future<void> stopTracking() async {
    stopCalls++;
    _running = false;
  }
}

LocationPoint _samplePoint({
  required DateTime ts,
  double lat = 13.6985,
  double lng = -89.2240,
}) {
  return LocationPoint(
    lat: lat,
    lng: lng,
    speedMps: 8.4,
    headingDegrees: 275.0,
    timestamp: ts,
  );
}

void main() {
  late _MockLocationService locationService;
  late _MockTelemetryRepository telemetryRepository;
  late _FakeBackgroundTrackingService backgroundService;
  late StreamController<LocationPoint> positionController;
  late bool streamCancelled;
  late DateTime fakeNow;

  setUp(() {
    locationService = _MockLocationService();
    telemetryRepository = _MockTelemetryRepository();
    backgroundService = _FakeBackgroundTrackingService();
    streamCancelled = false;
    fakeNow = DateTime.utc(2026, 12, 20, 12, 0, 0);

    positionController = StreamController<LocationPoint>.broadcast(
      onCancel: () {
        streamCancelled = true;
      },
    );

    when(
      () => locationService.positionStream(distanceFilterMeters: 15),
    ).thenAnswer((_) => positionController.stream);
    when(
      () => locationService.getCurrentPosition(),
    ).thenAnswer((_) => Completer<Result<LocationPoint>>().future);
  });

  tearDown(() async {
    if (!positionController.isClosed) {
      await positionController.close();
    }
    await backgroundService.dispose();
  });

  TripTrackingBloc buildBloc({
    Duration minPingInterval = const Duration(seconds: 10),
    Duration heartbeatInterval = const Duration(seconds: 15),
    BackoffPolicy? backoffPolicy,
  }) {
    return TripTrackingBloc(
      locationService: locationService,
      telemetryRepository: telemetryRepository,
      backgroundTrackingService: backgroundService,
      backoffPolicy: backoffPolicy ??
          BackoffPolicy(
            initialDelay: const Duration(milliseconds: 30),
            maxDelay: const Duration(milliseconds: 120),
          ),
      apiBaseUrl: 'http://localhost:8080',
      minPingInterval: minPingInterval,
      heartbeatInterval: heartbeatInterval,
      sessionIdGenerator: () => 'session-uuid-1234',
      clock: () => fakeNow,
    );
  }

  group('TripTrackingBloc', () {
    blocTest<TripTrackingBloc, TripTrackingState>(
      'emits TripError when location permission is denied',
      setUp: () {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.denied);
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const TripStartRequested(1)),
      expect: () => [
        const TripRequestingPermission(),
        isA<TripError>()
            .having((s) => s.isPermanentlyDenied, 'isPermanentlyDenied', false),
      ],
    );

    test(
      'idle -> requestingPermission -> active -> pausedOffRoute cancels GPS stream and stops background service',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer(
          (_) async => const Err<void>(OffRouteFailure(distanceMeters: 162.4)),
        );

        final bloc = buildBloc();
        final emitted = <TripTrackingState>[];
        final sub = bloc.stream.listen(emitted.add);

        bloc.add(
          const TripStartRequested(7, variantLabel: 'Ruta 11AB (Ida)'),
        );
        await pumpEventQueue();

        expect(emitted, [
          const TripRequestingPermission(),
          const TripActive(
            sessionId: 'session-uuid-1234',
            variantId: 7,
            variantLabel: 'Ruta 11AB (Ida)',
            pingsSent: 0,
            backgroundActive: true,
          ),
        ]);
        expect(backgroundService.permissionRequestCalls, 1);
        expect(backgroundService.startCalls, 1);
        expect(
          backgroundService.lastInitialNotification,
          const TripNotificationPayload(
            title: 'Ruta 11AB (Ida)',
            statusText: 'Enviando ubicación…',
            lockScreenActive: true,
          ),
        );

        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();

        expect(
          emitted.last,
          const TripPausedOffRoute(
            variantId: 7,
            distanceMeters: 162.4,
            variantLabel: 'Ruta 11AB (Ida)',
          ),
        );
        expect(streamCancelled, isTrue);
        expect(backgroundService.isRunning, isFalse);
        // App is in foreground, so no redundant paused alert notification.
        expect(backgroundService.pausedAlerts, isEmpty);

        await sub.cancel();
        await bloc.close();
      },
    );

    test(
      'ImmobileFailure transitions to TripPausedImmobile and stops stream & background service',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer(
          (_) async =>
              const Err<void>(ImmobileFailure(stationarySeconds: 185)),
        );

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(5));
        await pumpEventQueue();

        expect(backgroundService.isRunning, isTrue);

        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();

        expect(
          bloc.state,
          const TripPausedImmobile(variantId: 5, stationarySeconds: 185),
        );
        expect(streamCancelled, isTrue);
        expect(backgroundService.isRunning, isFalse);

        await bloc.close();
      },
    );

    test(
      'NetworkFailure keeps TripActive alive, updates reconnecting notification, retries with backoff, and recovers on success',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        var pingAttempts = 0;
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer((_) async {
          pingAttempts++;
          if (pingAttempts == 1) {
            return const Err<void>(NetworkFailure());
          }
          return const Success<void>(null);
        });

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(4, variantLabel: 'Ruta 11AB (Ida)'));
        await pumpEventQueue();

        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();

        expect(bloc.state, isA<TripActive>());
        final reconnecting = bloc.state as TripActive;
        expect(reconnecting.isReconnecting, isTrue);
        expect(reconnecting.reconnectAttempt, 1);
        expect(streamCancelled, isFalse);
        expect(
          backgroundService.notificationPayloads.last,
          const TripNotificationPayload(
            title: 'Ruta 11AB (Ida)',
            statusText: 'En vivo · 0 reportes',
            lockScreenActive: true,
            isReconnecting: true,
            reconnectBadgeText: 'Sin red · reintentando (#1)',
          ),
        );

        // Wait for backoff retry timer to fire and succeed.
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await pumpEventQueue();

        expect(pingAttempts, 2);
        final recovered = bloc.state as TripActive;
        expect(recovered.isReconnecting, isFalse);
        expect(recovered.reconnectAttempt, 0);
        expect(recovered.pingsSent, 1);
        expect(
          backgroundService.notificationPayloads.last,
          const TripNotificationPayload(
            title: 'Ruta 11AB (Ida)',
            statusText: 'En vivo · 1 reporte',
            lockScreenActive: true,
          ),
        );

        await bloc.close();
      },
    );

    test(
      'active -> stopped calls stopSession once, cancels GPS stream, and stops background service',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(() => telemetryRepository.stopSession('session-uuid-1234'))
            .thenAnswer((_) async => const Success<void>(null));

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(3));
        await pumpEventQueue();

        expect(bloc.state, isA<TripActive>());
        expect(backgroundService.isRunning, isTrue);

        bloc.add(const TripStopRequested());
        await pumpEventQueue();

        expect(bloc.state, const TripStopped());
        expect(streamCancelled, isTrue);
        expect(backgroundService.isRunning, isFalse);
        verify(() => telemetryRepository.stopSession('session-uuid-1234'))
            .called(1);

        await bloc.close();
      },
    );

    test(
      'tapping Detener in the system notification stops the trip and deletes backend session',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(() => telemetryRepository.stopSession('session-uuid-1234'))
            .thenAnswer((_) async => const Success<void>(null));

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(9, variantLabel: 'Ruta 11AB (Ida)'));
        await pumpEventQueue();

        expect(bloc.state, isA<TripActive>());
        expect(backgroundService.isRunning, isTrue);

        backgroundService.emitStopFromNotification();
        await pumpEventQueue();

        expect(bloc.state, const TripStopped());
        expect(streamCancelled, isTrue);
        expect(backgroundService.isRunning, isFalse);
        verify(() => telemetryRepository.stopSession('session-uuid-1234'))
            .called(1);

        await bloc.close();
      },
    );

    test(
      'leaving the app refreshes the live notification and background off-route shows a paused alert',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        var pingCalls = 0;
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer((_) async {
          pingCalls++;
          if (pingCalls == 1) {
            return const Success<void>(null);
          }
          return const Err<void>(OffRouteFailure(distanceMeters: 215.0));
        });
        when(() => telemetryRepository.stopSession('session-uuid-1234'))
            .thenAnswer((_) async => const Success<void>(null));

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(11, variantLabel: 'Ruta 11AB (Ida)'));
        await pumpEventQueue();

        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();
        final updatesBeforeLeave = backgroundService.notificationPayloads.length;

        // Simulate user exiting the app.
        bloc.add(const TripAppLifecycleChanged(inForeground: false));
        await pumpEventQueue();

        expect(backgroundService.foregroundTransitions, [false]);
        expect(
          backgroundService.notificationPayloads.length,
          updatesBeforeLeave + 1,
        );
        expect(
          backgroundService.notificationPayloads.last,
          const TripNotificationPayload(
            title: 'Ruta 11AB (Ida)',
            statusText: 'En vivo · 1 reporte',
            lockScreenActive: true,
          ),
        );

        // Next ping while backgrounded goes off-route -> shows paused alert.
        fakeNow = fakeNow.add(const Duration(seconds: 12));
        positionController.add(_samplePoint(ts: fakeNow, lat: 13.7100));
        await pumpEventQueue();

        expect(bloc.state, isA<TripPausedOffRoute>());
        expect(backgroundService.pausedAlerts, hasLength(1));
        expect(
          backgroundService.pausedAlerts.single.title,
          'Viaje pausado: fuera de ruta',
        );
        expect(
          backgroundService.pausedAlerts.single.body,
          contains('~215 m'),
        );

        // Returning to app clears the paused alert.
        final clearsBeforeResume = backgroundService.clearPausedAlertCalls;
        bloc.add(const TripAppLifecycleChanged(inForeground: true));
        await pumpEventQueue();

        expect(backgroundService.foregroundTransitions, [false, true]);
        expect(
          backgroundService.clearPausedAlertCalls,
          clearsBeforeResume + 1,
        );

        await bloc.close();
      },
    );

    test(
      'throttles pings to minimum 10s interval and updates foreground notification',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer((_) async => const Success<void>(null));

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(1, variantLabel: 'Ruta 11AB (Ida)'));
        await pumpEventQueue();

        // First GPS point sends immediately.
        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();

        // Second GPS point 4 seconds later must be throttled.
        fakeNow = fakeNow.add(const Duration(seconds: 4));
        positionController.add(_samplePoint(ts: fakeNow, lat: 13.6990));
        await pumpEventQueue();

        verify(
          () => telemetryRepository.sendPing(
            sessionId: 'session-uuid-1234',
            variantId: 1,
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).called(1);

        // Third GPS point 10 seconds after the first sends again.
        fakeNow = fakeNow.add(const Duration(seconds: 6));
        positionController.add(_samplePoint(ts: fakeNow, lat: 13.6995));
        await pumpEventQueue();

        verify(
          () => telemetryRepository.sendPing(
            sessionId: 'session-uuid-1234',
            variantId: 1,
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).called(1);

        expect((bloc.state as TripActive).pingsSent, 2);
        expect(
          backgroundService.notificationPayloads.last,
          const TripNotificationPayload(
            title: 'Ruta 11AB (Ida)',
            statusText: 'En vivo · 2 reportes',
            lockScreenActive: true,
          ),
        );

        await bloc.close();
      },
    );

    test(
      'RateLimitFailure keeps state TripActive without stopping and updates notification',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer(
          (_) async =>
              const Err<void>(RateLimitFailure(retryAfterSeconds: 10)),
        );

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(2, variantLabel: 'Ruta 42 (Ida)'));
        await pumpEventQueue();

        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();

        expect(bloc.state, isA<TripActive>());
        expect((bloc.state as TripActive).rateLimited, isTrue);
        expect(streamCancelled, isFalse);
        expect(
          backgroundService.notificationPayloads.last.statusText,
          'Enviando con calma (límite de frecuencia)',
        );

        await bloc.close();
      },
    );

    test('close() cancels active GPS subscription, retry timer, and background service',
        () async {
      when(() => locationService.requestPermission())
          .thenAnswer((_) async => LocationPermissionStatus.granted);
      var pingCalls = 0;
      when(
        () => telemetryRepository.sendPing(
          sessionId: any(named: 'sessionId'),
          variantId: any(named: 'variantId'),
          lat: any(named: 'lat'),
          lng: any(named: 'lng'),
          speed: any(named: 'speed'),
          heading: any(named: 'heading'),
          timestamp: any(named: 'timestamp'),
        ),
      ).thenAnswer((_) async {
        pingCalls++;
        return const Err<void>(NetworkFailure());
      });

      final bloc = buildBloc(
        backoffPolicy: BackoffPolicy(
          initialDelay: const Duration(milliseconds: 50),
          maxDelay: const Duration(milliseconds: 50),
        ),
      );
      bloc.add(const TripStartRequested(1));
      await pumpEventQueue();

      positionController.add(_samplePoint(ts: fakeNow));
      await pumpEventQueue();
      expect(pingCalls, 1);
      expect(streamCancelled, isFalse);

      await bloc.close();
      expect(streamCancelled, isTrue);
      expect(backgroundService.isRunning, isFalse);

      // Ensure pending retry timer was cancelled and never fires after close().
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(pingCalls, 1);
    });

    test(
      'immediately disconnects off-route stationary user via initial getCurrentPosition even when stream emits nothing',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(() => locationService.getCurrentPosition()).thenAnswer(
          (_) async => Success(
            _samplePoint(ts: fakeNow, lat: 13.6610, lng: -89.2050),
          ),
        );
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer(
          (_) async => const Err<void>(OffRouteFailure(distanceMeters: 3450.0)),
        );

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(42));
        await pumpEventQueue();

        expect(
          bloc.state,
          const TripPausedOffRoute(variantId: 42, distanceMeters: 3450.0),
        );
        expect(streamCancelled, isTrue);
        expect(backgroundService.isRunning, isFalse);

        await bloc.close();
      },
    );

    test(
      'heartbeat polls getCurrentPosition while stationary and disconnects when off-route mid-trip',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        var posCalls = 0;
        when(() => locationService.getCurrentPosition()).thenAnswer((_) async {
          posCalls++;
          if (posCalls == 1) {
            return Success(_samplePoint(ts: fakeNow));
          }
          return Success(
            _samplePoint(ts: fakeNow, lat: 13.6610, lng: -89.2050),
          );
        });
        var pingCalls = 0;
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer((_) async {
          pingCalls++;
          if (pingCalls == 1) {
            return const Success<void>(null);
          }
          return const Err<void>(OffRouteFailure(distanceMeters: 420.5));
        });
        when(() => telemetryRepository.stopSession('session-uuid-1234'))
            .thenAnswer((_) async => const Success<void>(null));

        final bloc = buildBloc(
          minPingInterval: const Duration(milliseconds: 20),
          heartbeatInterval: const Duration(milliseconds: 40),
        );
        bloc.add(const TripStartRequested(7));
        await pumpEventQueue();

        expect(bloc.state, isA<TripActive>());
        expect((bloc.state as TripActive).pingsSent, 1);

        // Advance clock past minPingInterval and let heartbeat fire.
        fakeNow = fakeNow.add(const Duration(seconds: 15));
        await Future<void>.delayed(const Duration(milliseconds: 70));
        await pumpEventQueue();

        expect(
          bloc.state,
          const TripPausedOffRoute(variantId: 7, distanceMeters: 420.5),
        );
        expect(streamCancelled, isTrue);
        expect(backgroundService.isRunning, isFalse);
        verify(() => telemetryRepository.stopSession('session-uuid-1234'))
            .called(1);

        await bloc.close();
      },
    );

    test(
      '404 ServerFailure stops tracking and emits TripError instead of staying silently active',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(() => locationService.getCurrentPosition()).thenAnswer(
          (_) async => Success(_samplePoint(ts: fakeNow)),
        );
        when(
          () => telemetryRepository.sendPing(
            sessionId: any(named: 'sessionId'),
            variantId: any(named: 'variantId'),
            lat: any(named: 'lat'),
            lng: any(named: 'lng'),
            speed: any(named: 'speed'),
            heading: any(named: 'heading'),
            timestamp: any(named: 'timestamp'),
          ),
        ).thenAnswer(
          (_) async => const Err<void>(
            ServerFailure(
              message: 'route variant not found',
              code: 'not_found',
              statusCode: 404,
            ),
          ),
        );

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(999));
        await pumpEventQueue();

        expect(
          bloc.state,
          const TripError(message: 'route variant not found'),
        );
        expect(streamCancelled, isTrue);
        expect(backgroundService.isRunning, isFalse);

        await bloc.close();
      },
    );
  });
}
