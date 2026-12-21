import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/minimal_widgets.dart';
import '../../domain/entities/route_suggestion.dart';
import '../../domain/entities/route_transfer_suggestion.dart';
import '../bloc/route_search_bloc.dart';
import '../utils/route_color_utils.dart';

/// Compact monochrome origin/destination search card with inline map-pick icons,
/// animated swap action, skeleton loaders, and ranked route suggestions.
class RouteSearchSheet extends StatefulWidget {
  const RouteSearchSheet({
    super.key,
    required this.onSuggestionSelected,
    required this.onClose,
  });

  final ValueChanged<RouteSuggestion> onSuggestionSelected;
  final VoidCallback onClose;

  @override
  State<RouteSearchSheet> createState() => _RouteSearchSheetState();
}

class _RouteSearchSheetState extends State<RouteSearchSheet> {
  late final TextEditingController _originController;
  late final TextEditingController _destinationController;
  double _swapTurns = 0;

  @override
  void initState() {
    super.initState();
    final initial = context.read<RouteSearchBloc>().state;
    _originController = TextEditingController(text: initial.originQuery);
    _destinationController =
        TextEditingController(text: initial.destinationQuery);
  }

  @override
  void dispose() {
    _originController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  void _syncController(TextEditingController controller, String value) {
    if (controller.text == value) return;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _handleSwap(RouteSearchBloc bloc) {
    HapticFeedback.lightImpact();
    setState(() {
      _swapTurns += 0.5;
    });
    bloc.add(const SearchOriginDestinationSwapped());
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);

    return BlocConsumer<RouteSearchBloc, RouteSearchState>(
      listenWhen: (prev, curr) =>
          prev.originQuery != curr.originQuery ||
          prev.destinationQuery != curr.destinationQuery,
      listener: (context, state) {
        _syncController(_originController, state.originQuery);
        _syncController(_destinationController, state.destinationQuery);
      },
      builder: (context, state) {
        final bloc = context.read<RouteSearchBloc>();
        final hasAnyInput = state.origin != null ||
            state.destination != null ||
            state.originQuery.isNotEmpty ||
            state.destinationQuery.isNotEmpty;

        return FloatingPillSurface(
          color: colorScheme.surface,
          borderColor: colorScheme.outlineVariant,
          borderRadius: AppRadii.allLg,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 10, 12, 14),
              child: AnimatedSize(
                duration: AppMotion.normal,
                curve: AppMotion.curve,
                alignment: Alignment.topCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Buscar ruta',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (hasAnyInput)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: colorScheme.onSurfaceVariant,
                            ),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              bloc.add(const SearchCleared());
                            },
                            child: const Text('Limpiar'),
                          ),
                        const SizedBox(width: 2),
                        SizedBox(
                          width: 34,
                          height: 34,
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            tooltip: 'Cerrar buscador',
                            style: IconButton.styleFrom(
                              backgroundColor: colorScheme.surfaceContainerLow,
                              shape: const CircleBorder(),
                            ),
                            onPressed: widget.onClose,
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _OriginDestinationConnector(
                          originColor: semantics.originPin,
                          destinationColor: semantics.destinationPin,
                          lineColor: colorScheme.outline,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _CompactSearchField(
                                controller: _originController,
                                label: 'Origen',
                                hint: 'Parada o punto de partida',
                                isPickActive:
                                    state.mapPickMode == MapPickMode.origin,
                                activeColor: semantics.originPin,
                                onChanged: (value) => bloc.add(
                                  SearchQueryChanged(
                                    query: value,
                                    target: SearchTarget.origin,
                                  ),
                                ),
                                onClear: () => bloc.add(
                                  const SearchFieldCleared(SearchTarget.origin),
                                ),
                                onPickOnMap: () {
                                  HapticFeedback.selectionClick();
                                  bloc.add(
                                    const SearchMapPickModeChanged(
                                      MapPickMode.origin,
                                    ),
                                  );
                                  widget.onClose();
                                },
                              ),
                              const SizedBox(height: 8),
                              _CompactSearchField(
                                controller: _destinationController,
                                label: 'Destino',
                                hint: '¿A dónde vas?',
                                isPickActive: state.mapPickMode ==
                                    MapPickMode.destination,
                                activeColor: semantics.destinationPin,
                                onChanged: (value) => bloc.add(
                                  SearchQueryChanged(
                                    query: value,
                                    target: SearchTarget.destination,
                                  ),
                                ),
                                onClear: () => bloc.add(
                                  const SearchFieldCleared(
                                    SearchTarget.destination,
                                  ),
                                ),
                                onPickOnMap: () {
                                  HapticFeedback.selectionClick();
                                  bloc.add(
                                    const SearchMapPickModeChanged(
                                      MapPickMode.destination,
                                    ),
                                  );
                                  widget.onClose();
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Intercambiar origen y destino',
                          child: InkWell(
                            borderRadius: AppRadii.allPill,
                            onTap: () => _handleSwap(bloc),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerLow,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colorScheme.outlineVariant,
                                ),
                              ),
                              child: AnimatedRotation(
                                turns: _swapTurns,
                                duration: AppMotion.normal,
                                curve: AppMotion.curve,
                                child: Icon(
                                  Icons.swap_vert_rounded,
                                  size: 20,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (state.activeTarget != null) ...[
                      const SizedBox(height: 10),
                      _PlaceSuggestionsSection(state: state),
                    ],
                    if (state.hasBothPoints) ...[
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 10),
                      _RouteSuggestionsSection(
                        state: state,
                        onSelect: widget.onSuggestionSelected,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _OriginDestinationConnector extends StatelessWidget {
  const _OriginDestinationConnector({
    required this.originColor,
    required this.destinationColor,
    required this.lineColor,
  });

  final Color originColor;
  final Color destinationColor;
  final Color lineColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 14,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: originColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < 4; i++) ...[
            Container(
              width: 2,
              height: 4,
              decoration: BoxDecoration(
                color: lineColor.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
            if (i < 3) const SizedBox(height: 3),
          ],
          const SizedBox(height: 4),
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: destinationColor,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSearchField extends StatelessWidget {
  const _CompactSearchField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.isPickActive,
    required this.activeColor,
    required this.onChanged,
    required this.onClear,
    required this.onPickOnMap,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final bool isPickActive;
  final Color activeColor;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onPickOnMap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
          ),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (controller.text.isNotEmpty)
              IconButton(
                tooltip: 'Borrar $label',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: onClear,
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            Tooltip(
              message: 'Elegir $label en el mapa',
              child: InkWell(
                borderRadius: AppRadii.allXs,
                onTap: onPickOnMap,
                child: Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isPickActive
                        ? activeColor.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: AppRadii.allXs,
                  ),
                  child: Icon(
                    Icons.pin_drop_outlined,
                    size: 17,
                    color: isPickActive
                        ? activeColor
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceSuggestionsSection extends StatelessWidget {
  const _PlaceSuggestionsSection({required this.state});

  final RouteSearchState state;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final target = state.activeTarget;
    if (target == null) return const SizedBox.shrink();

    switch (state.placeStatus) {
      case PlaceSearchStatus.idle:
        return const SizedBox.shrink();
      case PlaceSearchStatus.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              SkeletonBox(height: 38, width: double.infinity),
              SizedBox(height: 6),
              SkeletonBox(height: 38, width: double.infinity),
            ],
          ),
        );
      case PlaceSearchStatus.error:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            state.placeErrorMessage ?? 'Error al buscar lugares.',
            style: TextStyle(
              color: colorScheme.error,
              fontSize: 12,
            ),
          ),
        );
      case PlaceSearchStatus.loaded:
        if (state.placeResults.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Sin coincidencias para esa búsqueda.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          );
        }
        return Column(
          children: state.placeResults
              .map(
                (place) => Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: AppRadii.allSm,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      FocusScope.of(context).unfocus();
                      context.read<RouteSearchBloc>().add(
                            SearchPlaceSelected(place: place, target: target),
                          );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerLow,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              place.source == 'stop'
                                  ? Icons.departure_board_rounded
                                  : Icons.place_outlined,
                              size: 16,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  place.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w500),
                                ),
                                Text(
                                  place.source == 'stop'
                                      ? 'Parada'
                                      : place.category,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
              .toList(growable: false),
        );
    }
  }
}

class _RouteSuggestionsSection extends StatelessWidget {
  const _RouteSuggestionsSection({
    required this.state,
    required this.onSelect,
  });

  final RouteSearchState state;
  final ValueChanged<RouteSuggestion> onSelect;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    switch (state.routeStatus) {
      case RouteSearchStatus.idle:
        return const SizedBox.shrink();
      case RouteSearchStatus.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              SkeletonBox(height: 52, width: double.infinity),
              SizedBox(height: 8),
              SkeletonBox(height: 52, width: double.infinity),
            ],
          ),
        );
      case RouteSearchStatus.error:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            state.routeErrorMessage ?? 'No se pudieron buscar rutas.',
            style: TextStyle(color: colorScheme.error, fontSize: 12),
          ),
        );
      case RouteSearchStatus.loaded:
        if (state.suggestions.isEmpty && state.transfers.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No encontramos rutas directas ni con transbordo cerca de ambos puntos (600 m).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.suggestions.isNotEmpty) ...[
              Text(
                'Rutas sugeridas (${state.suggestions.length})',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 8),
              for (final suggestion in state.suggestions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _SuggestionTile(
                    suggestion: suggestion,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onSelect(suggestion);
                    },
                  ),
                ),
            ],
            if (state.transfers.isNotEmpty) ...[
              if (state.suggestions.isNotEmpty) const SizedBox(height: 8),
              Text(
                'Con 1 transbordo (${state.transfers.length})',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 8),
              for (final transfer in state.transfers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _TransferSuggestionCard(
                    transfer: transfer,
                    onSelectLeg: (leg) {
                      HapticFeedback.selectionClick();
                      onSelect(leg);
                    },
                  ),
                ),
            ],
          ],
        );
    }
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.suggestion,
    required this.onTap,
  });

  final RouteSuggestion suggestion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final dirColor = RouteColorUtils.adaptiveForDirection(
      suggestion.colorHex,
      suggestion.direction,
      theme.brightness,
    );
    final badgeInk = RouteColorUtils.contrastForeground(dirColor);

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: AppRadii.allSm,
      child: InkWell(
        borderRadius: AppRadii.allSm,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: AppRadii.allSm,
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Row(
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 40),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: dirColor,
                  borderRadius: AppRadii.allXs,
                ),
                child: Text(
                  suggestion.routeCode,
                  style: TextStyle(
                    color: badgeInk,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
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
                      '${suggestion.direction.displayLabel}: ${suggestion.label.isNotEmpty ? suggestion.label : suggestion.routeName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          Icons.directions_walk_rounded,
                          size: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '${suggestion.totalWalkMeters.round()} m '
                            '(${suggestion.originWalkMeters.round()} m + '
                            '${suggestion.destinationWalkMeters.round()} m)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TransferSuggestionCard extends StatelessWidget {
  const _TransferSuggestionCard({
    required this.transfer,
    required this.onSelectLeg,
  });

  final RouteTransferSuggestion transfer;
  final ValueChanged<RouteSuggestion> onSelectLeg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final firstColor = RouteColorUtils.adaptiveForDirection(
      transfer.firstLeg.colorHex,
      transfer.firstLeg.direction,
      theme.brightness,
    );
    final secondColor = RouteColorUtils.adaptiveForDirection(
      transfer.secondLeg.colorHex,
      transfer.secondLeg.direction,
      theme.brightness,
    );

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: AppRadii.allSm,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: AppRadii.allPill,
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.transfer_within_a_station_rounded,
                        size: 13,
                        color: colorScheme.onSurface,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'Transbordo en ${transfer.transferPointName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${transfer.totalWalkMeters.round()} m',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _LegChip(
                leg: transfer.firstLeg,
                color: firstColor,
                stepLabel: '1°',
                onTap: () => onSelectLeg(transfer.firstLeg),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
              _LegChip(
                leg: transfer.secondLeg,
                color: secondColor,
                stepLabel: '2°',
                onTap: () => onSelectLeg(transfer.secondLeg),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Caminata: ${transfer.originWalkMeters.round()} m + '
            '${transfer.transferWalkMeters.round()} m transbordo + '
            '${transfer.destinationWalkMeters.round()} m destino',
            style: theme.textTheme.labelSmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegChip extends StatelessWidget {
  const _LegChip({
    required this.leg,
    required this.color,
    required this.stepLabel,
    required this.onTap,
  });

  final RouteSuggestion leg;
  final Color color;
  final String stepLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = RouteColorUtils.contrastForeground(color);
    return Material(
      color: color,
      borderRadius: AppRadii.allXs,
      child: InkWell(
        borderRadius: AppRadii.allXs,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$stepLabel ${leg.routeCode}',
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              Text(
                leg.direction.displayLabel,
                style: TextStyle(
                  color: fg.withValues(alpha: 0.9),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
