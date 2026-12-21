import 'package:equatable/equatable.dart';

import '../../../../core/map/map_models.dart';
import 'route_suggestion.dart';

/// A 1-transfer route option combining two directional legs.
class RouteTransferSuggestion extends Equatable {
  const RouteTransferSuggestion({
    required this.firstLeg,
    required this.secondLeg,
    required this.transferPointName,
    required this.transferPoint,
    required this.originWalkMeters,
    required this.transferWalkMeters,
    required this.destinationWalkMeters,
    required this.totalWalkMeters,
  });

  final RouteSuggestion firstLeg;
  final RouteSuggestion secondLeg;
  final String transferPointName;
  final GeoPoint transferPoint;
  final double originWalkMeters;
  final double transferWalkMeters;
  final double destinationWalkMeters;
  final double totalWalkMeters;

  @override
  List<Object?> get props => [
        firstLeg,
        secondLeg,
        transferPointName,
        transferPoint,
        originWalkMeters,
        transferWalkMeters,
        destinationWalkMeters,
        totalWalkMeters,
      ];
}
