import '../../../../core/error/result.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/repositories/telemetry_repository.dart';

/// [TelemetryRepository] backed by [ApiClient].
class TelemetryRepositoryImpl implements TelemetryRepository {
  const TelemetryRepositoryImpl(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<Result<void>> sendPing({
    required String sessionId,
    required int variantId,
    required double lat,
    required double lng,
    required double speed,
    required double heading,
    required DateTime timestamp,
  }) {
    return _apiClient.post<void>(
      '/api/v1/telemetry/ping',
      data: <String, dynamic>{
        'session_id': sessionId,
        'variant_id': variantId,
        'lat': lat,
        'lng': lng,
        'speed': speed,
        'heading': heading,
        'ts': timestamp.toUtc().toIso8601String(),
      },
      decoder: (_) {},
    );
  }

  @override
  Future<Result<void>> stopSession(String sessionId) {
    return _apiClient.delete<void>(
      '/api/v1/telemetry/session/$sessionId',
      decoder: (_) {},
    );
  }
}
