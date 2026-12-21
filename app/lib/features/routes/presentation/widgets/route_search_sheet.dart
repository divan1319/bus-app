import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/route_suggestion.dart';
import '../../domain/entities/route_transfer_suggestion.dart';
import '../../domain/entities/route_variant.dart';
import '../bloc/route_search_bloc.dart';
import '../utils/route_color_utils.dart';

/// Dual-input origin/destination search card with debounced autocomplete,
/// swap button, map-pick triggers, and ranked direct route suggestions.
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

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
        return Material(
          color: colorScheme.surface,
          elevation: 6,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'Buscar ruta',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      if (state.origin != null ||
                          state.destination != null ||
                          state.originQuery.isNotEmpty ||
                          state.destinationQuery.isNotEmpty)
                        TextButton(
                          onPressed: () => bloc.add(const SearchCleared()),
                          child: const Text('Limpiar'),
                        ),
                      IconButton(
                        tooltip: 'Cerrar buscador',
                        onPressed: widget.onClose,
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _SearchField(
                              controller: _originController,
                              label: 'Origen',
                              hint: 'Parada o lugar de salida',
                              icon: Icons.trip_origin,
                              iconColor: const Color(0xFF0F766E),
                              isPickActive:
                                  state.mapPickMode == MapPickMode.origin,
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
                                bloc.add(
                                  const SearchMapPickModeChanged(
                                    MapPickMode.origin,
                                  ),
                                );
                                widget.onClose();
                              },
                            ),
                            const SizedBox(height: 8),
                            _SearchField(
                              controller: _destinationController,
                              label: 'Destino',
                              hint: '¿A dónde vas?',
                              icon: Icons.location_on_rounded,
                              iconColor: const Color(0xFFDC2626),
                              isPickActive:
                                  state.mapPickMode == MapPickMode.destination,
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
                      const SizedBox(width: 4),
                      Padding(
                        padding: const EdgeInsets.only(top: 26),
                        child: IconButton.outlined(
                          tooltip: 'Intercambiar origen y destino',
                          onPressed: () => bloc.add(
                            const SearchOriginDestinationSwapped(),
                          ),
                          icon: const Icon(Icons.swap_vert_rounded),
                        ),
                      ),
                    ],
                  ),
                  if (state.activeTarget != null) ...[
                    const SizedBox(height: 8),
                    _PlaceSuggestionsSection(state: state),
                  ],
                  if (state.hasBothPoints) ...[
                    const SizedBox(height: 10),
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    _RouteSuggestionsSection(
                      state: state,
                      onSelect: widget.onSuggestionSelected,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    required this.iconColor,
    required this.isPickActive,
    required this.onChanged,
    required this.onClear,
    required this.onPickOnMap,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final Color iconColor;
  final bool isPickActive;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onPickOnMap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            isDense: true,
            prefixIcon: Icon(icon, color: iconColor, size: 20),
            suffixIcon: controller.text.isNotEmpty
                ? IconButton(
                    tooltip: 'Borrar $label',
                    onPressed: onClear,
                    icon: const Icon(Icons.clear_rounded, size: 18),
                  )
                : null,
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              visualDensity: VisualDensity.compact,
              foregroundColor: isPickActive
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            onPressed: onPickOnMap,
            icon: const Icon(Icons.touch_app_rounded, size: 14),
            label: const Text(
              'Elegir en el mapa',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ),
      ],
    );
  }
}

class _PlaceSuggestionsSection extends StatelessWidget {
  const _PlaceSuggestionsSection({required this.state});

  final RouteSearchState state;

  @override
  Widget build(BuildContext context) {
    final target = state.activeTarget;
    if (target == null) return const SizedBox.shrink();

    switch (state.placeStatus) {
      case PlaceSearchStatus.idle:
        return const SizedBox.shrink();
      case PlaceSearchStatus.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Center(child: LinearProgressIndicator()),
        );
      case PlaceSearchStatus.error:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            state.placeErrorMessage ?? 'Error al buscar lugares.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 12,
            ),
          ),
        );
      case PlaceSearchStatus.loaded:
        if (state.placeResults.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Sin coincidencias para esa búsqueda.',
              style: TextStyle(fontSize: 12),
            ),
          );
        }
        return Column(
          children: state.placeResults
              .map(
                (place) => ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    place.source == 'stop'
                        ? Icons.departure_board_rounded
                        : Icons.place_rounded,
                    size: 18,
                  ),
                  title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    place.source == 'stop' ? 'Parada' : place.category,
                    style: const TextStyle(fontSize: 11),
                  ),
                  onTap: () => context.read<RouteSearchBloc>().add(
                        SearchPlaceSelected(place: place, target: target),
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
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(child: CircularProgressIndicator()),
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
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No encontramos rutas directas ni con transbordo cerca de ambos puntos (600 m).',
              style: TextStyle(fontSize: 12),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.suggestions.isNotEmpty) ...[
              Text(
                'Rutas sugeridas (${state.suggestions.length})',
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              for (final suggestion in state.suggestions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _SuggestionTile(
                    suggestion: suggestion,
                    onTap: () => onSelect(suggestion),
                  ),
                ),
            ],
            if (state.transfers.isNotEmpty) ...[
              if (state.suggestions.isNotEmpty) const SizedBox(height: 6),
              Text(
                'Con 1 transbordo (${state.transfers.length})',
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              for (final transfer in state.transfers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _TransferSuggestionCard(
                    transfer: transfer,
                    onSelectLeg: onSelect,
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
    final colorScheme = Theme.of(context).colorScheme;
    final dirColor = RouteColorUtils.colorForDirection(
      suggestion.colorHex,
      suggestion.direction,
    );

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: dirColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  suggestion.routeCode,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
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
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      '${suggestion.totalWalkMeters.round()} m caminables '
                      '(${suggestion.originWalkMeters.round()} m + '
                      '${suggestion.destinationWalkMeters.round()} m)',
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                suggestion.direction == RouteDirection.inbound
                    ? Icons.arrow_back_rounded
                    : Icons.arrow_forward_rounded,
                size: 16,
                color: dirColor,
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
    final colorScheme = Theme.of(context).colorScheme;
    final firstColor = RouteColorUtils.colorForDirection(
      transfer.firstLeg.colorHex,
      transfer.firstLeg.direction,
    );
    final secondColor = RouteColorUtils.colorForDirection(
      transfer.secondLeg.colorHex,
      transfer.secondLeg.direction,
    );

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.transfer_within_a_station_rounded,
                      size: 13,
                      color: colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '1 transbordo en ${transfer.transferPointName}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                '${transfer.totalWalkMeters.round()} m',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurfaceVariant,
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
          const SizedBox(height: 4),
          Text(
            'Caminata: ${transfer.originWalkMeters.round()} m + '
            '${transfer.transferWalkMeters.round()} m transbordo + '
            '${transfer.destinationWalkMeters.round()} m destino',
            style: TextStyle(
              fontSize: 11,
              color: colorScheme.onSurfaceVariant,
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
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$stepLabel ${leg.routeCode}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                leg.direction.displayLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
