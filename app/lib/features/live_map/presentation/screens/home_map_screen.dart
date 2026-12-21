import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/map/flutter_map_adapter.dart';
import '../../../../core/map/map_models.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/minimal_widgets.dart';
import '../../../../core/theme/theme_mode_cubit.dart';
import '../../../routes/domain/entities/bus_stop.dart';
import '../../../routes/domain/entities/route_suggestion.dart';
import '../../../routes/domain/entities/route_variant_detail.dart';
import '../../../routes/presentation/bloc/route_search_bloc.dart';
import '../../../routes/presentation/bloc/routes_cubit.dart';
import '../../../routes/presentation/utils/route_color_utils.dart';
import '../../../routes/presentation/widgets/route_catalog_sheet.dart';
import '../../../routes/presentation/widgets/route_search_sheet.dart';
import '../../../trip_tracking/presentation/bloc/trip_tracking_bloc.dart';
import '../../../trip_tracking/presentation/widgets/trip_tracking_bar.dart';
import '../bloc/live_buses_cubit.dart';
import '../widgets/live_buses_layer.dart';

sealed class _MapCallout {
  const _MapCallout();
}

final class _StopCallout extends _MapCallout {
  const _StopCallout({
    required this.sequenceOrder,
    required this.name,
    required this.accent,
    this.referenceNote,
  });

  final int sequenceOrder;
  final String name;
  final Color accent;
  final String? referenceNote;
}

final class _BusCallout extends _MapCallout {
  const _BusCallout({
    required this.label,
    required this.accent,
    required this.reportCount,
    this.freshnessSeconds,
  });

  final String label;
  final Color accent;
  final int reportCount;
  final int? freshnessSeconds;
}

/// Main minimalist commuter map screen composing the adaptive [FlutterMapAdapter],
/// isolated [LiveBusesLayer], smooth top search & theme toggle, dynamic right-edge
/// controls synchronized with the draggable [RouteCatalogSheet], and floating
/// stop/bus callout preview.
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

