import 'package:flutter/widgets.dart';

import 'map_models.dart';

/// Builder for an isolated live bus overlay rendered inside the map stack so
/// frequent telemetry updates do not rebuild the tile or polyline layers.
typedef LiveBusLayerBuilder = Widget Function(BuildContext context);

/// Imperative camera controls exposed by a [MapAdapter] implementation.
abstract interface class MapAdapterController {
  void moveTo(
    GeoPoint center, {
    double? zoom,
    bool animate = true,
  });

  void fitBounds(
    List<GeoPoint> points, {
    EdgeInsets padding = const EdgeInsets.all(48),
    bool animate = true,
  });
}

/// Decoupled widget contract for map rendering so screens never depend directly
/// on `flutter_map` or another mapping SDK.
abstract class MapAdapter extends StatefulWidget {
  const MapAdapter({
    super.key,
    required this.initialCenter,
    this.initialZoom = 13.5,
    this.polylines = const [],
    this.stops = const [],
    this.userLocation,
    this.pins = const [],
    this.liveBusLayerBuilder,
    this.onTap,
    this.onStopTap,
    this.onMapReady,
    this.controller,
    this.tileUrl,
    this.userAgentPackageName,
  });

  final GeoPoint initialCenter;
  final double initialZoom;
  final List<MapPolyline> polylines;
  final List<MapStopMarker> stops;
  final GeoPoint? userLocation;
  final List<MapPin> pins;
  final LiveBusLayerBuilder? liveBusLayerBuilder;
  final ValueChanged<GeoPoint>? onTap;
  final ValueChanged<MapStopMarker>? onStopTap;
  final VoidCallback? onMapReady;
  final MapAdapterController? controller;
  final String? tileUrl;
  final String? userAgentPackageName;
}
