import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../../domain/services/background_tracking_service.dart';

const String kTripTrackingChannelName = 'org.busapp.commuter/trip_tracking_service';
const String kIosTripCategoryId = 'bus_app_trip_tracking_category';
const String kIosStopTripActionId = 'stop_trip';
const int kTripTrackingNotificationId = 9042;
const int kTripPausedAlertNotificationId = 9043;

/// Platform implementation of [BackgroundTrackingService].
///
/// - **Android:** delegates to the native `TripTrackingForegroundService` via
///   [MethodChannel], rendering a live ongoing notification card matching
///   `TripTrackingBar` (route title, live report counter, lock-screen badge,
///   privacy notice, and a working `Detener` button) under a real
///   `foregroundServiceType="location"` service.
/// - **iOS:** uses `flutter_local_notifications` to display the live trip card
///   with a `Detener` action when the user leaves the app.
/// - **Web / Desktop / Tests:** degrades cleanly to a no-op.
class FlutterBackgroundTrackingService implements BackgroundTrackingService {
  FlutterBackgroundTrackingService({
    MethodChannel? androidChannel,
    this.notifications,
    this.notificationPermissionRequester,
  }) : _androidChannel =
            androidChannel ?? const MethodChannel(kTripTrackingChannelName);

  final MethodChannel _androidChannel;
  @visibleForTesting
  final FlutterLocalNotificationsPlugin? notifications;
  @visibleForTesting
  final Future<bool> Function()? notificationPermissionRequester;

  final StreamController<void> _stopRequestsController =
      StreamController<void>.broadcast();

  bool _initialized = false;
  bool _running = false;
  bool _inForeground = true;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  bool get _isSupportedMobile => _isAndroid || _isIos;

  FlutterLocalNotificationsPlugin get _resolvedNotifications =>
      notifications ?? FlutterLocalNotificationsPlugin();

  @override
  Stream<void> get stopRequests => _stopRequestsController.stream;

  @override
  bool get isRunning => _running;

