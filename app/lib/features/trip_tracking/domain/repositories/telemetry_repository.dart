import '../../../../core/error/result.dart';

/// Contract for submitting anonymous GPS telemetry pings and stopping sessions.
abstract interface class TelemetryRepository {
  Future<Result<void>> sendPing({
    required String sessionId,
    required int variantId,
    required double lat,
    required double lng,
    required double speed,
    required double heading,
    required DateTime timestamp,
  });

  Future<Result<void>> stopSession(String sessionId);
}
