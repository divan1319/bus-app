import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/minimal_widgets.dart';
import '../../../trip_tracking/presentation/bloc/trip_tracking_bloc.dart';
import '../../domain/entities/bus_route.dart';
import '../../domain/entities/bus_stop.dart';
import '../../domain/entities/route_variant.dart';
import '../bloc/routes_cubit.dart';
import '../utils/route_color_utils.dart';

/// Draggable minimalist bottom sheet smoothly transitioning between:
/// 1. The scannable monochrome route catalog (`Rutas disponibles`), and
/// 2. A focused route detail view with segmented `Ida / Vuelta` switcher,
///    embedded anonymous trip tracking bar, and interactive stop timeline.
class RouteCatalogSheet extends StatelessWidget {
  const RouteCatalogSheet({
    super.key,
    this.initialChildSize = 0.24,
    this.minChildSize = 0.14,
    this.maxChildSize = 0.72,
    this.controller,
    this.selectedStopId,
    this.onStopTap,
    this.onFitRouteTap,
    this.footer,
  });

  final double initialChildSize;
  final double minChildSize;
  final double maxChildSize;
  final DraggableScrollableController? controller;
  final int? selectedStopId;
  final ValueChanged<BusStop>? onStopTap;
  final VoidCallback? onFitRouteTap;
  final Widget? footer;

  bool _hasActiveTripBanner(BuildContext context) {
    try {
      final tripState = context.watch<TripTrackingBloc>().state;
      return tripState is! TripIdle && tripState is! TripStopped;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);
    final showFooterInCatalog = _hasActiveTripBanner(context);

    final midSnap = (initialChildSize + 0.24).clamp(
      initialChildSize + 0.05,
      maxChildSize - 0.05,
    );

    return DraggableScrollableSheet(
      controller: controller,
      initialChildSize: initialChildSize,
      minChildSize: minChildSize,
      maxChildSize: maxChildSize,
      snap: true,
      snapSizes: [minChildSize, initialChildSize, midSnap, maxChildSize],
      builder: (context, scrollController) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: AppRadii.sheetTop,
            border: Border(
              top: BorderSide(color: colorScheme.outlineVariant),
              left: BorderSide(color: colorScheme.outlineVariant),
              right: BorderSide(color: colorScheme.outlineVariant),
            ),
            boxShadow: [
              BoxShadow(
                color: semantics.floatingShadow,
                blurRadius: 24,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: AppRadii.sheetTop,
            child: BlocBuilder<RoutesCubit, RoutesState>(
              builder: (context, state) {
                final isFocused = state.selectedRoute != null;
                return CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 10),
                          Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: colorScheme.outline,
                              borderRadius: AppRadii.allPill,
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: AppMotion.fast,
                            switchInCurve: AppMotion.curve,
                            switchOutCurve: Curves.easeIn,
                            child: isFocused
                                ? _FocusedRouteHeader(
                                    key: ValueKey<int>(state.selectedRoute!.id),
                                    route: state.selectedRoute!,
                                    onBack: () {
                                      HapticFeedback.selectionClick();
                                      context
                                          .read<RoutesCubit>()
                                          .clearSelection();
                                    },
                                    onFitRouteTap: onFitRouteTap,
                                  )
                                : _CatalogHeader(
                                    key: const ValueKey<String>('catalog'),
                                    routeCount: state.status ==
                                            RoutesStatus.loaded
                                        ? state.routes.length
                                        : null,
                                  ),
                          ),
                          if (!isFocused &&
                              showFooterInCatalog &&
                              footer != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: footer!,
                            ),
                          const Divider(height: 1),
                        ],
                      ),
                    ),
                    if (isFocused)
                      ..._buildFocusedDetailSlivers(context, state)
                    else
                      ..._buildCatalogSlivers(context, state),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildCatalogSlivers(BuildContext context, RoutesState state) {
    final colorScheme = Theme.of(context).colorScheme;
    switch (state.status) {
      case RoutesStatus.initial:
      case RoutesStatus.loading:
        return [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            sliver: SliverList.separated(
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, _) => const _RouteCardSkeleton(),
            ),
          ),
        ];
      case RoutesStatus.error:
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      shape: BoxShape.circle,
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Icon(
                      Icons.wifi_off_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    state.errorMessage ?? 'No se pudieron cargar las rutas.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      context.read<RoutesCubit>().loadRoutes();
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
        ];
      case RoutesStatus.loaded:
        if (state.routes.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: Text(
                    'No hay rutas activas disponibles.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
            ),
          ];
        }