  @override
  Future<void> initialize() async {
    if (_initialized || !_isSupportedMobile) return;

    try {
      if (_isAndroid) {
        _androidChannel.setMethodCallHandler(_handleAndroidMethodCall);
        await _androidChannel.invokeMethod<void>('initialize');
        _initialized = true;
        return;
      }

      if (_isIos) {
        final notifications = _resolvedNotifications;
        final darwinSettings = DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          defaultPresentAlert: false,
          defaultPresentBanner: false,
          defaultPresentSound: false,
          defaultPresentBadge: false,
          notificationCategories: <DarwinNotificationCategory>[
            DarwinNotificationCategory(
              kIosTripCategoryId,
              actions: <DarwinNotificationAction>[
                DarwinNotificationAction.plain(
                  kIosStopTripActionId,
                  'Detener',
                  options: const <DarwinNotificationActionOption>{
                    DarwinNotificationActionOption.destructive,
                  },
                ),
              ],
            ),
          ],
        );

        await notifications.initialize(
          settings: InitializationSettings(iOS: darwinSettings),
          onDidReceiveNotificationResponse: _handleIosNotificationResponse,
        );
        _initialized = true;
      }
    } on Object {
      // Safe fallback when platform channels are unavailable (e.g. widget tests).
      _initialized = false;
    }
  }

  Future<dynamic> _handleAndroidMethodCall(MethodCall call) async {
    if (call.method == 'stopRequested') {
      _running = false;
      if (!_stopRequestsController.isClosed) {
        _stopRequestsController.add(null);
      }
    }
  }

  void _handleIosNotificationResponse(NotificationResponse response) {
    if (response.actionId == kIosStopTripActionId &&
        !_stopRequestsController.isClosed) {
      _stopRequestsController.add(null);
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    if (!_isSupportedMobile) return false;

    final customRequester = notificationPermissionRequester;
    if (customRequester != null) {
      return customRequester();
    }

    try {
      if (_isAndroid) {
        final status = await ph.Permission.notification.status;
        if (status.isGranted) return true;
        if (status.isPermanentlyDenied) return false;
        final requested = await ph.Permission.notification.request();
        return requested.isGranted;
      }

      if (_isIos) {
        final granted = await _resolvedNotifications
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(
              alert: true,
              badge: false,
              sound: false,
            );
        return granted ?? false;
      }
    } on Object {
      return false;
    }

    return false;
  }

  @override
  Future<bool> startTracking({
    required String sessionId,
    required int variantId,
    required String apiBaseUrl,
    TripNotificationPayload? initialNotification,
  }) async {
    if (!_isSupportedMobile) return false;
    if (!_initialized) {
      await initialize();
      if (!_initialized) return false;
    }

    final payload = initialNotification ??
        const TripNotificationPayload(
          title: TripNotificationPayload.defaultTitle,
          statusText: 'Enviando ubicación…',
        );

    try {
      if (_isAndroid) {
        final started = await _androidChannel.invokeMethod<bool>(
          'startTracking',
          <String, Object?>{
            'sessionId': sessionId,
            'variantId': variantId,
            'apiBaseUrl': apiBaseUrl,
            'notification': payload.toMap(),
          },
        );
        _running = started ?? false;
        return _running;
      }

      if (_isIos) {
        _running = true;
        if (!_inForeground) {
          await _showIosActiveNotification(payload);
        }
        return true;
      }
    } on Object {
      _running = false;
      return false;
    }

    return false;
  }

  @override
  Future<void> updateNotification(TripNotificationPayload payload) async {
    if (!_isSupportedMobile || !_running) return;

    try {
      if (_isAndroid) {
        await _androidChannel.invokeMethod<void>(
          'updateNotification',
          payload.toMap(),
        );
        return;
      }

      if (_isIos && !_inForeground) {
        await _showIosActiveNotification(payload);
      }
    } on Object {
      // Ignore notification update errors on detached services.
    }
  }

  @override
  Future<void> showPausedAlert({
    required String title,
    required String body,
  }) async {
    if (!_isSupportedMobile) return;

    try {
      if (_isAndroid) {
        await _androidChannel.invokeMethod<void>(
          'showPausedAlert',
          <String, Object?>{'title': title, 'body': body},
        );
        return;
      }

      if (_isIos) {
        await _resolvedNotifications.show(
          id: kTripPausedAlertNotificationId,
          title: title,
          body: body,
          notificationDetails: const NotificationDetails(
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentBanner: true,
              presentList: true,
              presentSound: true,
            ),
          ),
        );
      }
    } on Object {
      // Ignore notification errors when platform channels are unavailable.
    }
  }

  @override
  Future<void> clearPausedAlert() async {
    if (!_isSupportedMobile) return;

    try {
      if (_isAndroid) {
        await _androidChannel.invokeMethod<void>('clearPausedAlert');
        return;
      }

      if (_isIos) {
        await _resolvedNotifications.cancel(id: kTripPausedAlertNotificationId);
      }
    } on Object {
      // Ignore clear errors.
    }
  }

  @override
  Future<void> setAppInForeground(bool inForeground) async {
    _inForeground = inForeground;
    if (!_isSupportedMobile) return;

    try {
      if (_isAndroid) {
        await _androidChannel.invokeMethod<void>(
          'setAppInForeground',
          <String, Object?>{'inForeground': inForeground},
        );
        return;
      }

      if (_isIos) {
        if (inForeground) {
          await _resolvedNotifications.cancel(id: kTripTrackingNotificationId);
          await _resolvedNotifications.cancel(
            id: kTripPausedAlertNotificationId,
          );
        }
      }
    } on Object {
      // Ignore lifecycle bridge errors.
    }
  }

  @override
  Future<void> stopTracking() async {
    if (!_isSupportedMobile || !_running) {
      _running = false;
      return;
    }

    try {
      if (_isAndroid) {
        await _androidChannel.invokeMethod<void>('stopTracking');
      } else if (_isIos) {
        await _resolvedNotifications.cancel(id: kTripTrackingNotificationId);
      }
    } on Object {
      // Ignore stop errors so teardown always completes cleanly.
    } finally {
      _running = false;
    }
  }

  Future<void> _showIosActiveNotification(
    TripNotificationPayload payload,
  ) async {
    final subtitle = payload.reconnectBadgeText ??
        (payload.lockScreenActive ? 'Activo con pantalla bloqueada' : null);
    final body = '${payload.statusText}\n${payload.privacyNotice}';

    await _resolvedNotifications.show(
      id: kTripTrackingNotificationId,
      title: payload.title,
      body: body,
      notificationDetails: NotificationDetails(
        iOS: DarwinNotificationDetails(
          subtitle: subtitle,
          categoryIdentifier: kIosTripCategoryId,
          presentAlert: false,
          presentBanner: false,
          presentList: true,
          presentSound: false,
          presentBadge: false,
        ),
      ),
    );
  }
}
