import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/map/flutter_map_adapter.dart';
import '../../../../core/map/map_models.dart';
import '../../../routes/domain/entities/route_suggestion.dart';
import '../../../routes/domain/entities/route_variant_detail.dart';
import '../../../routes/presentation/bloc/route_search_bloc.dart';
import '../../../routes/presentation/bloc/routes_cubit.dart';
import '../../../routes/presentation/utils/route_color_utils.dart';
import '../../../routes/presentation/widgets/route_catalog_sheet.dart';
import '../../../routes/presentation/widgets/route_search_sheet.dart';
import '../../../trip_tracking/presentation/widgets/trip_tracking_bar.dart';
import '../bloc/live_buses_cubit.dart';
import '../widgets/live_buses_layer.dart';

/// Main commuter map screen composing the decoupled [FlutterMapAdapter],
/// isolated [LiveBusesLayer], dual-input [RouteSearchSheet],
/// [TripTrackingBar], and draggable [RouteCatalogSheet].
class HomeMapScreen extends StatefulWidget {
  const HomeMapScreen({
    super.key,
    required this.appConfig,
    required this.locationService,
    this.tileProvider,
    this.autoLoadRoutes = true,
  });

  final AppConfig appConfig;
  final LocationService locationService;
  final TileProvider? tileProvider;
  final bool autoLoadRoutes;

  @override
  State<HomeMapScreen> createState() => _HomeMapScreenState();
}

class _HomeMapScreenState extends State<HomeMapScreen> {
  final FlutterMapAdapterController _mapController =
      FlutterMapAdapterController();

