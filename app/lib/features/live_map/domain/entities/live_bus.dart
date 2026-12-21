import 'package:equatable/equatable.dart';

/// Consensus confidence bucket for a clustered virtual bus position.
enum BusConfidence {
  low,
  medium,
  high;

  /// Parses wire confidence (`"low"|"medium"|"high"`), falling back to a value
  /// derived from [reportCount].
  static BusConfidence fromWire(String? raw, {required int reportCount}) {
    return switch (raw?.toLowerCase().trim()) {
      'high' => BusConfidence.high,
      'medium' => BusConfidence.medium,
      'low' => BusConfidence.low,
      _ => reportCount >= 3
          ? BusConfidence.high
          : (reportCount == 2 ? BusConfidence.medium : BusConfidence.low),
    };
  }

  /// Numeric confidence score used by [LiveBusMarker] in the map adapter.
  double get score => switch (this) {
        BusConfidence.high => 1.0,
        BusConfidence.medium => 0.66,
        BusConfidence.low => 0.33,
      };
}

/// Real-time anonymous bus report received from `/api/v1/routes/{id}/stream`.
class LiveBus extends Equatable {
  const LiveBus({
    required this.sessionId,
    required this.lat,
    required this.lng,
    required this.speed,
    required this.heading,
    required this.updatedAt,
    this.reportCount = 1,
    this.confidence = BusConfidence.low,
  });

  final String sessionId;
  final double lat;
  final double lng;
  final double speed;
  final double heading;
  final DateTime updatedAt;
  final int reportCount;
  final BusConfidence confidence;

  @override
  List<Object?> get props => [
        sessionId,
        lat,
        lng,
        speed,
        heading,
        updatedAt,
        reportCount,
        confidence,
      ];
}
