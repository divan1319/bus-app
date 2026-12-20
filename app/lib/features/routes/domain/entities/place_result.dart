import 'package:equatable/equatable.dart';

/// Searchable stop or point of interest returned by `GET /api/v1/search/places`.
class PlaceResult extends Equatable {
  const PlaceResult({
    required this.id,
    required this.source,
    required this.name,
    required this.category,
    required this.lat,
    required this.lng,
  });

  final int id;
  final String source;
  final String name;
  final String category;
  final double lat;
  final double lng;

  @override
  List<Object?> get props => [id, source, name, category, lat, lng];
}
