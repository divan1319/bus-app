import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config/app_config.dart';
import 'map_adapter.dart';
import 'map_models.dart';

/// [MapAdapterController] implementation backed by [MapController].
class FlutterMapAdapterController implements MapAdapterController {
  FlutterMapAdapterController({MapController? mapController})
      : _mapController = mapController ?? MapController();

  final MapController _mapController;

  MapController get mapController => _mapController;

  @override
  void moveTo(GeoPoint center, {double? zoom}) {
    final targetZoom = zoom ?? _mapController.camera.zoom;
    _mapController.move(LatLng(center.lat, center.lng), targetZoom);
  }

  @override
  void fitBounds(
    List<GeoPoint> points, {
    EdgeInsets padding = const EdgeInsets.all(48),
  }) {
    if (points.isEmpty) {
      return;
    }
    if (points.length == 1) {
      moveTo(points.first, zoom: 15.5);
      return;
    }
    final bounds = GeoBounds.fromPoints(points);
    final latLngBounds = LatLngBounds(
      LatLng(bounds.south, bounds.west),
      LatLng(bounds.north, bounds.east),
    );
    _mapController.fitCamera(
      CameraFit.bounds(bounds: latLngBounds, padding: padding),
    );
  }

  void dispose() {
    _mapController.dispose();
  }
}

/// Default [MapAdapter] implementation backed by OpenStreetMap via `flutter_map`.
///
/// Renders:
/// 1. Base OSM [TileLayer] configured with [AppConfig.defaultTileUrl] and
///    `userAgentPackageName: AppConfig.defaultUserAgentPackageName`.
/// 2. Route [PolylineLayer].
/// 3. Stop [MarkerLayer].
/// 4. Optional user location dot.
/// 5. Search origin/destination/custom pins.
/// 6. Isolated [liveBusLayerBuilder] slot wrapped in a [RepaintBoundary] so live
///    bus telemetry rebuilds never trigger rebuilds of [TileLayer] or
///    [PolylineLayer].
/// 7. Mandatory visible OpenStreetMap attribution pill.
class FlutterMapAdapter extends MapAdapter {
  const FlutterMapAdapter({
    super.key,
    required super.initialCenter,
    super.initialZoom = AppConfig.sanSalvadorZoom,
    super.polylines = const [],
    super.stops = const [],
    super.userLocation,
    super.pins = const [],
    super.liveBusLayerBuilder,
    super.onTap,
    super.onStopTap,
    super.onMapReady,
    super.controller,
    super.tileUrl,
    super.userAgentPackageName,
    this.tileProvider,
  });

  /// Optional custom [TileProvider] (useful for offline tests or caching).
  final TileProvider? tileProvider;

  @override
  State<FlutterMapAdapter> createState() => _FlutterMapAdapterState();
}

