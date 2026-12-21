import 'package:equatable/equatable.dart';

/// Immutable snapshot of the active trip card shown in the system notification bar.
class TripNotificationPayload extends Equatable {
  const TripNotificationPayload({
    required this.title,
    required this.statusText,
    this.lockScreenActive = true,
    this.isReconnecting = false,
    this.reconnectBadgeText,
    this.privacyNotice = defaultPrivacyNotice,
  });

  static const String defaultTitle = 'Viaje anónimo activo';
  static const String defaultPrivacyNotice =
      'Sin cuenta ni historial: tu ubicación solo se comparte mientras viajas y se elimina al detener.';

  final String title;
  final String statusText;
  final bool lockScreenActive;
  final bool isReconnecting;
  final String? reconnectBadgeText;
  final String privacyNotice;

  Map<String, Object?> toMap() => <String, Object?>{
        'title': title,
        'statusText': statusText,
        'lockScreenActive': lockScreenActive,
        'isReconnecting': isReconnecting,
        'reconnectBadgeText': reconnectBadgeText,
        'privacyNotice': privacyNotice,
      };

  @override
  List<Object?> get props => [
        title,
        statusText,
        lockScreenActive,
        isReconnecting,
        reconnectBadgeText,
        privacyNotice,
      ];
}

/// Abstraction over platform foreground/background tracking service.
///
/// Allows unit/widget tests and unsupported desktop platforms to run safely
/// with [NoOpBackgroundTrackingService].
abstract interface class BackgroundTrackingService {
  /// Emits whenever the user taps "Detener" directly from the system notification.
  Stream<void> get stopRequests;

  Future<void> initialize();

  /// Requests OS notification permission when required (Android 13+ / iOS).
  Future<bool> requestNotificationPermission();

  Future<bool> startTracking({
    required String sessionId,
    required int variantId,
    required String apiBaseUrl,
    TripNotificationPayload? initialNotification,
  });

  Future<void> updateNotification(TripNotificationPayload payload);

  /// Shows a dismissible alert notification when a trip pauses automatically
  /// while the app is in the background.
  Future<void> showPausedAlert({
    required String title,
    required String body,
  });

  /// Dismisses any previously shown paused-trip alert notification.
  Future<void> clearPausedAlert();

  /// Tracks whether the Flutter UI is currently in the foreground so platform
  /// implementations can keep the system notification synced when leaving the app.
  Future<void> setAppInForeground(bool inForeground);

  Future<void> stopTracking();

  bool get isRunning;
}

/// Safe no-op implementation used on desktop platforms and in tests.
class NoOpBackgroundTrackingService implements BackgroundTrackingService {
  bool _running = false;

  @override
  Stream<void> get stopRequests => const Stream<void>.empty();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<bool> startTracking({
    required String sessionId,
    required int variantId,
    required String apiBaseUrl,
    TripNotificationPayload? initialNotification,
  }) async {
    _running = true;
    return true;
  }

  @override
  Future<void> updateNotification(TripNotificationPayload payload) async {}

  @override
  Future<void> showPausedAlert({
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> clearPausedAlert() async {}

  @override
  Future<void> setAppInForeground(bool inForeground) async {}

  @override
  Future<void> stopTracking() async {
    _running = false;
  }

  @override
  bool get isRunning => _running;
}