        return [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            sliver: SliverList.separated(
              itemCount: state.routes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final route = state.routes[index];
                return _RouteCard(
                  route: route,
                  onTapRoute: () {
                    HapticFeedback.selectionClick();
                    context.read<RoutesCubit>().selectRoute(route);
                  },
                  onSelectVariant: (variant) {
                    HapticFeedback.selectionClick();
                    context.read<RoutesCubit>().selectVariant(variant);
                  },
                );
              },
            ),
          ),
        ];
    }
  }

  List<Widget> _buildFocusedDetailSlivers(
    BuildContext context,
    RoutesState state,
  ) {
    final route = state.selectedRoute!;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (route.variants.isNotEmpty) ...[
                _DirectionSegmentedControl(
                  route: route,
                  selectedVariantId: state.selectedVariant?.id,
                  onSelect: (variant) {
                    HapticFeedback.selectionClick();
                    context.read<RoutesCubit>().selectVariant(variant);
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (footer != null) ...[
                footer!,
                const SizedBox(height: 14),
              ],
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: _SelectedStopsTimeline(
          state: state,
          selectedStopId: selectedStopId,
          onStopTap: onStopTap,
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
    ];
  }
}

class _CatalogHeader extends StatelessWidget {
  const _CatalogHeader({
    super.key,
    this.routeCount,
  });

  final int? routeCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Rutas disponibles',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (routeCount != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: AppRadii.allPill,
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Text(
                '$routeCount ${routeCount == 1 ? 'ruta' : 'rutas'}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FocusedRouteHeader extends StatelessWidget {
  const _FocusedRouteHeader({
    super.key,
    required this.route,
    required this.onBack,
    this.onFitRouteTap,
  });

  final BusRoute route;
  final VoidCallback onBack;
  final VoidCallback? onFitRouteTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final routeColor = RouteColorUtils.adaptiveForBrightness(
      RouteColorUtils.parseHex(route.colorHex),
      theme.brightness,
    );
    final badgeInk = RouteColorUtils.contrastForeground(routeColor);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 10),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Volver a rutas',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 40),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: routeColor,
              borderRadius: AppRadii.allXs,
            ),
            child: Text(
              route.code,
              style: TextStyle(
                color: badgeInk,
                fontWeight: FontWeight.w800,
                fontSize: 13,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  route.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                if (route.description.isNotEmpty)
                  Text(
                    route.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          if (onFitRouteTap != null)
            IconButton(
              tooltip: 'Encuadrar recorrido',
              onPressed: () {
                HapticFeedback.lightImpact();
                onFitRouteTap!();
              },
              icon: Icon(
                Icons.fit_screen_rounded,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.onTapRoute,
    required this.onSelectVariant,
  });

  final BusRoute route;
  final VoidCallback onTapRoute;
  final ValueChanged<RouteVariant> onSelectVariant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final routeColor = RouteColorUtils.adaptiveForBrightness(
      RouteColorUtils.parseHex(route.colorHex),
      theme.brightness,
    );
    final badgeInk = RouteColorUtils.contrastForeground(routeColor);

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: AppRadii.allMd,
      child: InkWell(
        borderRadius: AppRadii.allMd,
        onTap: onTapRoute,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: AppRadii.allMd,
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    constraints: const BoxConstraints(minWidth: 44),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: routeColor,
                      borderRadius: AppRadii.allXs,
                    ),
                    child: Text(
                      route.code,
                      style: TextStyle(
                        color: badgeInk,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          route.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (route.description.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            route.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              if (route.variants.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: route.variants.map((variant) {
                    final dirColor = RouteColorUtils.adaptiveForDirection(
                      route.colorHex,
                      variant.direction,
                      theme.brightness,
                    );
                    return Material(
                      color: colorScheme.surface,
                      borderRadius: AppRadii.allPill,
                      child: InkWell(
                        borderRadius: AppRadii.allPill,
                        onTap: () => onSelectVariant(variant),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: AppRadii.allPill,
                            border: Border.all(
                              color: colorScheme.outlineVariant,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: dirColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  variant.label.isNotEmpty
                                      ? '${variant.direction.displayLabel} · ${variant.label}'
                                      : variant.direction.displayLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(growable: false),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DirectionSegmentedControl extends StatelessWidget {
  const _DirectionSegmentedControl({
    required this.route,
    required this.selectedVariantId,
    required this.onSelect,
  });

  final BusRoute route;
  final int? selectedVariantId;
  final ValueChanged<RouteVariant> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: AppRadii.allSm,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        children: route.variants.map((variant) {
          final isSelected = selectedVariantId == variant.id;
          final dirColor = RouteColorUtils.adaptiveForDirection(
            route.colorHex,
            variant.direction,
            theme.brightness,
          );
          return Expanded(
            child: GestureDetector(
              onTap: () => onSelect(variant),
              child: AnimatedContainer(
                duration: AppMotion.fast,
                curve: AppMotion.curve,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? colorScheme.surface : Colors.transparent,
                  borderRadius: AppRadii.allXs,
                  border: Border.all(
                    color: isSelected
                        ? dirColor.withValues(alpha: 0.55)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      variant.direction == RouteDirection.inbound
                          ? Icons.arrow_back_rounded
                          : Icons.arrow_forward_rounded,
                      size: 14,
                      color: isSelected
                          ? dirColor
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        variant.label.isNotEmpty
                            ? '${variant.direction.displayLabel}: ${variant.label}'
                            : variant.direction.displayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? colorScheme.onSurface
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}

class _SelectedStopsTimeline extends StatelessWidget {
  const _SelectedStopsTimeline({
    required this.state,
    required this.selectedStopId,
    required this.onStopTap,
  });

  final RoutesState state;
  final int? selectedStopId;
  final ValueChanged<BusStop>? onStopTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (state.detailStatus == VariantDetailStatus.loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            SkeletonBox(height: 16, width: 120),
            SizedBox(height: 12),
            SkeletonBox(height: 36, width: double.infinity),
            SizedBox(height: 8),
            SkeletonBox(height: 36, width: double.infinity),
            SizedBox(height: 8),
            SkeletonBox(height: 36, width: double.infinity),
          ],
        ),
      );
    }

    if (state.detailStatus == VariantDetailStatus.error) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          state.detailErrorMessage ?? 'No se pudo cargar el recorrido.',
          style: TextStyle(color: colorScheme.error, fontSize: 13),
        ),
      );
    }

    final detail = state.variantDetail;
    if (detail == null || detail.stops.isEmpty) {
      return const SizedBox.shrink();
    }

    final accent = RouteColorUtils.adaptiveForDirection(
      detail.colorHex,
      detail.direction,
      theme.brightness,
    );
    final accentInk = RouteColorUtils.contrastForeground(accent);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Paradas (${detail.stops.length})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: AppRadii.allPill,
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 3,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      detail.direction == RouteDirection.inbound
                          ? 'Vuelta (línea punteada)'
                          : detail.direction.displayLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < detail.stops.length; i++)
            _StopTimelineRow(
              stop: detail.stops[i],
              isFirst: i == 0,
              isLast: i == detail.stops.length - 1,
              isSelected: detail.stops[i].id == selectedStopId,
              accent: accent,
              accentInk: accentInk,
              onTap: onStopTap == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onStopTap!(detail.stops[i]);
                    },
            ),
        ],
      ),
    );
  }
}

class _StopTimelineRow extends StatelessWidget {
  const _StopTimelineRow({
    required this.stop,
    required this.isFirst,
    required this.isLast,
    required this.isSelected,
    required this.accent,
    required this.accentInk,
    this.onTap,
  });

  final BusStop stop;
  final bool isFirst;
  final bool isLast;
  final bool isSelected;
  final Color accent;
  final Color accentInk;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      color: isSelected
          ? accent.withValues(alpha: 0.10)
          : Colors.transparent,
      borderRadius: AppRadii.allSm,
      child: InkWell(
        borderRadius: AppRadii.allSm,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 26,
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          width: 2,
                          color: isFirst
                              ? Colors.transparent
                              : accent.withValues(alpha: 0.35),
                        ),
                      ),
                      AnimatedContainer(
                        duration: AppMotion.fast,
                        width: isSelected ? 24 : 22,
                        height: isSelected ? 24 : 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isSelected ? accent : colorScheme.surface,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: accent,
                            width: isSelected ? 2 : 1.6,
                          ),
                        ),
                        child: Text(
                          '${stop.sequenceOrder}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: isSelected ? accentInk : accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          width: 2,
                          color: isLast
                              ? Colors.transparent
                              : accent.withValues(alpha: 0.35),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          stop.name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w600,
                          ),
                        ),
                        if (stop.referenceNote.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            stop.referenceNote,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (onTap != null)
                  Center(
                    child: Icon(
                      Icons.my_location_rounded,
                      size: 15,
                      color: isSelected
                          ? accent
                          : colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RouteCardSkeleton extends StatelessWidget {
  const _RouteCardSkeleton();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: AppRadii.allMd,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonBox(width: 44, height: 28),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 160, height: 14),
                    SizedBox(height: 6),
                    SkeletonBox(width: 110, height: 11),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          Row(
            children: [
              SkeletonBox(width: 96, height: 24),
              SizedBox(width: 8),
              SkeletonBox(width: 96, height: 24),
            ],
          ),
        ],
      ),
    );
  }
}