  StreamSubscription<LocationPoint>? _userLocationSubscription;
  GeoPoint? _userLocation;
  bool _isSearchOpen = false;
  int? _lastFittedVariantId;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoadRoutes) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<RoutesCubit>().loadRoutes();
      });
    }
  }

  @override
  void dispose() {
    _userLocationSubscription?.cancel();
    _userLocationSubscription = null;
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _centerOnUserLocation() async {
    final permission = await widget.locationService.requestPermission();
    if (!mounted || permission != LocationPermissionStatus.granted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Activa el permiso de ubicación para centrar el mapa.'),
          ),
        );
      }
      return;
    }

    final result = await widget.locationService.getCurrentPosition();
    if (!mounted) return;

    result.fold(
      onFailure: (failure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
      },
      onSuccess: (point) {
        final geo = GeoPoint(lat: point.lat, lng: point.lng);
        setState(() {
          _userLocation = geo;
        });
        _mapController.moveTo(geo, zoom: 15.2);
        _ensureUserLocationSubscription();
      },
    );
  }

  void _ensureUserLocationSubscription() {
    if (_userLocationSubscription != null) return;
    _userLocationSubscription = widget.locationService
        .positionStream(distanceFilterMeters: 25)
        .listen(
      (point) {
        if (!mounted) return;
        setState(() {
          _userLocation = GeoPoint(lat: point.lat, lng: point.lng);
        });
      },
      onError: (_) {},
    );
  }

  void _handleSuggestionSelected(RouteSuggestion suggestion) {
    setState(() {
      _isSearchOpen = false;
    });
    context.read<RoutesCubit>().selectVariantById(
          suggestion.variantId,
          routeId: suggestion.routeId,
        );
  }

  void _handleStopTap(MapStopMarker stop) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        content: Text(
          stop.referenceNote != null && stop.referenceNote!.isNotEmpty
              ? 'Parada ${stop.sequenceOrder}: ${stop.name} · ${stop.referenceNote}'
              : 'Parada ${stop.sequenceOrder}: ${stop.name}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<RoutesCubit, RoutesState>(
          listenWhen: (prev, curr) =>
              prev.selectedVariant?.id != curr.selectedVariant?.id ||
              prev.variantDetail?.id != curr.variantDetail?.id,
          listener: (context, state) {
            final variantId = state.selectedVariant?.id ?? state.variantDetail?.id;
            final liveCubit = context.read<LiveBusesCubit>();
            if (variantId != null) {
              liveCubit.watchVariant(variantId);
            } else {
              _lastFittedVariantId = null;
              liveCubit.clear();
            }

            final detail = state.variantDetail;
            if (detail != null &&
                detail.points.isNotEmpty &&
                detail.id != _lastFittedVariantId) {
              _lastFittedVariantId = detail.id;
              _mapController.fitBounds(
                detail.points,
                padding: const EdgeInsets.fromLTRB(48, 120, 48, 260),
              );
            }
          },
        ),
        BlocListener<RouteSearchBloc, RouteSearchState>(
          listenWhen: (prev, curr) =>
              prev.mapPickMode != curr.mapPickMode ||
              (prev.origin != curr.origin && curr.origin != null && curr.destination != null) ||
              (prev.destination != curr.destination && curr.origin != null && curr.destination != null),
          listener: (context, state) {
            if (state.mapPickMode == MapPickMode.none &&
                state.hasBothPoints &&
                !_isSearchOpen) {
              setState(() {
                _isSearchOpen = true;
              });
            }
          },
        ),
      ],
      child: Scaffold(
        body: Stack(
          children: [
            _buildMap(context),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopSearchArea(context),
                    const SizedBox(height: 8),
                    _buildMapPickBanner(context),
                    _buildLiveStatusChip(context),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 12,
              bottom: 220,
              child: FloatingActionButton.small(
                heroTag: 'my-location-fab',
                tooltip: 'Mi ubicación',
                onPressed: _centerOnUserLocation,
                child: const Icon(Icons.my_location_rounded),
              ),
            ),
            BlocBuilder<RoutesCubit, RoutesState>(
              buildWhen: (prev, curr) =>
                  prev.selectedVariant?.id != curr.selectedVariant?.id ||
                  prev.selectedRoute?.code != curr.selectedRoute?.code ||
                  prev.variantDetail?.id != curr.variantDetail?.id,
              builder: (context, routesState) {
                final detail = routesState.variantDetail;
                final variantId =
                    routesState.selectedVariant?.id ?? detail?.id;
                final variantLabel = detail != null
                    ? 'Ruta ${detail.routeCode} (${detail.direction.displayLabel})'
                    : (routesState.selectedRoute != null
                        ? 'Ruta ${routesState.selectedRoute!.code}'
                        : null);

                return RouteCatalogSheet(
                  footer: TripTrackingBar(
                    selectedVariantId: variantId,
                    selectedVariantLabel: variantLabel,
                    locationService: widget.locationService,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMap(BuildContext context) {
    final routesState = context.watch<RoutesCubit>().state;
    final searchState = context.watch<RouteSearchBloc>().state;
    final detail = routesState.variantDetail;

    final polylines = _buildPolylines(detail);
    final stops = _buildStops(detail);
    final pins = _buildSearchPins(searchState);

    final liveBusColor = detail != null
        ? RouteColorUtils.colorForDirection(detail.colorHex, detail.direction)
        : RouteColorUtils.parseHex(
            routesState.selectedRoute?.colorHex ?? '#1D4ED8',
          );
    final liveRouteLabel =
        detail?.routeCode ?? routesState.selectedRoute?.code ?? 'Bus';

    return FlutterMapAdapter(
      controller: _mapController,
      initialCenter: GeoPoint(
        lat: widget.appConfig.defaultCenterLat,
        lng: widget.appConfig.defaultCenterLng,
      ),
      initialZoom: widget.appConfig.defaultZoom,
      tileUrl: widget.appConfig.tileUrl,
      userAgentPackageName: widget.appConfig.userAgentPackageName,
      tileProvider: widget.tileProvider,
      polylines: polylines,
      stops: stops,
      pins: pins,
      userLocation: _userLocation,
      onStopTap: _handleStopTap,
      onTap: searchState.mapPickMode != MapPickMode.none
          ? (point) =>
              context.read<RouteSearchBloc>().add(SearchMapPointPicked(point))
          : null,
      liveBusLayerBuilder: (_) => LiveBusesLayer(
        busColor: liveBusColor,
        routeLabel: liveRouteLabel,
        onBusTap: (bus) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                bus.freshnessSeconds != null
                    ? 'Unidad ${bus.label} · reportada hace ${bus.freshnessSeconds} s'
                    : 'Unidad ${bus.label} en vivo',
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopSearchArea(BuildContext context) {
    if (_isSearchOpen) {
      return RouteSearchSheet(
        onSuggestionSelected: _handleSuggestionSelected,
        onClose: () => setState(() => _isSearchOpen = false),
      );
    }

    final searchState = context.watch<RouteSearchBloc>().state;
    final colorScheme = Theme.of(context).colorScheme;
    final summary = searchState.hasBothPoints
        ? '${searchState.origin!.label} → ${searchState.destination!.label}'
        : '¿A dónde vas? Buscar rutas';

    return Material(
      color: colorScheme.surface,
      elevation: 4,
      shadowColor: const Color(0x33000000),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _isSearchOpen = true),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: searchState.hasBothPoints
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: searchState.hasBothPoints
                            ? colorScheme.onSurface
                            : colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
              if (searchState.suggestions.isNotEmpty ||
                  searchState.transfers.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${searchState.suggestions.length + searchState.transfers.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMapPickBanner(BuildContext context) {
    return BlocBuilder<RouteSearchBloc, RouteSearchState>(
      buildWhen: (prev, curr) => prev.mapPickMode != curr.mapPickMode,
      builder: (context, state) {
        if (state.mapPickMode == MapPickMode.none) {
          return const SizedBox.shrink();
        }
        final isOrigin = state.mapPickMode == MapPickMode.origin;
        return Material(
          color: isOrigin ? const Color(0xFF0F766E) : const Color(0xFFDC2626),
          borderRadius: BorderRadius.circular(12),
          elevation: 3,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.touch_app_rounded,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isOrigin
                        ? 'Toca el mapa para marcar tu origen'
                        : 'Toca el mapa para marcar tu destino',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => context.read<RouteSearchBloc>().add(
                        const SearchMapPickModeChanged(MapPickMode.none),
                      ),
                  child: const Text('Cancelar'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLiveStatusChip(BuildContext context) {
    return BlocBuilder<LiveBusesCubit, LiveBusesState>(
      builder: (context, state) {
        if (state.status == LiveBusesStatus.idle) {
          return const SizedBox.shrink();
        }

        final (IconData icon, Color dotColor, String text) =
            switch (state.status) {
          LiveBusesStatus.connecting => (
              Icons.sync_rounded,
              const Color(0xFFF59E0B),
              'Conectando en vivo…',
            ),
          LiveBusesStatus.live => (
              Icons.sensors_rounded,
              state.buses.isNotEmpty
                  ? const Color(0xFF16A34A)
                  : const Color(0xFF64748B),
              state.buses.isNotEmpty
                  ? '${state.buses.length} ${state.buses.length == 1 ? 'bus' : 'buses'} en vivo'
                  : 'Sin buses reportando aún',
            ),
          LiveBusesStatus.reconnecting => (
              Icons.sync_problem_rounded,
              const Color(0xFFF59E0B),
              state.reconnectAttempt > 0
                  ? 'Reconectando (#${state.reconnectAttempt})…'
                  : 'Reconectando en vivo…',
            ),
          LiveBusesStatus.error => (
              Icons.wifi_off_rounded,
              const Color(0xFFDC2626),
              state.errorMessage ?? 'Sin conexión en vivo',
            ),
          LiveBusesStatus.idle => (
              Icons.sensors_off_rounded,
              const Color(0xFF64748B),
              '',
            ),
        };

        return Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Material(
              color: const Color(0xEEFFFFFF),
              borderRadius: BorderRadius.circular(20),
              elevation: 2,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 14, color: dotColor),
                    const SizedBox(width: 6),
                    Text(
                      text,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<MapPolyline> _buildPolylines(RouteVariantDetail? detail) {
    if (detail == null || detail.points.length < 2) {
      return const [];
    }
    final color = RouteColorUtils.colorForDirection(
      detail.colorHex,
      detail.direction,
    );
    return [
      MapPolyline(
        id: 'variant-${detail.id}',
        points: detail.points,
        color: color,
        strokeWidth: 5.5,
        isDashed: RouteColorUtils.isDashed(detail.direction),
        label: '${detail.routeCode} ${detail.direction.displayLabel}',
      ),
    ];
  }

  List<MapStopMarker> _buildStops(RouteVariantDetail? detail) {
    if (detail == null || detail.stops.isEmpty) {
      return const [];
    }
    final color = RouteColorUtils.colorForDirection(
      detail.colorHex,
      detail.direction,
    );
    return detail.stops
        .map(
          (stop) => MapStopMarker(
            id: stop.id,
            position: GeoPoint(lat: stop.lat, lng: stop.lng),
            name: stop.name,
            sequenceOrder: stop.sequenceOrder,
            color: color,
            referenceNote: stop.referenceNote,
          ),
        )
        .toList(growable: false);
  }

  List<MapPin> _buildSearchPins(RouteSearchState searchState) {
    final pins = <MapPin>[];
    if (searchState.origin != null) {
      pins.add(
        MapPin(
          id: 'search-origin',
          position: GeoPoint(
            lat: searchState.origin!.lat,
            lng: searchState.origin!.lng,
          ),
          kind: MapPinKind.origin,
          label: searchState.origin!.label,
        ),
      );
    }
    if (searchState.destination != null) {
      pins.add(
        MapPin(
          id: 'search-destination',
          position: GeoPoint(
            lat: searchState.destination!.lat,
            lng: searchState.destination!.lng,
          ),
          kind: MapPinKind.destination,
          label: searchState.destination!.label,
        ),
      );
    }
    return pins;
  }
}
