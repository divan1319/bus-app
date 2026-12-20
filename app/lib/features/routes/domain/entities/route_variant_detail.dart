import 'package:equatable/equatable.dart';

import '../../../../core/map/map_models.dart';
import 'bus_stop.dart';
import 'route_variant.dart';

/// Full geometry and ordered stops for a specific route variant.
class RouteVariantDetail extends Equatable {
  const RouteVariantDetail({
    required this.id,
    required this.routeId,
    required this.routeCode,
    required this.routeName,
    required this.colorHex,
    required this.direction,
    required this.label,
    required this.isActive,
    required this.points,
    required this.stops,
  });

  final int id;
  final int routeId;
  final String routeCode;
  final String routeName;
  final String colorHex;
  final RouteDirection direction;
  final String label;
  final bool isActive;
  final List<GeoPoint> points;
  final List<BusStop> stops;

  @override
  List<Object?> get props => [
        id,
        routeId,
        routeCode,
        routeName,
        colorHex,
        direction,
        label,
        isActive,
        points,
        stops,
      ];
}
