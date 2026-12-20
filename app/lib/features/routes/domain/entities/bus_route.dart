import 'package:equatable/equatable.dart';

import 'route_variant.dart';

/// Summary of a public bus route returned by `GET /api/v1/routes`.
class BusRoute extends Equatable {
  const BusRoute({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.colorHex,
    required this.isActive,
    required this.variants,
  });

  final int id;
  final String code;
  final String name;
  final String description;
  final String colorHex;
  final bool isActive;
  final List<RouteVariant> variants;

  @override
  List<Object?> get props => [
        id,
        code,
        name,
        description,
        colorHex,
        isActive,
        variants,
      ];
}
