import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/location/location_service.dart';
import '../../domain/repositories/telemetry_repository.dart';
import 'trip_tracking_state.dart';

export 'trip_tracking_state.dart';

sealed class TripTrackingEvent extends Equatable {
  const TripTrackingEvent();

  @override
  List<Object?> get props => const [];
}

final class TripStartRequested extends TripTrackingEvent {
  const TripStartRequested(this.variantId);

  final int variantId;

  @override
  List<Object?> get props => [variantId];
}

final class TripStopRequested extends TripTrackingEvent {
  const TripStopRequested();
}

final class TripResetRequested extends TripTrackingEvent {
  const TripResetRequested();
}

final class _TripLocationUpdated extends TripTrackingEvent {
  const _TripLocationUpdated(this.point);

  final LocationPoint point;

  @override
  List<Object?> get props => [point];
}

final class _TripLocationFailed extends TripTrackingEvent {
  const _TripLocationFailed(this.message);

  final String message;

  @override
  List<Object?> get props => [message];
}

/// Finite state machine managing anonymous, ephemeral trip telemetry.
///
/// The session UUID v4 exists solely in memory while [TripActive] and is
/// discarded immediately when stopped or paused off-route.
class TripTrackingBloc extends Bloc<TripTrackingEvent, TripTrackingState> {
  TripTrackingBloc({
    required this._locationService,
    required this._telemetryRepository,
    this.minPingInterval = const Duration(seconds: 10),
    String Function()? sessionIdGenerator,
    DateTime Function()? clock,
  })  : _sessionIdGenerator = sessionIdGenerator ?? _defaultSessionIdGenerator,
        _clock = clock ?? DateTime.now,
        super(const TripIdle()) {
    on<TripStartRequested>(_onStartRequested);
    on<_TripLocationUpdated>(_onLocationUpdated);
    on<_TripLocationFailed>(_onLocationFailed);
    on<TripStopRequested>(_onStopRequested);
    on<TripResetRequested>(_onResetRequested);
  }

  static String _defaultSessionIdGenerator() => const Uuid().v4();

  final LocationService _locationService;
  final TelemetryRepository _telemetryRepository;
  final Duration minPingInterval;
  final String Function() _sessionIdGenerator;
  final DateTime Function() _clock;

  StreamSubscription<LocationPoint>? _positionSubscription;
  DateTime? _lastPingSentAt;

  Future<void> _onStartRequested(
    TripStartRequested event,
    Emitter<TripTrackingState> emit,
  ) async {
    await _cancelPositionSubscription();
    _lastPingSentAt = null;

    emit(const TripRequestingPermission());

    final permission = await _locationService.requestPermission();
    if (isClosed) return;

    if (permission != LocationPermissionStatus.granted) {
      final (String message, bool permanentlyDenied) = switch (permission) {
        LocationPermissionStatus.permanentlyDenied => (
            'Permiso de ubicación bloqueado. Actívalo en ajustes para compartir tu viaje.',
            true,
          ),
        LocationPermissionStatus.serviceDisabled => (
            'Activa el GPS del dispositivo para compartir tu viaje.',
            false,
          ),
        LocationPermissionStatus.denied => (
            'Necesitamos permiso de ubicación para compartir tu viaje anónimo.',
            false,
          ),
        LocationPermissionStatus.granted => ('', false),
      };
      emit(
        TripError(
          message: message,
          isPermanentlyDenied: permanentlyDenied,
        ),
      );
      return;
    }

    final sessionId = _sessionIdGenerator();
    emit(
      TripActive(
        sessionId: sessionId,
        variantId: event.variantId,
        pingsSent: 0,
      ),
    );

    _positionSubscription =
        _locationService.positionStream(distanceFilterMeters: 15).listen(
      (point) {
        if (!isClosed) {
          add(_TripLocationUpdated(point));
        }
      },
      onError: (Object error) {
        if (!isClosed) {
          add(
            _TripLocationFailed(
              error is Failure
                  ? error.message
                  : 'No se pudo obtener tu ubicación actual.',
            ),
          );
        }
      },
    );
  }

  Future<void> _onLocationUpdated(
    _TripLocationUpdated event,
    Emitter<TripTrackingState> emit,
  ) async {
    final current = state;
    if (current is! TripActive) return;

    final now = _clock();
    final lastSent = _lastPingSentAt;
    if (lastSent != null && now.difference(lastSent) < minPingInterval) {
      return;
    }

    _lastPingSentAt = now;
    emit(current.copyWith(isSending: true));

    final result = await _telemetryRepository.sendPing(
      sessionId: current.sessionId,
      variantId: current.variantId,
      lat: event.point.lat,
      lng: event.point.lng,
      speed: event.point.speedMps ?? 0,
      heading: event.point.headingDegrees ?? 0,
      timestamp: event.point.timestamp,
    );

    if (isClosed) return;
    final latest = state;
    if (latest is! TripActive || latest.sessionId != current.sessionId) {
      return;
    }

    if (result.isSuccess) {
      emit(
        latest.copyWith(
          lastPingAt: now,
          pingsSent: latest.pingsSent + 1,
          isSending: false,
          rateLimited: false,
        ),
      );
      return;
    }

    final failure = result.failureOrNull!;
    switch (failure) {
      case OffRouteFailure(:final distanceMeters):
        await _cancelPositionSubscription();
        _lastPingSentAt = null;
        emit(
          TripPausedOffRoute(
            variantId: latest.variantId,
            distanceMeters: distanceMeters,
          ),
        );
      case RateLimitFailure():
        emit(
          latest.copyWith(
            isSending: false,
            rateLimited: true,
          ),
        );
      default:
        emit(
          latest.copyWith(
            isSending: false,
            rateLimited: false,
          ),
        );
    }
  }

  Future<void> _onLocationFailed(
    _TripLocationFailed event,
    Emitter<TripTrackingState> emit,
  ) async {
    await _cancelPositionSubscription();
    _lastPingSentAt = null;
    emit(TripError(message: event.message));
  }

  Future<void> _onStopRequested(
    TripStopRequested event,
    Emitter<TripTrackingState> emit,
  ) async {
    final current = state;
    final activeSessionId = current is TripActive ? current.sessionId : null;

    await _cancelPositionSubscription();
    _lastPingSentAt = null;

    if (activeSessionId != null) {
      // Best-effort cleanup; ignore network errors so stopping always succeeds.
      await _telemetryRepository.stopSession(activeSessionId);
    }

    if (isClosed) return;
    emit(const TripStopped());
  }

  Future<void> _onResetRequested(
    TripResetRequested event,
    Emitter<TripTrackingState> emit,
  ) async {
    await _cancelPositionSubscription();
    _lastPingSentAt = null;
    emit(const TripIdle());
  }

  Future<void> _cancelPositionSubscription() async {
    final sub = _positionSubscription;
    _positionSubscription = null;
    await sub?.cancel();
  }

  @override
  Future<void> close() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    return super.close();
  }
}
