import 'package:equatable/equatable.dart';

/// Ordered stop along a route variant.
class BusStop extends Equatable {
  const BusStop({
    required this.id,
    required this.sequenceOrder,
    required this.name,
    required this.referenceNote,
    required this.lat,
    required this.lng,
  });

  final int id;
  final int sequenceOrder;
  final String name;
  final String referenceNote;
  final double lat;
  final double lng;

  @override
  List<Object?> get props => [id, sequenceOrder, name, referenceNote, lat, lng];
}
