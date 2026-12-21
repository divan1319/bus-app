/// Abstraction over platform foreground/background tracking service.
///
/// Allows unit/widget tests and unsupported desktop platforms to run safely
/// with [NoOpBackgroundTrackingService].
abstract interface class BackgroundTrackingService {
  Future<void> initialize();

  Future<bool> startTracking({
    required String sessionId,
    required int variantId,
    required String apiBaseUrl,
  });

  Future<void> updateNotification({
    required String title,
    required String content,
  });

  Future<void> stopTracking();

  bool get isRunning;
}

/// Safe no-op implementation used on desktop platforms and in tests.
class NoOpBackgroundTrackingService implements BackgroundTrackingService {
  bool _running = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> startTracking({
    required String sessionId,
    required int variantId,
    required String apiBaseUrl,
  }) async {
    _running = true;
    return true;
  }

  @override
  Future<void> updateNotification({
    required String title,
    required String content,
  }) async {}

  @override
  Future<void> stopTracking() async {
    _running = false;
  }

  @override
  bool get isRunning => _running;
}
