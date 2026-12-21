import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/location/location_service.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/minimal_widgets.dart';
import '../../../routes/presentation/utils/route_color_utils.dart';
import '../bloc/trip_tracking_bloc.dart';

/// Minimalist control card for anonymous trip sharing on the selected route variant.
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
    final semantics = AppTheme.semanticsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return BlocBuilder<TripTrackingBloc, TripTrackingState>(
      builder: (context, state) {
        final bloc = context.read<TripTrackingBloc>();
        final isActive = state is TripActive;

        final containerColor = isActive
            ? Color.alphaBlend(
                semantics.liveContainer.withValues(alpha: isDark ? 0.42 : 0.35),
                colorScheme.surfaceContainerLow,
              )
            : colorScheme.surfaceContainerLow;

        final borderColor = isActive
            ? semantics.live.withValues(alpha: 0.45)
            : colorScheme.outlineVariant;

        return AnimatedContainer(
          duration: AppMotion.normal,
          curve: AppMotion.curve,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: containerColor,
            borderRadius: AppRadii.allMd,
            border: Border.all(color: borderColor, width: 1),
          ),
          child: AnimatedSize(
            duration: AppMotion.normal,
            curve: AppMotion.curve,
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AnimatedSwitcher(
                  duration: AppMotion.fast,
                  switchInCurve: AppMotion.curve,
                  switchOutCurve: Curves.easeIn,
                  child: KeyedSubtree(
                    key: ValueKey<Type>(state.runtimeType),
                    child: switch (state) {
                      TripActive() => _buildActive(context, bloc, state),
                      TripRequestingPermission() => _buildRequesting(context),
                      TripPausedOffRoute() => _buildOffRoute(context, bloc, state),
                      TripPausedImmobile() => _buildImmobile(context, bloc, state),
                      TripError() => _buildError(context, bloc, state),
                      TripIdle() || TripStopped() => _buildIdle(context, bloc),
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.shield_outlined,
                        size: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        privacyNotice,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              height: 1.3,
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildIdle(BuildContext context, TripTrackingBloc bloc) {
    final canStart = selectedVariantId != null;
    return FilledButton.icon(
      onPressed: canStart
          ? () {
              HapticFeedback.mediumImpact();
              bloc.add(
                TripStartRequested(
                  selectedVariantId!,
                  variantLabel: selectedVariantLabel,
                ),
              );
            }
          : null,
      icon: const Icon(Icons.sensors_rounded, size: 18),
      label: Text(
        canStart
            ? 'Iniciar viaje (anónimo)'
            : 'Selecciona una ruta para viajar',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildRequesting(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Solicitando permiso de ubicación…',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActive(
    BuildContext context,
    TripTrackingBloc bloc,
    TripActive state,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = AppTheme.semanticsOf(context);
    final statusText = state.rateLimited
        ? 'Enviando con calma (límite de frecuencia)'
        : state.isSending
            ? 'Enviando ubicación…'
            : 'En vivo · ${state.pingsSent} ${state.pingsSent == 1 ? 'reporte' : 'reportes'}';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        PulsingDot(
          color: state.isReconnecting ? semantics.warning : semantics.live,
          size: 8,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                state.variantLabel ??
                    selectedVariantLabel ??
                    'Viaje anónimo activo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                statusText,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              if (state.backgroundActive) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_clock_outlined,
                      size: 11,
                      color: semantics.live,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Activo con pantalla bloqueada',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: semantics.live,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (state.isReconnecting)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: semantics.warningContainer,
                      borderRadius: AppRadii.allPill,
                      border: Border.all(
                        color: semantics.warningBorder.withValues(alpha: 0.65),
                      ),
                    ),
                    child: Text(
                      'Sin red · reintentando (#${state.reconnectAttempt})',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: semantics.onWarningContainer,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: semantics.danger,
            foregroundColor: RouteColorUtils.contrastForeground(semantics.danger),
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.allPill),
          ),
          onPressed: () {
            HapticFeedback.mediumImpact();
            bloc.add(const TripStopRequested());
          },
          icon: const Icon(Icons.stop_rounded, size: 17),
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
    final semantics = AppTheme.semanticsOf(context);
    return _SemanticAlertCard(
      backgroundColor: semantics.warningContainer,
      borderColor: semantics.warningBorder.withValues(alpha: 0.6),
      iconColor: semantics.warning,
      foregroundColor: semantics.onWarningContainer,
      icon: Icons.alt_route_rounded,
      title: 'Viaje pausado: fuera de ruta',
      message:
          'Te alejaste ${_formatDistance(state.distanceMeters)} del recorrido. Tu sesión anónima se detuvo.',
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: semantics.onWarningContainer,
            visualDensity: VisualDensity.compact,
          ),
          onPressed: () => bloc.add(const TripResetRequested()),
          child: const Text('Cerrar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.allPill),
          ),
          onPressed: () {
            HapticFeedback.mediumImpact();
            bloc.add(
              TripStartRequested(
                state.variantId,
                variantLabel: state.variantLabel ?? selectedVariantLabel,
              ),
            );
          },
          child: const Text('Reintentar'),
        ),
      ],
    );
  }

  Widget _buildImmobile(
    BuildContext context,
    TripTrackingBloc bloc,
    TripPausedImmobile state,
  ) {
    final semantics = AppTheme.semanticsOf(context);
    return _SemanticAlertCard(
      backgroundColor: semantics.warningContainer,
      borderColor: semantics.warningBorder.withValues(alpha: 0.6),
      iconColor: semantics.warning,
      foregroundColor: semantics.onWarningContainer,
      icon: Icons.pause_circle_outline_rounded,
      title: 'Viaje pausado por inmovilidad',
      message:
          'No detectamos movimiento durante ${state.stationarySeconds} s. Tu sesión anónima se detuvo.',
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: semantics.onWarningContainer,
            visualDensity: VisualDensity.compact,
          ),
          onPressed: () => bloc.add(const TripResetRequested()),
          child: const Text('Cerrar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.allPill),
          ),
          onPressed: () {
            HapticFeedback.mediumImpact();
            bloc.add(
              TripStartRequested(
                state.variantId,
                variantLabel: state.variantLabel ?? selectedVariantLabel,
              ),
            );
          },
          child: const Text('Reanudar'),
        ),
      ],
    );
  }

  Widget _buildError(
    BuildContext context,
    TripTrackingBloc bloc,
    TripError state,
  ) {
    final semantics = AppTheme.semanticsOf(context);
    return _SemanticAlertCard(
      backgroundColor: semantics.dangerContainer,
      borderColor: semantics.danger.withValues(alpha: 0.45),
      iconColor: semantics.danger,
      foregroundColor: semantics.onDangerContainer,
      icon: Icons.error_outline_rounded,
      title: 'No se pudo compartir el viaje',
      message: state.message,
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: semantics.onDangerContainer,
            visualDensity: VisualDensity.compact,
          ),
          onPressed: () => bloc.add(const TripResetRequested()),
          child: const Text('Cerrar'),
        ),
        if (state.isPermanentlyDenied && locationService != null)
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: semantics.onDangerContainer,
              side: BorderSide(color: semantics.danger.withValues(alpha: 0.5)),
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.allPill),
            ),
            onPressed: () => locationService!.openAppSettings(),
            child: const Text('Abrir ajustes'),
          ),
        if (!state.isPermanentlyDenied && selectedVariantId != null)
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.allPill),
            ),
            onPressed: () {
              HapticFeedback.mediumImpact();
              bloc.add(
                TripStartRequested(
                  selectedVariantId!,
                  variantLabel: selectedVariantLabel,
                ),
              );
            },
            child: const Text('Reintentar'),
          ),
      ],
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

class _SemanticAlertCard extends StatelessWidget {
  const _SemanticAlertCard({
    required this.backgroundColor,
    required this.borderColor,
    required this.iconColor,
    required this.foregroundColor,
    required this.icon,
    required this.title,
    required this.message,
    required this.actions,
  });

  final Color backgroundColor;
  final Color borderColor;
  final Color iconColor;
  final Color foregroundColor;
  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: AppRadii.allSm,
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, color: iconColor, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: foregroundColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: foregroundColor.withValues(alpha: 0.9),
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actions,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
