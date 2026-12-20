import 'package:equatable/equatable.dart';

/// Real-time anonymous bus report received from `/api/v1/routes/{id}/stream`.
class LiveBus extends Equatable {
  const LiveBus({
    required this.sessionId,
    required this.lat,
    required this.lng,
    required this.speed,
    required this.heading,
    required this.updatedAt,
  });

  final String sessionId;
  final double lat;
  final double lng;
  final double speed;
  final double heading;
  final DateTime updatedAt;

  @override
  List<Object?> get props => [sessionId, lat, lng, speed, heading, updatedAt];
}
