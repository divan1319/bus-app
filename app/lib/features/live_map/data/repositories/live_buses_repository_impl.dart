import 'dart:convert';

import '../../../../core/network/sse_client.dart';
import '../../domain/entities/live_bus.dart';
import '../../domain/repositories/live_buses_repository.dart';

/// [LiveBusesRepository] backed by [SseClient] streaming `snapshot` and
/// `positions` events from `/api/v1/routes/{variantId}/stream`.
class LiveBusesRepositoryImpl implements LiveBusesRepository {
  const LiveBusesRepositoryImpl(this._sseClient);

  final SseClient _sseClient;

  @override
  Stream<List<LiveBus>> watchVariant(int variantId) async* {
    await for (final event
        in _sseClient.connect('/api/v1/routes/$variantId/stream')) {
      if (event.event != 'snapshot' && event.event != 'positions') {
        continue;
      }

      final parsed = parseEventData(event.data);
      if (parsed != null) {
        yield parsed;
      }
    }
  }

  /// Parses an SSE JSON payload into an immutable list of [LiveBus].
  /// Returns `null` if the payload is malformed so the stream stays alive.
  static List<LiveBus>? parseEventData(String rawData) {
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is! Map<dynamic, dynamic>) {
        return null;
      }
      final rawBuses = decoded['buses'];
      if (rawBuses is! List<dynamic>) {
        return null;
      }

      final buses = <LiveBus>[];
      for (final item in rawBuses) {
        if (item is! Map<dynamic, dynamic>) {
          continue;
        }
        final sessionId = item['session_id'];
        final lat = _toFiniteDouble(item['lat']);
        final lng = _toFiniteDouble(item['lng']);
        if (sessionId is! String ||
            sessionId.isEmpty ||
            lat == null ||
            lng == null) {
          continue;
        }
        final speed = _toFiniteDouble(item['speed']) ?? 0;
        final heading = _toFiniteDouble(item['heading']) ?? 0;
        final updatedAtRaw = item['updated_at'];
        final updatedAt = updatedAtRaw is String
            ? (DateTime.tryParse(updatedAtRaw) ?? DateTime.now().toUtc())
            : DateTime.now().toUtc();
        final rawReportCount = _toInt(item['report_count']) ?? 1;
        final reportCount = rawReportCount < 1 ? 1 : rawReportCount;
        final confidence = BusConfidence.fromWire(
          item['confidence'] as String?,
          reportCount: reportCount,
        );

        buses.add(
          LiveBus(
            sessionId: sessionId,
            lat: lat,
            lng: lng,
            speed: speed,
            heading: heading,
            updatedAt: updatedAt,
            reportCount: reportCount,
            confidence: confidence,
          ),
        );
      }
      return List<LiveBus>.unmodifiable(buses);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  static double? _toFiniteDouble(dynamic value) {
    if (value is num) {
      final d = value.toDouble();
      return d.isFinite ? d : null;
    }
    if (value is String) {
      final d = double.tryParse(value);
      return (d != null && d.isFinite) ? d : null;
    }
    return null;
  }

  static int? _toInt(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.round();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }
}
