import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:bus_app_commuter/core/error/failure.dart';
import 'package:bus_app_commuter/core/error/result.dart';
import 'package:bus_app_commuter/core/location/location_service.dart';
import 'package:bus_app_commuter/features/trip_tracking/domain/repositories/telemetry_repository.dart';
import 'package:bus_app_commuter/features/trip_tracking/presentation/bloc/trip_tracking_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockLocationService extends Mock implements LocationService {}

class _MockTelemetryRepository extends Mock implements TelemetryRepository {}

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
  late StreamController<LocationPoint> positionController;
  late bool streamCancelled;
  late DateTime fakeNow;

  setUp(() {
    locationService = _MockLocationService();
    telemetryRepository = _MockTelemetryRepository();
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
  });

  tearDown(() async {
    if (!positionController.isClosed) {
      await positionController.close();
    }
  });

  TripTrackingBloc buildBloc({
    Duration minPingInterval = const Duration(seconds: 10),
  }) {
    return TripTrackingBloc(
      locationService: locationService,
      telemetryRepository: telemetryRepository,
      minPingInterval: minPingInterval,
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
      'idle -> requestingPermission -> active -> pausedOffRoute cancels GPS stream',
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

        bloc.add(const TripStartRequested(7));
        await pumpEventQueue();

        expect(emitted, [
          const TripRequestingPermission(),
          const TripActive(
            sessionId: 'session-uuid-1234',
            variantId: 7,
            pingsSent: 0,
          ),
        ]);

        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();

        expect(
          emitted.last,
          const TripPausedOffRoute(variantId: 7, distanceMeters: 162.4),
        );
        expect(streamCancelled, isTrue);

        await sub.cancel();
        await bloc.close();
      },
    );

    test(
      'active -> stopped calls stopSession once and cancels GPS stream',
      () async {
        when(() => locationService.requestPermission())
            .thenAnswer((_) async => LocationPermissionStatus.granted);
        when(() => telemetryRepository.stopSession('session-uuid-1234'))
            .thenAnswer((_) async => const Success<void>(null));

        final bloc = buildBloc();
        bloc.add(const TripStartRequested(3));
        await pumpEventQueue();

        expect(bloc.state, isA<TripActive>());

        bloc.add(const TripStopRequested());
        await pumpEventQueue();

        expect(bloc.state, const TripStopped());
        expect(streamCancelled, isTrue);
        verify(() => telemetryRepository.stopSession('session-uuid-1234'))
            .called(1);

        await bloc.close();
      },
    );

    test(
      'throttles pings to minimum 10s interval',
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
        bloc.add(const TripStartRequested(1));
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

        await bloc.close();
      },
    );

    test(
      'RateLimitFailure keeps state TripActive without stopping',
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
        bloc.add(const TripStartRequested(2));
        await pumpEventQueue();

        positionController.add(_samplePoint(ts: fakeNow));
        await pumpEventQueue();

        expect(bloc.state, isA<TripActive>());
        expect((bloc.state as TripActive).rateLimited, isTrue);
        expect(streamCancelled, isFalse);

        await bloc.close();
      },
    );

    test('close() cancels active GPS StreamSubscription', () async {
      when(() => locationService.requestPermission())
          .thenAnswer((_) async => LocationPermissionStatus.granted);

      final bloc = buildBloc();
      bloc.add(const TripStartRequested(1));
      await pumpEventQueue();

      expect(streamCancelled, isFalse);
      await bloc.close();
      expect(streamCancelled, isTrue);
    });
  });
}