class _HomeMapScreenState extends State<HomeMapScreen>
    with WidgetsBindingObserver {
  static const double _sheetInitialSize = 0.24;
  static const double _sheetMinSize = 0.14;
  static const double _sheetMaxSize = 0.72;

  final FlutterMapAdapterController _mapController =
      FlutterMapAdapterController();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final ValueNotifier<double> _sheetExtent =
      ValueNotifier<double>(_sheetInitialSize);

  StreamSubscription<LocationPoint>? _userLocationSubscription;
  GeoPoint? _userLocation;
  bool _isSearchOpen = false;
  bool _reopenSearchAfterMapPick = false;
  int? _lastFittedVariantId;
  int? _selectedStopId;
  _MapCallout? _callout;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sheetController.addListener(_onSheetExtentChanged);
    if (widget.autoLoadRoutes) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<RoutesCubit>().loadRoutes();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final tripBloc = context.read<TripTrackingBloc>();
    if (state == AppLifecycleState.resumed) {
      tripBloc.add(const TripAppLifecycleChanged(inForeground: true));
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      tripBloc.add(const TripAppLifecycleChanged(inForeground: false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sheetController.removeListener(_onSheetExtentChanged);
    _sheetController.dispose();
    _sheetExtent.dispose();
    _userLocationSubscription?.cancel();
    _userLocationSubscription = null;
    _mapController.dispose();
    super.dispose();
  }

  void _onSheetExtentChanged() {
    if (!_sheetController.isAttached) return;
    final next = _sheetController.size.clamp(_sheetMinSize, _sheetMaxSize);
    if ((next - _sheetExtent.value).abs() > 0.002) {
      _sheetExtent.value = next;
    }
  }

  ThemeModeCubit? _maybeWatchThemeCubit(BuildContext context) {
    try {
      return context.watch<ThemeModeCubit>();
    } catch (_) {
      return null;
    }
  }

  Future<void> _centerOnUserLocation() async {
    HapticFeedback.lightImpact();
    final permission = await widget.locationService.requestPermission();
    if (!mounted || permission != LocationPermissionStatus.granted) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content:
                  Text('Activa el permiso de ubicación para centrar el mapa.'),
            ),
          );
      }
      return;
    }

    final result = await widget.locationService.getCurrentPosition();
    if (!mounted) return;

    result.fold(
      onFailure: (failure) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(failure.message)));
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
        .positionStream(distanceFilterMeters: 15)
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

  void _fitCurrentRoute(RouteVariantDetail? detail) {
    if (detail == null || detail.points.isEmpty) return;
    _mapController.fitBounds(
      detail.points,
      padding: const EdgeInsets.fromLTRB(44, 128, 44, 280),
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

  void _handleMapStopTap(MapStopMarker stop) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedStopId = stop.id;
      _callout = _StopCallout(
        sequenceOrder: stop.sequenceOrder,
        name: stop.name,
        accent: stop.color,
        referenceNote: stop.referenceNote,
      );
    });
    _mapController.moveTo(stop.position, zoom: 15.8);
  }

  void _handleTimelineStopTap(BusStop stop, RouteVariantDetail? detail) {
    final brightness = Theme.of(context).brightness;
    final accent = detail != null
        ? RouteColorUtils.adaptiveForDirection(
            detail.colorHex,
            detail.direction,
            brightness,
          )
        : Theme.of(context).colorScheme.primary;
    setState(() {
      _selectedStopId = stop.id;
      _callout = _StopCallout(
        sequenceOrder: stop.sequenceOrder,
        name: stop.name,
        accent: accent,
        referenceNote: stop.referenceNote,
      );
    });
    _mapController.moveTo(GeoPoint(lat: stop.lat, lng: stop.lng), zoom: 15.8);
    if (_sheetController.isAttached && _sheetController.size > 0.45) {
      _sheetController.animateTo(
        0.34,
        duration: AppMotion.normal,
        curve: AppMotion.curve,
      );
    }
  }

  void _handleBusTap(LiveBusMarker bus) {
    HapticFeedback.selectionClick();
    setState(() {
      _callout = _BusCallout(
        label: bus.label,
        accent: bus.color,
        reportCount: bus.reportCount,
        freshnessSeconds: bus.freshnessSeconds,
      );
    });
    _mapController.moveTo(bus.position);
  }

  Future<void> _cycleTheme(ThemeModeCubit cubit) async {
    HapticFeedback.lightImpact();
    await cubit.cycleThemeMode();
    if (!mounted) return;
    final nextMode = cubit.state;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1400),
          content: Text('Apariencia: ${nextMode.displayLabel}'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final semantics = AppTheme.semanticsOf(context);
    final routesState = context.watch<RoutesCubit>().state;
    final activeDetail = routesState.variantDetail;

    return MultiBlocListener(
      listeners: [
        BlocListener<RoutesCubit, RoutesState>(
          listenWhen: (prev, curr) =>
              prev.selectedVariant?.id != curr.selectedVariant?.id ||
              prev.variantDetail?.id != curr.variantDetail?.id,
          listener: (context, state) {
            final variantId =
                state.selectedVariant?.id ?? state.variantDetail?.id;
            final liveCubit = context.read<LiveBusesCubit>();
            if (variantId != null) {
              liveCubit.watchVariant(variantId);
            } else {
              _lastFittedVariantId = null;
              liveCubit.clear();
            }

            if (_selectedStopId != null || _callout != null) {
              setState(() {
                _selectedStopId = null;
                _callout = null;
              });
            }

            final detail = state.variantDetail;
            if (detail != null &&
                detail.points.isNotEmpty &&
                detail.id != _lastFittedVariantId) {
              _lastFittedVariantId = detail.id;
              _fitCurrentRoute(detail);
              if (_sheetController.isAttached &&
                  _sheetController.size < 0.42) {
                _sheetController.animateTo(
                  0.48,
                  duration: AppMotion.slow,
                  curve: AppMotion.curve,
                );
              }
            }
          },
        ),
        BlocListener<RouteSearchBloc, RouteSearchState>(
          listenWhen: (prev, curr) {
            final finishedPickingPoint =
                prev.mapPickMode != MapPickMode.none &&
                    curr.mapPickMode == MapPickMode.none &&
                    (_reopenSearchAfterMapPick ||
                        prev.origin != curr.origin ||
                        prev.destination != curr.destination);
            final completedBothPoints =
                (prev.origin != curr.origin ||
                        prev.destination != curr.destination) &&
                    curr.hasBothPoints;
            return finishedPickingPoint || completedBothPoints;
          },
          listener: (context, state) {
            _reopenSearchAfterMapPick = false;
            if (state.mapPickMode == MapPickMode.none && !_isSearchOpen) {
              setState(() {
                _isSearchOpen = true;
              });
            }
          },
        ),
      ],
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final screenHeight = constraints.maxHeight;
            final attributionBottom = (screenHeight * _sheetMinSize) + 8;

            return Stack(
              children: [
                _buildMap(
                  context,
                  routesState: routesState,
                  attributionPadding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    attributionBottom,
                  ),
                ),
                // Soft backdrop scrim when search card is expanded.
                IgnorePointer(
                  ignoring: !_isSearchOpen,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _isSearchOpen = false),
                    child: AnimatedOpacity(
                      duration: AppMotion.fast,
                      curve: AppMotion.curve,
                      opacity: _isSearchOpen ? 1.0 : 0.0,
                      child: ColoredBox(
                        color: semantics.scrim,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                // Dynamic floating map controls & selected stop/bus callout
                // synced smoothly above the draggable bottom sheet.
                ValueListenableBuilder<double>(
                  valueListenable: _sheetExtent,
                  builder: (context, extent, _) {
                    final bottomOffset = (screenHeight * extent).clamp(
                          screenHeight * _sheetMinSize,
                          screenHeight * 0.62,
                        ) +
                        12;

                    return Stack(
                      children: [
                        if (_callout != null)
                          Positioned(
                            left: 12,
                            right: 68,
                            bottom: bottomOffset,
                            child: AnimatedSwitcher(
                              duration: AppMotion.fast,
                              switchInCurve: AppMotion.curve,
                              child: _FloatingCalloutCard(
                                key: ValueKey<_MapCallout?>(_callout),
                                callout: _callout!,
                                onDismiss: () => setState(() {
                                  _callout = null;
                                  _selectedStopId = null;
                                }),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 12,
                          bottom: bottomOffset,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (activeDetail != null &&
                                  activeDetail.points.isNotEmpty) ...[
                                _CircularMapControlButton(
                                  tooltip: 'Encuadrar ruta',
                                  icon: Icons.fit_screen_rounded,
                                  size: 44,
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    _fitCurrentRoute(activeDetail);
                                  },
                                ),
                                const SizedBox(height: 8),
                              ],
                              _CircularMapControlButton(
                                tooltip: 'Mi ubicación',
                                icon: Icons.my_location_rounded,
                                size: 46,
                                onTap: _centerOnUserLocation,
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
                // Draggable bottom sheet (Catalog ↔ Focused Route Detail).
                Builder(
                  builder: (context) {
                    final variantId =
                        routesState.selectedVariant?.id ?? activeDetail?.id;
                    final variantLabel = activeDetail != null
                        ? 'Ruta ${activeDetail.routeCode} (${activeDetail.direction.displayLabel})'
                        : (routesState.selectedRoute != null
                            ? 'Ruta ${routesState.selectedRoute!.code}'
                            : null);

                    return RouteCatalogSheet(
                      controller: _sheetController,
                      initialChildSize: _sheetInitialSize,
                      minChildSize: _sheetMinSize,
                      maxChildSize: _sheetMaxSize,
                      selectedStopId: _selectedStopId,
                      onStopTap: (stop) =>
                          _handleTimelineStopTap(stop, activeDetail),
                      onFitRouteTap: activeDetail != null &&
                              activeDetail.points.isNotEmpty
                          ? () => _fitCurrentRoute(activeDetail)
                          : null,
                      footer: TripTrackingBar(
                        selectedVariantId: variantId,
                        selectedVariantLabel: variantLabel,
                        locationService: widget.locationService,
                      ),
                    );
                  },
                ),
                // Top floating search bar, theme switcher, pick banner & live status.
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Flexible(
                          child: _buildTopSearchArea(context),
                        ),
                        const SizedBox(height: 8),
                        _buildMapPickBanner(context),
                        if (!_isSearchOpen) _buildLiveStatusChip(context),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMap(
    BuildContext context, {
    required RoutesState routesState,
    required EdgeInsets attributionPadding,
  }) {
    final brightness = Theme.of(context).brightness;
    final searchState = context.watch<RouteSearchBloc>().state;
    final detail = routesState.variantDetail;

    final polylines = _buildPolylines(detail, brightness);
    final stops = _buildStops(detail, brightness);
    final pins = _buildSearchPins(searchState);

    final liveBusColor = detail != null
        ? RouteColorUtils.adaptiveForDirection(
            detail.colorHex,
            detail.direction,
            brightness,
          )
        : RouteColorUtils.adaptiveForBrightness(
            RouteColorUtils.parseHex(
              routesState.selectedRoute?.colorHex ?? '#2563EB',
            ),
            brightness,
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
      attributionPadding: attributionPadding,
      polylines: polylines,
      stops: stops,
      pins: pins,
      userLocation: _userLocation,
      onStopTap: _handleMapStopTap,
      onTap: searchState.mapPickMode != MapPickMode.none
          ? (point) {
              HapticFeedback.lightImpact();
              _reopenSearchAfterMapPick = true;
              context.read<RouteSearchBloc>().add(SearchMapPointPicked(point));
            }
          : (_) {
              if (_callout != null || _selectedStopId != null) {
                setState(() {
                  _callout = null;
                  _selectedStopId = null;
                });
              }
            },
      liveBusLayerBuilder: (_) => LiveBusesLayer(
        busColor: liveBusColor,
        routeLabel: liveRouteLabel,
        onBusTap: _handleBusTap,
      ),
    );
  }

  Widget _buildTopSearchArea(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppMotion.normal,
      switchInCurve: AppMotion.curve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.04),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: _isSearchOpen
          ? KeyedSubtree(
              key: const ValueKey<String>('search-open'),
              child: RouteSearchSheet(
                onSuggestionSelected: _handleSuggestionSelected,
                onClose: () => setState(() => _isSearchOpen = false),
              ),
            )
          : KeyedSubtree(
              key: const ValueKey<String>('search-closed'),
              child: _buildClosedTopRow(context),
            ),
    );
  }

  Widget _buildClosedTopRow(BuildContext context) {
    final searchState = context.watch<RouteSearchBloc>().state;
    final themeCubit = _maybeWatchThemeCubit(context);
    final colorScheme = Theme.of(context).colorScheme;
    final hasAnyPoint =
        searchState.origin != null || searchState.destination != null;
    final summary = searchState.hasBothPoints
        ? '${searchState.origin!.label} → ${searchState.destination!.label}'
        : searchState.origin != null
            ? '${searchState.origin!.label} → ¿A dónde vas?'
            : searchState.destination != null
                ? 'Origen → ${searchState.destination!.label}'
                : '¿A dónde vas? Buscar rutas';
    final totalResults =
        searchState.suggestions.length + searchState.transfers.length;

    return Row(
      children: [
        Expanded(
          child: FloatingPillSurface(
            borderRadius: AppRadii.allMd,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _isSearchOpen = true);
            },
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: colorScheme.onSurface,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight:
                              hasAnyPoint ? FontWeight.w600 : FontWeight.w500,
                          color: hasAnyPoint
                              ? colorScheme.onSurface
                              : colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
                if (totalResults > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: AppRadii.allPill,
                    ),
                    child: Text(
                      '$totalResults',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (themeCubit != null) ...[
          const SizedBox(width: 8),
          _ThemeCycleButton(
            mode: themeCubit.state,
            onTap: () => _cycleTheme(themeCubit),
          ),
        ],
      ],
    );
  }

  Widget _buildMapPickBanner(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);

    return BlocBuilder<RouteSearchBloc, RouteSearchState>(
      buildWhen: (prev, curr) => prev.mapPickMode != curr.mapPickMode,
      builder: (context, state) {
        final isActive = state.mapPickMode != MapPickMode.none;
        final isOrigin = state.mapPickMode == MapPickMode.origin;
        final accent = isOrigin ? semantics.originPin : semantics.destinationPin;

        return AnimatedSwitcher(
          duration: AppMotion.fast,
          switchInCurve: AppMotion.curve,
          child: !isActive
              ? const SizedBox.shrink()
              : Padding(
                  key: ValueKey<MapPickMode>(state.mapPickMode),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: FloatingPillSurface(
                    color: colorScheme.inverseSurface,
                    borderColor: accent.withValues(alpha: 0.7),
                    borderRadius: AppRadii.allMd,
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: isOrigin
                                ? BoxShape.circle
                                : BoxShape.rectangle,
                            borderRadius: isOrigin
                                ? null
                                : BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isOrigin
                                ? 'Toca el mapa para marcar tu origen'
                                : 'Toca el mapa para marcar tu destino',
                            style: TextStyle(
                              color: colorScheme.onInverseSurface,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.onInverseSurface,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () {
                            _reopenSearchAfterMapPick = false;
                            context.read<RouteSearchBloc>().add(
                                  const SearchMapPickModeChanged(
                                    MapPickMode.none,
                                  ),
                                );
                          },
                          child: const Text('Cancelar'),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _buildLiveStatusChip(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);

    return BlocBuilder<LiveBusesCubit, LiveBusesState>(
      builder: (context, state) {
        if (state.status == LiveBusesStatus.idle) {
          return const SizedBox.shrink();
        }

        final (
          IconData? icon,
          Color dotColor,
          bool shouldPulse,
          String text,
        ) = switch (state.status) {
          LiveBusesStatus.connecting => (
              Icons.sync_rounded,
              semantics.warning,
              false,
              'Conectando en vivo…',
            ),
          LiveBusesStatus.live => (
              null,
              state.buses.isNotEmpty
                  ? semantics.live
                  : colorScheme.onSurfaceVariant,
              state.buses.isNotEmpty,
              state.buses.isNotEmpty
                  ? '${state.buses.length} ${state.buses.length == 1 ? 'bus' : 'buses'} en vivo'
                  : 'Sin buses reportando aún',
            ),
          LiveBusesStatus.reconnecting => (
              Icons.sync_problem_rounded,
              semantics.warning,
              false,
              state.reconnectAttempt > 0
                  ? 'Reconectando (#${state.reconnectAttempt})…'
                  : 'Reconectando en vivo…',
            ),
          LiveBusesStatus.error => (
              Icons.wifi_off_rounded,
              semantics.danger,
              false,
              state.errorMessage ?? 'Sin conexión en vivo',
            ),
          LiveBusesStatus.idle => (
              Icons.sensors_off_rounded,
              colorScheme.onSurfaceVariant,
              false,
              '',
            ),
        };

        return Align(
          alignment: Alignment.centerLeft,
          child: FloatingPillSurface(
            borderRadius: AppRadii.allPill,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null)
                  Icon(icon, size: 14, color: dotColor)
                else
                  PulsingDot(
                    color: dotColor,
                    size: 7,
                    pulse: shouldPulse,
                  ),
                const SizedBox(width: 6),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<MapPolyline> _buildPolylines(
    RouteVariantDetail? detail,
    Brightness brightness,
  ) {
    if (detail == null || detail.points.length < 2) {
      return const [];
    }
    final color = RouteColorUtils.adaptiveForDirection(
      detail.colorHex,
      detail.direction,
      brightness,
    );
    return [
      MapPolyline(
        id: 'variant-${detail.id}',
        points: detail.points,
        color: color,
        strokeWidth: 5.2,
        isDashed: RouteColorUtils.isDashed(detail.direction),
        label: '${detail.routeCode} ${detail.direction.displayLabel}',
      ),
    ];
  }

  List<MapStopMarker> _buildStops(
    RouteVariantDetail? detail,
    Brightness brightness,
  ) {
    if (detail == null || detail.stops.isEmpty) {
      return const [];
    }
    final color = RouteColorUtils.adaptiveForDirection(
      detail.colorHex,
      detail.direction,
      brightness,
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
            isSelected: stop.id == _selectedStopId,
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

class _ThemeCycleButton extends StatelessWidget {
  const _ThemeCycleButton({
    required this.mode,
    required this.onTap,
  });

  final ThemeMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Cambiar tema (${mode.displayLabel})',
      child: SizedBox(
        width: 48,
        height: 48,
        child: FloatingPillSurface(
          borderRadius: AppRadii.allMd,
          onTap: onTap,
          child: Center(
            child: AnimatedSwitcher(
              duration: AppMotion.fast,
              transitionBuilder: (child, animation) => RotationTransition(
                turns: Tween<double>(begin: 0.85, end: 1.0).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Icon(
                mode.icon,
                key: ValueKey<ThemeMode>(mode),
                size: 20,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircularMapControlButton extends StatelessWidget {
  const _CircularMapControlButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.size = 46,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: size,
        height: size,
        child: FloatingPillSurface(
          borderRadius: AppRadii.allPill,
          onTap: onTap,
          child: Center(
            child: Icon(
              icon,
              size: 20,
              color: colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingCalloutCard extends StatelessWidget {
  const _FloatingCalloutCard({
    super.key,
    required this.callout,
    required this.onDismiss,
  });

  final _MapCallout callout;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return FloatingPillSurface(
      borderRadius: AppRadii.allMd,
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      child: switch (callout) {
        _StopCallout(
          :final sequenceOrder,
          :final name,
          :final accent,
          :final referenceNote,
        ) =>
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$sequenceOrder',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: RouteColorUtils.contrastForeground(accent),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (referenceNote != null && referenceNote.isNotEmpty)
                      Text(
                        referenceNote,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                tooltip: 'Cerrar detalle',
                onPressed: onDismiss,
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        _BusCallout(
          :final label,
          :final accent,
          :final reportCount,
          :final freshnessSeconds,
        ) =>
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: AppRadii.allXs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.directions_bus_rounded,
                      size: 14,
                      color: RouteColorUtils.contrastForeground(accent),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: RouteColorUtils.contrastForeground(accent),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Unidad $label en vivo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      freshnessSeconds != null
                          ? 'Reportada hace $freshnessSeconds s · $reportCount ${reportCount == 1 ? 'reporte' : 'reportes'}'
                          : '$reportCount ${reportCount == 1 ? 'reporte activo' : 'reportes activos'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                tooltip: 'Cerrar detalle',
                onPressed: onDismiss,
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
      },
    );
  }
}