class _FlutterMapAdapterState extends State<FlutterMapAdapter> {
  late final FlutterMapAdapterController _adapterController;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    final provided = widget.controller;
    if (provided is FlutterMapAdapterController) {
      _adapterController = provided;
      _ownsController = false;
    } else {
      _adapterController = FlutterMapAdapterController();
      _ownsController = true;
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _adapterController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final resolvedTileUrl = widget.tileUrl ?? AppConfig.defaultTileUrl;
    final resolvedUserAgent =
        widget.userAgentPackageName ?? AppConfig.defaultUserAgentPackageName;

    return FlutterMap(
      mapController: _adapterController.mapController,
      options: MapOptions(
        initialCenter: LatLng(
          widget.initialCenter.lat,
          widget.initialCenter.lng,
        ),
        initialZoom: widget.initialZoom,
        onMapReady: widget.onMapReady,
        onTap: widget.onTap == null
            ? null
            : (_, LatLng point) {
                widget.onTap!(
                  GeoPoint(lat: point.latitude, lng: point.longitude),
                );
              },
      ),
      children: [
        _BaseTileLayer(
          urlTemplate: resolvedTileUrl,
          userAgentPackageName: resolvedUserAgent,
          tileProvider: widget.tileProvider,
        ),
        if (widget.polylines.isNotEmpty)
          PolylineLayer(
            polylines: widget.polylines
                .where((line) => line.points.length >= 2)
                .map(
                  (line) => Polyline(
                    points: line.points
                        .map((p) => LatLng(p.lat, p.lng))
                        .toList(growable: false),
                    color: line.color,
                    strokeWidth: line.strokeWidth,
                    pattern: line.isDashed
                        ? StrokePattern.dashed(segments: const [8, 6])
                        : const StrokePattern.solid(),
                  ),
                )
                .toList(growable: false),
          ),
        if (widget.stops.isNotEmpty)
          MarkerLayer(
            markers: widget.stops
                .map(
                  (stop) => Marker(
                    point: LatLng(stop.position.lat, stop.position.lng),
                    width: stop.isSelected ? 24 : 18,
                    height: stop.isSelected ? 24 : 18,
                    child: GestureDetector(
                      onTap: widget.onStopTap == null
                          ? null
                          : () => widget.onStopTap!(stop),
                      child: Tooltip(
                        message: stop.name,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: stop.color,
                              width: stop.isSelected ? 4 : 3,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(growable: false),
          ),
        if (widget.userLocation != null)
          MarkerLayer(
            markers: [
              Marker(
                point: LatLng(
                  widget.userLocation!.lat,
                  widget.userLocation!.lng,
                ),
                width: 30,
                height: 30,
                child: const _UserLocationDot(),
              ),
            ],
          ),
        if (widget.pins.isNotEmpty)
          MarkerLayer(
            markers: widget.pins
                .map(
                  (pin) => Marker(
                    point: LatLng(pin.position.lat, pin.position.lng),
                    width: 40,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: _MapPinWidget(pin: pin),
                  ),
                )
                .toList(growable: false),
          ),
        if (widget.liveBusLayerBuilder != null)
          RepaintBoundary(
            child: Builder(builder: widget.liveBusLayerBuilder!),
          ),
        const _OsmAttributionOverlay(),
      ],
    );
  }
}

/// Isolated `MarkerLayer` widget meant to be returned from
/// [MapAdapter.liveBusLayerBuilder] inside a `BlocBuilder`.
class FlutterMapLiveBusLayer extends StatelessWidget {
  const FlutterMapLiveBusLayer({
    super.key,
    required this.markers,
    this.onBusTap,
  });

  final List<LiveBusMarker> markers;
  final ValueChanged<LiveBusMarker>? onBusTap;

  @override
  Widget build(BuildContext context) {
    if (markers.isEmpty) {
      return const SizedBox.shrink();
    }

    return MarkerLayer(
      markers: markers
          .map(
            (bus) => Marker(
              point: LatLng(bus.position.lat, bus.position.lng),
              width: 96,
              height: 68,
              child: GestureDetector(
                onTap: onBusTap == null ? null : () => onBusTap!(bus),
                child: _LiveBusBadge(marker: bus),
              ),
            ),
          )
          .toList(growable: false),
    );
  }
}

class _BaseTileLayer extends StatelessWidget {
  const _BaseTileLayer({
    required this.urlTemplate,
    required this.userAgentPackageName,
    this.tileProvider,
  });

  final String urlTemplate;
  final String userAgentPackageName;
  final TileProvider? tileProvider;

  @override
  Widget build(BuildContext context) {
    return TileLayer(
      urlTemplate: urlTemplate,
      userAgentPackageName: userAgentPackageName,
      tileProvider: tileProvider,
      maxZoom: 19,
    );
  }
}

class _UserLocationDot extends StatelessWidget {
  const _UserLocationDot();

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: const BoxDecoration(
            color: Color(0x332563EB),
            shape: BoxShape.circle,
          ),
        ),
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: const Color(0xFF2563EB),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 4,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MapPinWidget extends StatelessWidget {
  const _MapPinWidget({required this.pin});

  final MapPin pin;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon) = switch (pin.kind) {
      MapPinKind.origin => (const Color(0xFF0F766E), Icons.trip_origin),
      MapPinKind.destination => (const Color(0xFFDC2626), Icons.location_on),
      MapPinKind.custom => (const Color(0xFF1D4ED8), Icons.place),
    };

    return Tooltip(
      message: pin.label ?? pin.kind.name,
      child: Icon(
        icon,
        color: color,
        size: 36,
        shadows: const [
          Shadow(
            color: Color(0x55000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
    );
  }
}

class _LiveBusBadge extends StatelessWidget {
  const _LiveBusBadge({required this.marker});

  final LiveBusMarker marker;

  @override
  Widget build(BuildContext context) {
    final score = marker.confidence;
    final (String confidenceLabel, Color dotColor, double opacity) =
        (score != null && score >= 0.8) ||
                (score == null && marker.reportCount >= 3)
            ? ('Alta · ${marker.reportCount}', const Color(0xFF16A34A), 1.0)
            : (score != null && score >= 0.5) ||
                    (score == null && marker.reportCount == 2)
                ? (
                    'Media · ${marker.reportCount}',
                    const Color(0xFFF59E0B),
                    0.95,
                  )
                : (
                    'Baja · ${marker.reportCount}',
                    const Color(0xFF94A3B8),
                    0.78,
                  );

    return Opacity(
      opacity: opacity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: marker.color,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x44000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.directions_bus, color: Colors.white, size: 12),
                const SizedBox(width: 2),
                Flexible(
                  child: Text(
                    marker.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 1),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xEEFFFFFF),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 3),
                Text(
                  confidenceLabel,
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (marker.freshnessSeconds != null)
            Container(
              margin: const EdgeInsets.only(top: 1),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xDDFFFFFF),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'hace ${marker.freshnessSeconds} s',
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 8,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OsmAttributionOverlay extends StatelessWidget {
  const _OsmAttributionOverlay();

  @override
  Widget build(BuildContext context) {
    return const Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: EdgeInsets.all(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xD9FFFFFF),
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              '© OpenStreetMap contributors',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Color(0xFF1E293B),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
