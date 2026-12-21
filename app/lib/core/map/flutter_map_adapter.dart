import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/app_design_tokens.dart';
import '../theme/app_theme.dart';
import 'map_adapter.dart';
import 'map_models.dart';

typedef _CameraAnimateCallback = void Function(LatLng target, double zoom);

/// [MapAdapterController] implementation backed by [MapController] with smooth
/// eased camera transitions when attached to a live [FlutterMapAdapter].
class FlutterMapAdapterController implements MapAdapterController {
  FlutterMapAdapterController({MapController? mapController})
      : _mapController = mapController ?? MapController();

  final MapController _mapController;
  _CameraAnimateCallback? _animateCallback;
  VoidCallback? _cancelAnimationCallback;

  MapController get mapController => _mapController;

  void _attachAnimator({
    required _CameraAnimateCallback onAnimate,
    required VoidCallback onCancel,
  }) {
    _animateCallback = onAnimate;
    _cancelAnimationCallback = onCancel;
  }

  void _detachAnimator(_CameraAnimateCallback onAnimate) {
    if (_animateCallback == onAnimate) {
      _animateCallback = null;
      _cancelAnimationCallback = null;
    }
  }

  @override
  void moveTo(
    GeoPoint center, {
    double? zoom,
    bool animate = true,
  }) {
    final target = LatLng(center.lat, center.lng);
    final double targetZoom;
    try {
      targetZoom = zoom ?? _mapController.camera.zoom;
    } catch (_) {
      return;
    }

    final animator = _animateCallback;
    if (animate && animator != null) {
      animator(target, targetZoom);
    } else {
      _cancelAnimationCallback?.call();
      _mapController.move(target, targetZoom);
    }
  }

  @override
  void fitBounds(
    List<GeoPoint> points, {
    EdgeInsets padding = const EdgeInsets.all(48),
    bool animate = true,
  }) {
    if (points.isEmpty) {
      return;
    }
    if (points.length == 1) {
      moveTo(points.first, zoom: 15.5, animate: animate);
      return;
    }

    final bounds = GeoBounds.fromPoints(points);
    final latLngBounds = LatLngBounds(
      LatLng(bounds.south, bounds.west),
      LatLng(bounds.north, bounds.east),
    );
    final cameraFit = CameraFit.bounds(
      bounds: latLngBounds,
      padding: padding,
    );

    final animator = _animateCallback;
    if (animate && animator != null) {
      try {
        final fitted = cameraFit.fit(_mapController.camera);
        animator(fitted.center, fitted.zoom);
        return;
      } catch (_) {
        // Fall back to direct fitCamera if camera metrics are not ready yet.
      }
    }

    _cancelAnimationCallback?.call();
    try {
      _mapController.fitCamera(cameraFit);
    } catch (_) {
      // Ignore imperative calls before the map finishes mounting.
    }
  }

  void dispose() {
    _cancelAnimationCallback?.call();
    _animateCallback = null;
    _cancelAnimationCallback = null;
    _mapController.dispose();
  }
}

/// Default [MapAdapter] implementation backed by OpenStreetMap via `flutter_map`.
///
/// Renders:
/// 1. Brightness-adaptive base OSM [TileLayer] (calm desaturated light canvas
///    in Light Mode; deep obsidian-slate palette in Dark Mode).
/// 2. Dual-stroke route [PolylineLayer] with casing for sharp map contrast.
/// 3. Minimalist stop [MarkerLayer] with animated selection emphasis.
/// 4. Subtle pulsing user location dot.
/// 5. Clean geometric origin/destination/custom pins.
/// 6. Isolated [liveBusLayerBuilder] wrapped in a [RepaintBoundary].
/// 7. Mandatory visible OpenStreetMap attribution pill adapted to theme.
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
    this.attributionPadding = const EdgeInsets.all(8),
  });

  /// Optional custom [TileProvider] (useful for offline tests or caching).
  final TileProvider? tileProvider;

  /// Optional padding around the OSM attribution pill.
  final EdgeInsets attributionPadding;

  @override
  State<FlutterMapAdapter> createState() => _FlutterMapAdapterState();
}

