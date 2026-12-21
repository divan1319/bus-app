import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../domain/services/background_tracking_service.dart';

const String kTripTrackingChannelId = 'bus_app_trip_tracking';
const String kTripTrackingChannelName = 'Viaje anónimo activo';
const int kTripTrackingNotificationId = 9042;

/// Entry point executed inside the Android/iOS background isolate.
@pragma('vm:entry-point')
Future<void> onBackgroundServiceStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  final notifications = FlutterLocalNotificationsPlugin();
  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(),
  );
  await notifications.initialize(settings: initSettings);

  final updateSub = service.on('updateNotification').listen((event) async {
    final title = event?['title'] as String? ?? 'Viaje anónimo activo';
    final content =
        event?['content'] as String? ?? 'Compartiendo ubicación anónima';

    if (service is AndroidServiceInstance) {
      await service.setForegroundNotificationInfo(
        title: title,
        content: content,
      );
    }

    await notifications.show(
      id: kTripTrackingNotificationId,
      title: title,
      body: content,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          kTripTrackingChannelId,
          kTripTrackingChannelName,
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  });

  service.on('stop').listen((_) async {
    await updateSub.cancel();
    await notifications.cancel(id: kTripTrackingNotificationId);
    await service.stopSelf();
  });
}

/// iOS background fetch/location handler.
@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  return true;
}

/// Platform implementation of [BackgroundTrackingService] backed by
/// `flutter_background_service` and `flutter_local_notifications`.
///
/// Automatically degrades to a safe no-op on non-mobile platforms (web, Linux,
/// macOS, Windows, and widget tests).
class FlutterBackgroundTrackingService implements BackgroundTrackingService {
  FlutterBackgroundTrackingService({
    this._service,
    this._notifications,
  });

  final FlutterBackgroundService? _service;
  final FlutterLocalNotificationsPlugin? _notifications;

  bool _initialized = false;
  bool _running = false;

  bool get _isSupportedMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  FlutterBackgroundService get _resolvedService =>
      _service ?? FlutterBackgroundService();

  FlutterLocalNotificationsPlugin get _resolvedNotifications =>
      _notifications ?? FlutterLocalNotificationsPlugin();

  @override
  bool get isRunning => _running;

  @override
  Future<void> initialize() async {
    if (_initialized || !_isSupportedMobile) return;

    try {
      const channel = AndroidNotificationChannel(
        kTripTrackingChannelId,
        kTripTrackingChannelName,
        description:
            'Muestra el estado de tu viaje anónimo mientras compartes tu ubicación.',
        importance: Importance.low,
      );

      final notifications = _resolvedNotifications;
      await notifications.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      await notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);

      await _resolvedService.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: onBackgroundServiceStart,
          autoStart: false,
          isForegroundMode: true,
          notificationChannelId: kTripTrackingChannelId,
          initialNotificationTitle: 'Viaje anónimo activo',
          initialNotificationContent:
              'Compartiendo tu ubicación de forma anónima',
          foregroundServiceNotificationId: kTripTrackingNotificationId,
          foregroundServiceTypes: const [AndroidForegroundType.location],
        ),
        iosConfiguration: IosConfiguration(
          autoStart: false,
          onForeground: onBackgroundServiceStart,
          onBackground: onIosBackground,
        ),
      );
      _initialized = true;
    } on Object {
      // Safe fallback when plugin channels are unavailable (e.g. tests).
      _initialized = false;
    }
  }

  @override
  Future<bool> startTracking({
    required String sessionId,
    required int variantId,
    required String apiBaseUrl,
  }) async {
    if (!_isSupportedMobile) return false;
    if (!_initialized) {
      await initialize();
      if (!_initialized) return false;
    }

    try {
      final service = _resolvedService;
      final started = await service.startService();
      _running = started;
      if (started) {
        service.invoke('configure', <String, dynamic>{
          'session_id': sessionId,
          'variant_id': variantId,
          'api_base_url': apiBaseUrl,
        });
      }
      return started;
    } on Object {
      _running = false;
      return false;
    }
  }

  @override
  Future<void> updateNotification({
    required String title,
    required String content,
  }) async {
    if (!_isSupportedMobile || !_running) return;
    try {
      _resolvedService.invoke('updateNotification', <String, dynamic>{
        'title': title,
        'content': content,
      });
    } on Object {
      // Ignore notification update errors on detached services.
    }
  }

  @override
  Future<void> stopTracking() async {
    if (!_isSupportedMobile || !_running) {
      _running = false;
      return;
    }
    try {
      _resolvedService.invoke('stop');
    } on Object {
      // Ignore stop invocation errors.
    } finally {
      _running = false;
    }
  }
}
