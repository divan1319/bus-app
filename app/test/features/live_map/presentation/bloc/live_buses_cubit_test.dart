import 'dart:async';

import 'package:bus_app_commuter/features/live_map/data/repositories/live_buses_repository_impl.dart';
import 'package:bus_app_commuter/features/live_map/domain/entities/live_bus.dart';
import 'package:bus_app_commuter/features/live_map/domain/repositories/live_buses_repository.dart';
import 'package:bus_app_commuter/features/live_map/presentation/bloc/live_buses_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockLiveBusesRepository extends Mock implements LiveBusesRepository {}

void main() {
  group('LiveBusesRepositoryImpl.parseEventData', () {
    test('parses valid payload and skips malformed bus items', () {
      const payload = '''
      {
        "variant_id": 1,
        "server_ts": "2026-12-20T12:00:00Z",
        "buses": [
          {"session_id": "s1", "lat": 13.6985, "lng": -89.2240, "speed": 8.4, "heading": 275.0, "updated_at": "2026-12-20T12:00:00Z"},
          {"session_id": "", "lat": 13.6985, "lng": -89.2240},
          {"lat": 13.6985}
        ]
      }
      ''';

      final buses = LiveBusesRepositoryImpl.parseEventData(payload);
      expect(buses, isNotNull);
      expect(buses!.length, 1);
      expect(buses.first.sessionId, 's1');
      expect(buses.first.lat, 13.6985);
      expect(buses.first.lng, -89.2240);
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
        ),
      ]);
      await pumpEventQueue();
      expect(cubit.state.buses.length, 1);

      await cubit.close();
      expect(cancelledSecond, isTrue);

      await firstController.close();
      await secondController.close();
    });
  });
}