class _FlutterMapAdapterState extends State<FlutterMapAdapter>
    with TickerProviderStateMixin {
  late final FlutterMapAdapterController _adapterController;
  late final bool _ownsController;
  AnimationController? _cameraAnimController;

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
    _adapterController._attachAnimator(
      onAnimate: _animateCameraTo,
      onCancel: _cancelCameraAnimation,
    );
  }

  @override
  void dispose() {
    _cancelCameraAnimation();
    _adapterController._detachAnimator(_animateCameraTo);
    if (_ownsController) {
      _adapterController.dispose();
    }
    super.dispose();
  }

  void _cancelCameraAnimation() {
    final existing = _cameraAnimController;
    _cameraAnimController = null;
    if (existing != null) {
      existing.stop();
      existing.dispose();
    }
  }

  void _animateCameraTo(LatLng target, double targetZoom) {
    _cancelCameraAnimation();

    final MapCamera current;
    try {
      current = _adapterController.mapController.camera;
    } catch (_) {
      return;
    }

    final latDiff = (current.center.latitude - target.latitude).abs();
    final lngDiff = (current.center.longitude - target.longitude).abs();
    final zoomDiff = (current.zoom - targetZoom).abs();
    if (latDiff < 1e-6 && lngDiff < 1e-6 && zoomDiff < 1e-3) {
      _adapterController.mapController.move(target, targetZoom);
      return;
    }

    final controller = AnimationController(
      vsync: this,
      duration: AppMotion.camera,
    );
    _cameraAnimController = controller;

    final curved = CurvedAnimation(
      parent: controller,
      curve: AppMotion.curve,
    );
    final latTween = Tween<double>(
      begin: current.center.latitude,
      end: target.latitude,
    );
    final lngTween = Tween<double>(
      begin: current.center.longitude,
      end: target.longitude,
    );
    final zoomTween = Tween<double>(
      begin: current.zoom,
      end: targetZoom,
    );

    controller.addListener(() {
      if (!mounted) return;
      _adapterController.mapController.move(
        LatLng(latTween.evaluate(curved), lngTween.evaluate(curved)),
        zoomTween.evaluate(curved),
      );
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (_cameraAnimController == controller) {
          _cameraAnimController = null;
          controller.dispose();
        }
      }
    });

    controller.forward();
  }

  @override
  Widget build(BuildContext context) {
    final resolvedTileUrl = widget.tileUrl ?? AppConfig.defaultTileUrl;
    final resolvedUserAgent =
        widget.userAgentPackageName ?? AppConfig.defaultUserAgentPackageName;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final semantics = AppTheme.semanticsOf(context);
    final validPolylines = widget.polylines
        .where((line) => line.points.length >= 2)
        .toList(growable: false);

    return FlutterMap(
      mapController: _adapterController.mapController,
      options: MapOptions(
        backgroundColor: isDark
            ? const Color(0xFF141820)
            : const Color(0xFFF2F2F4),
        initialCenter: LatLng(
          widget.initialCenter.lat,
          widget.initialCenter.lng,
        ),
        initialZoom: widget.initialZoom,
        onMapReady: widget.onMapReady,
        onMapEvent: (event) {
          if (event.source != MapEventSource.mapController &&
              (event is MapEventMoveStart ||
                  event is MapEventFlingAnimationStart ||
                  event is MapEventDoubleTapZoomStart)) {
            _cancelCameraAnimation();
          }
        },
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
          isDark: isDark,
        ),
        if (validPolylines.isNotEmpty)
          PolylineLayer(
            polylines: [
              // Crisp outer casing underneath for high contrast over streets.
              for (final line in validPolylines)
                Polyline(
                  points: line.points
                      .map((p) => LatLng(p.lat, p.lng))
                      .toList(growable: false),
                  color: semantics.routeCasing.withValues(alpha: 0.92),
                  strokeWidth: line.strokeWidth + 3.4,
                  pattern: line.isDashed
                      ? StrokePattern.dashed(segments: const [9, 6])
                      : const StrokePattern.solid(),
                ),
              // Main route polyline.
              for (final line in validPolylines)
                Polyline(
                  points: line.points
                      .map((p) => LatLng(p.lat, p.lng))
                      .toList(growable: false),
                  color: line.color,
                  strokeWidth: line.strokeWidth,
                  pattern: line.isDashed
                      ? StrokePattern.dashed(segments: const [9, 6])
                      : const StrokePattern.solid(),
                ),
            ],
          ),
        if (widget.stops.isNotEmpty)
          MarkerLayer(
            markers: widget.stops
                .map(
                  (stop) => Marker(
                    point: LatLng(stop.position.lat, stop.position.lng),
                    width: stop.isSelected ? 32 : 20,
                    height: stop.isSelected ? 32 : 20,
                    child: GestureDetector(
                      onTap: widget.onStopTap == null
                          ? null
                          : () => widget.onStopTap!(stop),
                      child: Tooltip(
                        message: stop.name,
                        child: _StopMarkerDot(stop: stop),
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
                width: 40,
                height: 40,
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
                    width: 36,
                    height: 42,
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
        _OsmAttributionOverlay(padding: widget.attributionPadding),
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
              width: 104,
              height: 74,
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
    required this.isDark,
    this.tileProvider,
  });

  final String urlTemplate;
  final String userAgentPackageName;
  final bool isDark;
  final TileProvider? tileProvider;

  /// Calm 55% desaturation with subtle brightness lift for Light Mode so
  /// colored transit lines stand out cleanly on an editorial neutral canvas.
  static const List<double> _lightMapMatrix = <double>[
    0.5669, 0.3934, 0.0397, 0, 4,
    0.1169, 0.8434, 0.0397, 0, 4,
    0.1169, 0.3934, 0.4897, 0, 5,
    0, 0, 0, 1, 0,
  ];

  /// Luminance-inverted obsidian-slate filter for Dark Mode: transforms bright
  /// OSM tiles into a cohesive dark monochrome basemap without neon artifacts.
  static const List<double> _darkMapMatrix = <double>[
    -0.1573, -0.5292, -0.0534, 0, 200,
    -0.1573, -0.5292, -0.0534, 0, 204,
    -0.1573, -0.5292, -0.0534, 0, 212,
    0, 0, 0, 1, 0,
  ];

  @override
  Widget build(BuildContext context) {
    final filter = ColorFilter.matrix(
      isDark ? _darkMapMatrix : _lightMapMatrix,
    );
    return TileLayer(
      urlTemplate: urlTemplate,
      userAgentPackageName: userAgentPackageName,
      tileProvider: tileProvider,
      maxZoom: 19,
      tileBuilder: (context, tileWidget, tile) {
        return ColorFiltered(
          colorFilter: filter,
          child: tileWidget,
        );
      },
    );
  }
}

class _StopMarkerDot extends StatelessWidget {
  const _StopMarkerDot({required this.stop});

  final MapStopMarker stop;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);
    return Center(
      child: AnimatedScale(
        scale: stop.isSelected ? 1.15 : 1.0,
        duration: AppMotion.fast,
        curve: AppMotion.curve,
        child: Container(
          width: stop.isSelected ? 24 : 15,
          height: stop.isSelected ? 24 : 15,
          decoration: BoxDecoration(
            color: stop.isSelected ? stop.color : colorScheme.surface,
            shape: BoxShape.circle,
            border: Border.all(
              color: stop.isSelected ? colorScheme.surface : stop.color,
              width: stop.isSelected ? 3 : 2.8,
            ),
            boxShadow: [
              if (stop.isSelected)
                BoxShadow(
                  color: stop.color.withValues(alpha: 0.4),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              BoxShadow(
                color: semantics.floatingShadow,
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: stop.isSelected
              ? Center(
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      shape: BoxShape.circle,
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _UserLocationDot extends StatefulWidget {
  const _UserLocationDot();

  @override
  State<_UserLocationDot> createState() => _UserLocationDotState();
}

class _UserLocationDotState extends State<_UserLocationDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);
    final gpsColor = semantics.userLocation;

    return Stack(
      alignment: Alignment.center,
      children: [
        AnimatedBuilder(
          animation: _pulseController,
          builder: (context, _) {
            final t = Curves.easeOut.transform(_pulseController.value);
            return Transform.scale(
              scale: 0.55 + (0.65 * t),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: gpsColor.withValues(alpha: (1 - t) * 0.35),
                  shape: BoxShape.circle,
                ),
              ),
            );
          },
        ),
        Container(
          width: 15,
          height: 15,
          decoration: BoxDecoration(
            color: gpsColor,
            shape: BoxShape.circle,
            border: Border.all(color: colorScheme.surface, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: semantics.floatingShadow,
                blurRadius: 6,
                offset: const Offset(0, 2),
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
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);
    final (Color color, IconData icon) = switch (pin.kind) {
      MapPinKind.origin => (semantics.originPin, Icons.circle),
      MapPinKind.destination => (semantics.destinationPin, Icons.flag_rounded),
      MapPinKind.custom => (colorScheme.primary, Icons.place_rounded),
    };
    final fgColor = ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : AppTheme.inkPrimaryLight;

    return Tooltip(
      message: pin.label ?? pin.kind.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: colorScheme.surface, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: semantics.floatingShadow,
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(
              icon,
              color: fgColor,
              size: pin.kind == MapPinKind.origin ? 8 : 14,
            ),
          ),
          Container(
            width: 2.5,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(2),
              ),
            ),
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
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);
    final score = marker.confidence;
    final (String confidenceLabel, Color dotColor, double opacity) =
        (score != null && score >= 0.8) ||
                (score == null && marker.reportCount >= 3)
            ? ('Alta · ${marker.reportCount}', semantics.live, 1.0)
            : (score != null && score >= 0.5) ||
                    (score == null && marker.reportCount == 2)
                ? ('Media · ${marker.reportCount}', semantics.warning, 0.96)
                : (
                    'Baja · ${marker.reportCount}',
                    colorScheme.onSurfaceVariant,
                    0.82,
                  );

    final badgeInk =
        ThemeData.estimateBrightnessForColor(marker.color) == Brightness.dark
            ? Colors.white
            : AppTheme.inkPrimaryLight;

    return Opacity(
      opacity: opacity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: marker.color,
              borderRadius: AppRadii.allPill,
              border: Border.all(color: colorScheme.surface, width: 1.8),
              boxShadow: [
                BoxShadow(
                  color: semantics.floatingShadow,
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.directions_bus_rounded, color: badgeInk, size: 12),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    marker.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: badgeInk,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            decoration: BoxDecoration(
              color: semantics.floatingSurface,
              borderRadius: AppRadii.allPill,
              border: Border.all(color: semantics.floatingBorder, width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 3),
                Text(
                  confidenceLabel,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (marker.freshnessSeconds != null)
            Container(
              margin: const EdgeInsets.only(top: 1.5),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: semantics.floatingSurface,
                borderRadius: AppRadii.allPill,
                border: Border.all(color: semantics.floatingBorder, width: 0.8),
              ),
              child: Text(
                'hace ${marker.freshnessSeconds} s',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 8,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OsmAttributionOverlay extends StatelessWidget {
  const _OsmAttributionOverlay({required this.padding});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);
    return Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: padding,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: semantics.floatingSurface,
            borderRadius: AppRadii.allXs,
            border: Border.all(color: semantics.floatingBorder, width: 0.8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: Text(
              '© OpenStreetMap contributors',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
