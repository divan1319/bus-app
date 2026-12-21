import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/location/location_service.dart';
import '../bloc/trip_tracking_bloc.dart';

/// Compact control bar for anonymous trip sharing on the selected route variant.
class TripTrackingBar extends StatelessWidget {
  const TripTrackingBar({
    super.key,
    required this.selectedVariantId,
    this.selectedVariantLabel,
    this.locationService,
  });

  final int? selectedVariantId;
  final String? selectedVariantLabel;
  final LocationService? locationService;

  static const String privacyNotice =
      'Sin cuenta ni historial: tu ubicación solo se comparte mientras viajas y se elimina al detener.';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocBuilder<TripTrackingBloc, TripTrackingState>(
      builder: (context, state) {
        final bloc = context.read<TripTrackingBloc>();

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              switch (state) {
                TripActive() => _buildActive(context, bloc, state),
                TripRequestingPermission() => _buildRequesting(context),
                TripPausedOffRoute() => _buildOffRoute(context, bloc, state),
                TripPausedImmobile() => _buildImmobile(context, bloc, state),
                TripError() => _buildError(context, bloc, state),
                TripIdle() || TripStopped() => _buildIdle(context, bloc, state),
              },
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.privacy_tip_outlined,
                    size: 14,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      privacyNotice,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildIdle(
    BuildContext context,
    TripTrackingBloc bloc,
    TripTrackingState state,
  ) {
    final canStart = selectedVariantId != null;
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: canStart
                ? () => bloc.add(TripStartRequested(selectedVariantId!))
                : null,
            icon: const Icon(Icons.my_location_rounded, size: 18),
            label: Text(
              canStart
                  ? 'Iniciar viaje (anónimo)'
                  : 'Selecciona una ruta para viajar',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRequesting(BuildContext context) {
    return const Row(
      children: [
        SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Solicitando permiso de ubicación…',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildActive(
    BuildContext context,
    TripTrackingBloc bloc,
    TripActive state,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final statusText = state.rateLimited
        ? 'Enviando con calma (límite de frecuencia)'
        : state.isSending
            ? 'Enviando ubicación…'
            : 'Compartiendo en vivo · ${state.pingsSent} ${state.pingsSent == 1 ? 'reporte' : 'reportes'}';

    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: state.isReconnecting
                ? const Color(0xFFF59E0B)
                : const Color(0xFF16A34A),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                selectedVariantLabel ?? 'Viaje anónimo activo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              Text(
                statusText,
                style: TextStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (state.backgroundActive)
                Text(
                  'Activo también con pantalla bloqueada',
                  style: TextStyle(
                    fontSize: 10,
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              if (state.isReconnecting)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFF59E0B)),
                    ),
                    child: Text(
                      'Sin red · reintentando (#${state.reconnectAttempt})',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          onPressed: () => bloc.add(const TripStopRequested()),
          icon: const Icon(Icons.stop_rounded, size: 18),
          label: const Text('Detener'),
        ),
      ],
    );
  }

  Widget _buildOffRoute(
    BuildContext context,
    TripTrackingBloc bloc,
    TripPausedOffRoute state,
  ) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFB45309),
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Viaje pausado: fuera de ruta',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFF78350F),
                  ),
                ),
                Text(
                  'Te alejaste ${_formatDistance(state.distanceMeters)} del recorrido. Tu sesión anónima se detuvo.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => bloc.add(const TripResetRequested()),
                      child: const Text('Cerrar'),
                    ),
                    FilledButton.tonal(
                      onPressed: () =>
                          bloc.add(TripStartRequested(state.variantId)),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImmobile(
    BuildContext context,
    TripTrackingBloc bloc,
    TripPausedImmobile state,
  ) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.pause_circle_outline_rounded,
            color: Color(0xFFB45309),
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Viaje pausado por inmovilidad',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFF78350F),
                  ),
                ),
                Text(
                  'No detectamos movimiento durante ${state.stationarySeconds} s. Tu sesión anónima se detuvo.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => bloc.add(const TripResetRequested()),
                      child: const Text('Cerrar'),
                    ),
                    FilledButton.tonal(
                      onPressed: () =>
                          bloc.add(TripStartRequested(state.variantId)),
                      child: const Text('Reanudar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(
    BuildContext context,
    TripTrackingBloc bloc,
    TripError state,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            color: colorScheme.onErrorContainer,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.message,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => bloc.add(const TripResetRequested()),
                      child: const Text('Cerrar'),
                    ),
                    if (state.isPermanentlyDenied && locationService != null)
                      TextButton(
                        onPressed: () => locationService!.openAppSettings(),
                        child: const Text('Abrir ajustes'),
                      ),
                    if (!state.isPermanentlyDenied && selectedVariantId != null)
                      TextButton(
                        onPressed: () => bloc
                            .add(TripStartRequested(selectedVariantId!)),
                        child: const Text('Reintentar'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatDistance(double meters) {
    if (meters >= 1000) {
      final km = meters / 1000;
      return '~${km.toStringAsFixed(1)} km';
    }
    return '~${meters.round()} m';
  }
}
