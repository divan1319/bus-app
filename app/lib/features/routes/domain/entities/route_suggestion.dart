import 'package:equatable/equatable.dart';

import 'route_variant.dart';

/// Directional route suggestion connecting an origin and destination.
class RouteSuggestion extends Equatable {
  const RouteSuggestion({
    required this.variantId,
    required this.routeId,
    required this.routeCode,
    required this.routeName,
    required this.colorHex,
    required this.direction,
    required this.label,
    required this.originWalkMeters,
    required this.destinationWalkMeters,
    required this.totalWalkMeters,
    required this.originFraction,
    required this.destinationFraction,
  });

  final int variantId;
  final int routeId;
  final String routeCode;
  final String routeName;
  final String colorHex;
  final RouteDirection direction;
  final String label;
  final double originWalkMeters;
  final double destinationWalkMeters;
  final double totalWalkMeters;
  final double originFraction;
  final double destinationFraction;

  @override
  List<Object?> get props => [
        variantId,
        routeId,
        routeCode,
        routeName,
        colorHex,
        direction,
        label,
        originWalkMeters,
        destinationWalkMeters,
        totalWalkMeters,
        originFraction,
        destinationFraction,
      ];
}
