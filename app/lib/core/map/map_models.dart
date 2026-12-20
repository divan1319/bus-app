import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:material_ui/material_ui.dart';

/// Immutable geographic coordinate decoupled from any mapping SDK.
class GeoPoint extends Equatable {
  const GeoPoint({
    required this.lat,
    required this.lng,
  });

  final double lat;
  final double lng;

  @override
  List<Object?> get props => [lat, lng];
}

/// Geographic bounding box computed from a list of [GeoPoint]s.
class GeoBounds extends Equatable {
  const GeoBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  factory GeoBounds.fromPoints(List<GeoPoint> points) {
    assert(points.isNotEmpty, 'points must not be empty');
    var south = points.first.lat;
    var north = points.first.lat;
    var west = points.first.lng;
    var east = points.first.lng;

    for (final point in points.skip(1)) {
      south = math.min(south, point.lat);
      north = math.max(north, point.lat);
      west = math.min(west, point.lng);
      east = math.max(east, point.lng);
    }

    return GeoBounds(south: south, west: west, north: north, east: east);
  }

  final double south;
  final double west;
  final double north;
  final double east;

  @override
  List<Object?> get props => [south, west, north, east];
}

/// Route polyline drawn on the map.
class MapPolyline extends Equatable {
  const MapPolyline({
    required this.id,
    required this.points,
    required this.color,
    this.strokeWidth = 5.0,
    this.isDashed = false,
    this.label,
  });

  final String id;
  final List<GeoPoint> points;
  final Color color;
  final double strokeWidth;
  final bool isDashed;
  final String? label;

  @override
  List<Object?> get props => [id, points, color, strokeWidth, isDashed, label];
}

/// Stop marker drawn along a route variant.
class MapStopMarker extends Equatable {
  const MapStopMarker({
    required this.id,
    required this.position,
    required this.name,
    required this.sequenceOrder,
    required this.color,
    this.referenceNote,
    this.isSelected = false,
  });

  final int id;
  final GeoPoint position;
  final String name;
  final int sequenceOrder;
  final Color color;
  final String? referenceNote;
  final bool isSelected;

  @override
  List<Object?> get props => [
        id,
        position,
        name,
        sequenceOrder,
        color,
        referenceNote,
        isSelected,
      ];
}

/// Real-time bus marker rendered inside the isolated live overlay layer.
class LiveBusMarker extends Equatable {
  const LiveBusMarker({
    required this.id,
    required this.position,
    required this.color,
    required this.label,
    this.headingDegrees,
    this.freshnessSeconds,
    this.reportCount = 1,
    this.confidence,
  });

  final String id;
  final GeoPoint position;
  final Color color;
  final String label;
  final double? headingDegrees;
  final int? freshnessSeconds;
  final int reportCount;
  final double? confidence;

  @override
  List<Object?> get props => [
        id,
        position,
        color,
        label,
        headingDegrees,
        freshnessSeconds,
        reportCount,
        confidence,
      ];
}

enum MapPinKind { origin, destination, custom }

/// Search origin/destination or custom pin drawn on the map.
class MapPin extends Equatable {
  const MapPin({
    required this.id,
    required this.position,
    required this.kind,
    this.label,
  });

  final String id;
  final GeoPoint position;
  final MapPinKind kind;
  final String? label;

  @override
  List<Object?> get props => [id, position, kind, label];
}
