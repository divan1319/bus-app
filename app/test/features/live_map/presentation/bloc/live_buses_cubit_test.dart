import 'dart:async';

import 'package:bus_app_commuter/core/network/backoff_policy.dart';
import 'package:bus_app_commuter/features/live_map/data/repositories/live_buses_repository_impl.dart';
import 'package:bus_app_commuter/features/live_map/domain/entities/live_bus.dart';
import 'package:bus_app_commuter/features/live_map/domain/repositories/live_buses_repository.dart';
import 'package:bus_app_commuter/features/live_map/presentation/bloc/live_buses_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockLiveBusesRepository extends Mock implements LiveBusesRepository {}

void main() {
  group('LiveBusesRepositoryImpl.parseEventData', () {
    test('parses report_count, confidence, and skips malformed bus items', () {
      const payload = '''
      {
        "variant_id": 1,
        "server_ts": "2026-12-20T12:00:00Z",
        "buses": [
          {"session_id": "s1", "lat": 13.6985, "lng": -89.2240, "speed": 8.4, "heading": 275.0, "updated_at": "2026-12-20T12:00:00Z", "report_count": 3, "confidence": "high"},
          {"session_id": "s2", "lat": 13.6990, "lng": -89.2250, "speed": 6.0, "heading": 270.0, "updated_at": "2026-12-20T12:00:00Z", "report_count": 2},
          {"session_id": "s3", "lat": 13.7000, "lng": -89.2260, "speed": 5.0, "heading": 265.0, "updated_at": "2026-12-20T12:00:00Z", "report_count": 0},
          {"session_id": "", "lat": 13.6985, "lng": -89.2240},
          {"lat": 13.6985}
        ]
      }
      ''';

      final buses = LiveBusesRepositoryImpl.parseEventData(payload);
      expect(buses, isNotNull);
      expect(buses!.length, 3);

      expect(buses[0].sessionId, 's1');
      expect(buses[0].reportCount, 3);
      expect(buses[0].confidence, BusConfidence.high);

      expect(buses[1].sessionId, 's2');
      expect(buses[1].reportCount, 2);
      expect(buses[1].confidence, BusConfidence.medium);

      expect(buses[2].sessionId, 's3');
      expect(buses[2].reportCount, 1);
      expect(buses[2].confidence, BusConfidence.low);
    });

    test('returns null for malformed JSON', () {
      expect(LiveBusesRepositoryImpl.parseEventData('{not-json'), isNull);
      expect(LiveBusesRepositoryImpl.parseEventData('[]'), isNull);
    });
  });

  group('LiveBusesCubit', () {
    late _MockLiveBusesRepository repository;

    setUp(() {
      repository = _MockLiveBusesRepository();
    });

    test('cancels previous subscription when switching variants and on close',
        () async {
      var cancelledFirst = false;
      var cancelledSecond = false;
      final firstController = StreamController<List<LiveBus>>(
        onCancel: () => cancelledFirst = true,
      );
      final secondController = StreamController<List<LiveBus>>(
        onCancel: () => cancelledSecond = true,
      );

      when(() => repository.watchVariant(1))
          .thenAnswer((_) => firstController.stream);
      when(() => repository.watchVariant(2))
          .thenAnswer((_) => secondController.stream);

      final cubit = LiveBusesCubit(repository: repository);
      await cubit.watchVariant(1);
      expect(cancelledFirst, isFalse);

      await cubit.watchVariant(2);
      expect(cancelledFirst, isTrue);
      expect(cancelledSecond, isFalse);

      secondController.add([
        LiveBus(
          sessionId: 's2',
          lat: 13.7,
          lng: -89.2,
          speed: 5,
          heading: 90,
          updatedAt: DateTime.utc(2026, 12, 20, 12),
          reportCount: 3,
          confidence: BusConfidence.high,
        ),
      ]);
      await pumpEventQueue();
      expect(cubit.state.buses.length, 1);
      expect(cubit.state.buses.first.confidence, BusConfidence.high);

      await cubit.close();
      expect(cancelledSecond, isTrue);

      await firstController.close();
      await secondController.close();
    });

    test(
        'reconnects with exponential backoff on SSE error while preserving buses',
        () async {
      final first = StreamController<List<LiveBus>>();
      final second = StreamController<List<LiveBus>>();
      var watchCalls = 0;

      when(() => repository.watchVariant(1)).thenAnswer((_) {
        watchCalls++;
        return watchCalls == 1 ? first.stream : second.stream;
      });

      final bus = LiveBus(
        sessionId: 'cluster-1',
        lat: 13.6985,
        lng: -89.2240,
        speed: 7.2,
        heading: 180,
        updatedAt: DateTime.utc(2026, 12, 20, 12),
        reportCount: 2,
        confidence: BusConfidence.medium,
      );

      final cubit = LiveBusesCubit(
        repository: repository,
        backoffPolicy: BackoffPolicy(
          initialDelay: const Duration(milliseconds: 30),
          maxDelay: const Duration(milliseconds: 100),
        ),
      );

      await cubit.watchVariant(1);
      first.add([bus]);
      await pumpEventQueue();
      expect(cubit.state.status, LiveBusesStatus.live);
      expect(cubit.state.buses, [bus]);

      first.addError(Exception('network drop'));
      await pumpEventQueue();

      expect(cubit.state.status, LiveBusesStatus.reconnecting);
      expect(cubit.state.reconnectAttempt, 1);
      expect(cubit.state.buses, [bus]);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      await pumpEventQueue();
      expect(watchCalls, 2);

      second.add([bus]);
      await pumpEventQueue();
      expect(cubit.state.status, LiveBusesStatus.live);
      expect(cubit.state.reconnectAttempt, 0);

      await cubit.close();
      await first.close();
      await second.close();
    });

    test('clear() and close() cancel pending reconnect timer', () async {
      final first = StreamController<List<LiveBus>>();
      var watchCalls = 0;
      when(() => repository.watchVariant(1)).thenAnswer((_) {
        watchCalls++;
        return first.stream;
      });

      final cubit = LiveBusesCubit(
        repository: repository,
        backoffPolicy: BackoffPolicy(
          initialDelay: const Duration(milliseconds: 50),
          maxDelay: const Duration(milliseconds: 50),
        ),
      );

      await cubit.watchVariant(1);
      first.addError(Exception('drop'));
      await pumpEventQueue();
      expect(cubit.state.status, LiveBusesStatus.reconnecting);

      await cubit.clear();
      expect(cubit.state.status, LiveBusesStatus.idle);

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(watchCalls, 1);

      await cubit.close();
      await first.close();
    });
  });
}
