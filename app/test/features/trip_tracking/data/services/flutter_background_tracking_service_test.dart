import 'package:bus_app_commuter/features/trip_tracking/data/services/flutter_background_tracking_service.dart';
import 'package:bus_app_commuter/features/trip_tracking/domain/services/background_tracking_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(kTripTrackingChannelName);
  late List<MethodCall> calls;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      if (call.method == 'startTracking') {
        return true;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'Android channel initializes, starts/updates/stops tracking, and bridges stopRequested back to Dart',
    () async {
      final service = FlutterBackgroundTrackingService(
        androidChannel: channel,
        notificationPermissionRequester: () async => true,
      );

      expect(await service.requestNotificationPermission(), isTrue);

      await service.initialize();
      expect(calls.map((c) => c.method), ['initialize']);

      const initialPayload = TripNotificationPayload(
        title: 'Ruta 11AB (Ida)',
        statusText: 'Enviando ubicación…',
        lockScreenActive: true,
      );
      final started = await service.startTracking(
        sessionId: 'sess-99',
        variantId: 11,
        apiBaseUrl: 'https://api.busapp.test',
        initialNotification: initialPayload,
      );
      expect(started, isTrue);
      expect(service.isRunning, isTrue);

      final startArgs = calls.last.arguments as Map<dynamic, dynamic>;
      expect(startArgs['sessionId'], 'sess-99');
      expect(startArgs['variantId'], 11);
      expect(startArgs['apiBaseUrl'], 'https://api.busapp.test');
      expect(
        (startArgs['notification'] as Map<dynamic, dynamic>)['title'],
        'Ruta 11AB (Ida)',
      );

      const livePayload = TripNotificationPayload(
        title: 'Ruta 11AB (Ida)',
        statusText: 'En vivo · 4 reportes',
        lockScreenActive: true,
      );
      await service.updateNotification(livePayload);
      expect(calls.last.method, 'updateNotification');
      expect(
        (calls.last.arguments as Map<dynamic, dynamic>)['statusText'],
        'En vivo · 4 reportes',
      );

      await service.setAppInForeground(false);
      expect(calls.last.method, 'setAppInForeground');
      expect(
        (calls.last.arguments as Map<dynamic, dynamic>)['inForeground'],
        isFalse,
      );

      // Simulate user tapping "Detener" inside the Android notification card.
      var stopEvents = 0;
      final sub = service.stopRequests.listen((_) => stopEvents++);
      final encodedCall = const StandardMethodCodec().encodeMethodCall(
        const MethodCall('stopRequested'),
      );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        kTripTrackingChannelName,
        encodedCall,
        (_) {},
      );
      await pumpEventQueue();

      expect(stopEvents, 1);
      expect(service.isRunning, isFalse);

      await service.showPausedAlert(
        title: 'Viaje pausado: fuera de ruta',
        body: 'Te alejaste ~200 m.',
      );
      expect(calls.last.method, 'showPausedAlert');

      await service.clearPausedAlert();
      expect(calls.last.method, 'clearPausedAlert');

      await sub.cancel();
    },
  );
}
