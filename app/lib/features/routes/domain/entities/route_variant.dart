import 'package:equatable/equatable.dart';

/// Travel direction of a route variant, matching backend values.
enum RouteDirection {
  outbound,
  inbound,
  loop;

  static RouteDirection fromWire(String? value) {
    return switch (value?.toLowerCase().trim()) {
      'inbound' => RouteDirection.inbound,
      'loop' => RouteDirection.loop,
      _ => RouteDirection.outbound,
    };
  }

  String get wireValue => name;

  /// Human-readable Spanish label for chips and badges.
  String get displayLabel => switch (this) {
        RouteDirection.outbound => 'Ida',
        RouteDirection.inbound => 'Vuelta',
        RouteDirection.loop => 'Circuito',
      };
}

/// A directional variant belonging to a bus route.
class RouteVariant extends Equatable {
  const RouteVariant({
    required this.id,
    required this.routeId,
    required this.direction,
    required this.label,
    required this.isActive,
  });

  final int id;
  final int routeId;
  final RouteDirection direction;
  final String label;
  final bool isActive;

  @override
  List<Object?> get props => [id, routeId, direction, label, isActive];
}
