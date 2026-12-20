import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/bus_route.dart';
import '../../domain/entities/route_variant.dart';
import '../bloc/routes_cubit.dart';
import '../utils/route_color_utils.dart';

/// Draggable bottom sheet displaying the route catalog with distinct Ida / Vuelta
/// direction chips and a preview of ordered stops for the selected variant.
class RouteCatalogSheet extends StatelessWidget {
  const RouteCatalogSheet({
    super.key,
    this.initialChildSize = 0.24,
    this.minChildSize = 0.14,
    this.maxChildSize = 0.65,
    this.footer,
  });

  final double initialChildSize;
  final double minChildSize;
  final double maxChildSize;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DraggableScrollableSheet(
      initialChildSize: initialChildSize,
      minChildSize: minChildSize,
      maxChildSize: maxChildSize,
      snap: true,
      snapSizes: [minChildSize, initialChildSize, maxChildSize],
      builder: (context, scrollController) {
        return Material(
          color: colorScheme.surface,
          elevation: 8,
          shadowColor: const Color(0x33000000),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: BlocBuilder<RoutesCubit, RoutesState>(
            builder: (context, state) {
              return CustomScrollView(
                controller: scrollController,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 10),
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
                          child: Row(
                            children: [
                              Icon(
                                Icons.directions_bus_rounded,
                                size: 20,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  state.selectedRoute == null
                                      ? 'Rutas disponibles'
                                      : 'Ruta ${state.selectedRoute!.code} · ${state.selectedRoute!.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (state.selectedRoute != null)
                                IconButton(
                                  tooltip: 'Limpiar selección',
                                  onPressed: () =>
                                      context.read<RoutesCubit>().clearSelection(),
                                  icon: const Icon(Icons.close_rounded, size: 20),
                                ),
                            ],
                          ),
                        ),
                        if (footer != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                            child: footer!,
                          ),
                        const Divider(height: 1),
                      ],
                    ),
                  ),
                  ..._buildBodySlivers(context, state),
                ],
              );
            },
          ),
        );
      },
    );
  }

  List<Widget> _buildBodySlivers(BuildContext context, RoutesState state) {
    switch (state.status) {
      case RoutesStatus.initial:
      case RoutesStatus.loading:
        return const [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        ];
      case RoutesStatus.error:
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    state.errorMessage ?? 'No se pudieron cargar las rutas.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => context.read<RoutesCubit>().loadRoutes(),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
        ];
      case RoutesStatus.loaded:
        if (state.routes.isEmpty) {
          return const [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No hay rutas activas disponibles.')),
              ),
            ),
          ];
        }

        return [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            sliver: SliverList.separated(
              itemCount: state.routes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final route = state.routes[index];
                final isSelected = state.selectedRoute?.id == route.id;
                return _RouteCard(
                  route: route,
                  isSelected: isSelected,
                  selectedVariantId:
                      isSelected ? state.selectedVariant?.id : null,
                  onTapRoute: () =>
                      context.read<RoutesCubit>().selectRoute(route),
                  onSelectVariant: (variant) =>
                      context.read<RoutesCubit>().selectVariant(variant),
                );
              },
            ),
          ),
          if (state.selectedVariant != null)
            SliverToBoxAdapter(
              child: _SelectedStopsPreview(state: state),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ];
    }
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.isSelected,
    required this.selectedVariantId,
    required this.onTapRoute,
    required this.onSelectVariant,
  });

  final BusRoute route;
  final bool isSelected;
  final int? selectedVariantId;
  final VoidCallback onTapRoute;
  final ValueChanged<RouteVariant> onSelectVariant;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final baseColor = RouteColorUtils.parseHex(route.colorHex);

    return Material(
      color: isSelected
          ? baseColor.withValues(alpha: 0.08)
          : colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTapRoute,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? baseColor : colorScheme.outlineVariant,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: baseColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      route.code,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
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
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        if (route.description.isNotEmpty)
                          Text(
                            route.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (route.variants.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: route.variants.map((variant) {
                    final dirColor = RouteColorUtils.colorForDirection(
                      route.colorHex,
                      variant.direction,
                    );
                    final chipSelected = selectedVariantId == variant.id;
                    return ChoiceChip(
                      selected: chipSelected,
                      onSelected: (_) => onSelectVariant(variant),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(
                        color: chipSelected
                            ? dirColor
                            : dirColor.withValues(alpha: 0.45),
                      ),
                      selectedColor: dirColor,
                      backgroundColor: dirColor.withValues(alpha: 0.08),
                      avatar: Icon(
                        variant.direction == RouteDirection.inbound
                            ? Icons.arrow_back_rounded
                            : Icons.arrow_forward_rounded,
                        size: 14,
                        color: chipSelected ? Colors.white : dirColor,
                      ),
                      label: Text(
                        variant.label.isNotEmpty
                            ? '${variant.direction.displayLabel}: ${variant.label}'
                            : variant.direction.displayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: chipSelected ? Colors.white : dirColor,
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

class _SelectedStopsPreview extends StatelessWidget {
  const _SelectedStopsPreview({required this.state});

  final RoutesState state;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (state.detailStatus == VariantDetailStatus.loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: LinearProgressIndicator()),
      );
    }

    if (state.detailStatus == VariantDetailStatus.error) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          state.detailErrorMessage ?? 'No se pudo cargar el recorrido.',
          style: TextStyle(color: colorScheme.error),
        ),
      );
    }

    final detail = state.variantDetail;
    if (detail == null || detail.stops.isEmpty) {
      return const SizedBox.shrink();
    }

    final accent = RouteColorUtils.colorForDirection(
      detail.colorHex,
      detail.direction,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Paradas (${detail.stops.length})',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  detail.direction == RouteDirection.inbound
                      ? 'Vuelta (línea punteada)'
                      : detail.direction.displayLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final stop in detail.stops)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                      border: Border.all(color: accent, width: 1.5),
                    ),
                    child: Text(
                      '${stop.sequenceOrder}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stop.name,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (stop.referenceNote.isNotEmpty)
                          Text(
                            stop.referenceNote,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
