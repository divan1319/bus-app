import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/network/backoff_policy.dart';
import '../../domain/repositories/telemetry_repository.dart';
import '../../domain/services/background_tracking_service.dart';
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

final class _TripRetryPingRequested extends TripTrackingEvent {
  const _TripRetryPingRequested(this.point);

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
/// discarded immediately when stopped, paused off-route, or paused due to
/// prolonged immobility.
class TripTrackingBloc extends Bloc<TripTrackingEvent, TripTrackingState> {
  TripTrackingBloc({
    required this._locationService,
    required this._telemetryRepository,
    BackgroundTrackingService? backgroundTrackingService,
    BackoffPolicy? backoffPolicy,
    this.apiBaseUrl = '',
    this.minPingInterval = const Duration(seconds: 10),
    this.heartbeatInterval = const Duration(seconds: 15),
    String Function()? sessionIdGenerator,
    DateTime Function()? clock,
  })  : _backgroundTrackingService =
            backgroundTrackingService ?? NoOpBackgroundTrackingService(),
        _backoffPolicy = backoffPolicy ?? BackoffPolicy(),
        _sessionIdGenerator = sessionIdGenerator ?? _defaultSessionIdGenerator,
        _clock = clock ?? DateTime.now,
        super(const TripIdle()) {
    on<TripStartRequested>(_onStartRequested);
    on<_TripLocationUpdated>(_onLocationUpdated);
    on<_TripRetryPingRequested>(_onRetryPingRequested);
    on<_TripLocationFailed>(_onLocationFailed);
    on<TripStopRequested>(_onStopRequested);
    on<TripResetRequested>(_onResetRequested);
  }

  static String _defaultSessionIdGenerator() => const Uuid().v4();

  final LocationService _locationService;
  final TelemetryRepository _telemetryRepository;
  final BackgroundTrackingService _backgroundTrackingService;
  final BackoffPolicy _backoffPolicy;
  final String apiBaseUrl;
  final Duration minPingInterval;
  final Duration heartbeatInterval;
  final String Function() _sessionIdGenerator;
  final DateTime Function() _clock;

  StreamSubscription<LocationPoint>? _positionSubscription;
  Timer? _retryTimer;
  Timer? _heartbeatTimer;
  LocationPoint? _pendingRetryPoint;
  DateTime? _lastPingSentAt;
  bool _isFetchingPosition = false;

  Future<void> _onStartRequested(
    TripStartRequested event,
    Emitter<TripTrackingState> emit,
  ) async {
    await _stopResources();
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
    var backgroundActive = false;
    try {
      backgroundActive = await _backgroundTrackingService.startTracking(
        sessionId: sessionId,
        variantId: event.variantId,
        apiBaseUrl: apiBaseUrl,
      );
    } on Object {
      backgroundActive = false;
    }
    if (isClosed) {
      await _backgroundTrackingService.stopTracking();
      return;
    }

    emit(
      TripActive(
        sessionId: sessionId,
        variantId: event.variantId,
        pingsSent: 0,
        backgroundActive: backgroundActive,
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

    _startHeartbeatTimer(sessionId);
    // Fetch an immediate GPS fix so stationary users (or shared broadcast
    // streams that don't replay past events) send the first ping right away
    // and get validated against the route corridor.
    unawaited(_fetchCurrentPosition(sessionId));
  }

  void _startHeartbeatTimer(String sessionId) {
    _cancelHeartbeatTimer();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      if (isClosed) return;
      final current = state;
      if (current is! TripActive ||
          current.sessionId != sessionId ||
          current.isSending ||
          current.isReconnecting) {
        return;
      }
      final lastSent = _lastPingSentAt;
      if (lastSent != null && _clock().difference(lastSent) < minPingInterval) {
        return;
      }
      unawaited(_fetchCurrentPosition(sessionId));
    });
  }

  Future<void> _fetchCurrentPosition(String sessionId) async {
    if (_isFetchingPosition || isClosed) return;
    final current = state;
    if (current is! TripActive || current.sessionId != sessionId) return;

    _isFetchingPosition = true;
    try {
      final result = await _locationService.getCurrentPosition();
      if (isClosed) return;
      final latest = state;
      if (latest is! TripActive || latest.sessionId != sessionId) return;

      result.fold(
        onFailure: (failure) {
          if (failure is PermissionFailure) {
            add(_TripLocationFailed(failure.message));
          }
        },
        onSuccess: (point) {
          add(_TripLocationUpdated(point));
        },
      );
    } on Object {
      // Ignore transient location fetch failures; stream/heartbeat will retry.
    } finally {
      _isFetchingPosition = false;
    }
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

    await _sendPing(event.point, now, emit);
  }

  Future<void> _onRetryPingRequested(
    _TripRetryPingRequested event,
    Emitter<TripTrackingState> emit,
  ) async {
    final current = state;
    if (current is! TripActive) return;
    final point = _pendingRetryPoint ?? event.point;
    await _sendPing(point, _clock(), emit);
  }

  Future<void> _sendPing(
    LocationPoint point,
    DateTime now,
    Emitter<TripTrackingState> emit,
  ) async {
    final current = state;
    if (current is! TripActive) return;

    _lastPingSentAt = now;
    emit(current.copyWith(isSending: true));

    final result = await _telemetryRepository.sendPing(
      sessionId: current.sessionId,
      variantId: current.variantId,
      lat: point.lat,
      lng: point.lng,
      speed: point.speedMps ?? 0,
      heading: point.headingDegrees ?? 0,
      timestamp: point.timestamp,
    );

    if (isClosed) return;
    final latest = state;
    if (latest is! TripActive || latest.sessionId != current.sessionId) {
      return;
    }

    if (result.isSuccess) {
      _cancelRetryTimer();
      _pendingRetryPoint = null;
      final nextPingsSent = latest.pingsSent + 1;
      emit(
        latest.copyWith(
          lastPingAt: now,
          pingsSent: nextPingsSent,
          isSending: false,
          rateLimited: false,
          isReconnecting: false,
          reconnectAttempt: 0,
        ),
      );
      if (latest.backgroundActive) {
        final reportWord = nextPingsSent == 1 ? 'reporte' : 'reportes';
        unawaited(
          _backgroundTrackingService.updateNotification(
            title: 'Viaje anónimo activo',
            content: 'Viaje anónimo activo · $nextPingsSent $reportWord',
          ),
        );
      }
      return;
    }

    final failure = result.failureOrNull!;
    switch (failure) {
      case ImmobileFailure(:final stationarySeconds):
        await _stopResources();
        _lastPingSentAt = null;
        emit(
          TripPausedImmobile(
            variantId: latest.variantId,
            stationarySeconds: stationarySeconds,
          ),
        );
      case OffRouteFailure(:final distanceMeters):
        final shouldCleanupSession = latest.pingsSent > 0;
        await _stopResources();
        _lastPingSentAt = null;
        if (shouldCleanupSession) {
          unawaited(_telemetryRepository.stopSession(latest.sessionId));
        }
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
      case NetworkFailure():
        final nextAttempt = latest.reconnectAttempt + 1;
        _pendingRetryPoint = point;
        _scheduleRetry(point, nextAttempt);
        emit(
          latest.copyWith(
            isSending: false,
            rateLimited: false,
            isReconnecting: true,
            reconnectAttempt: nextAttempt,
          ),
        );
      case ValidationFailure(:final message):
      case ServerFailure(:final message, statusCode: 404):
        await _stopResources();
        _lastPingSentAt = null;
        emit(TripError(message: message));
      default:
        emit(
          latest.copyWith(
            isSending: false,
            rateLimited: false,
          ),
        );
    }
  }

  void _scheduleRetry(LocationPoint point, int attempt) {
    _cancelRetryTimer();
    final delay = _backoffPolicy.delayForAttempt(attempt);
    _retryTimer = Timer(delay, () {
      if (!isClosed) {
        add(_TripRetryPingRequested(point));
      }
    });
  }

  Future<void> _onLocationFailed(
    _TripLocationFailed event,
    Emitter<TripTrackingState> emit,
  ) async {
    await _stopResources();
    _lastPingSentAt = null;
    emit(TripError(message: event.message));
  }

  Future<void> _onStopRequested(
    TripStopRequested event,
    Emitter<TripTrackingState> emit,
  ) async {
    final current = state;
    final activeSessionId = current is TripActive ? current.sessionId : null;

    await _stopResources();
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
    await _stopResources();
    _lastPingSentAt = null;
    emit(const TripIdle());
  }

  void _cancelRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _cancelHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> _stopResources() async {
    _cancelRetryTimer();
    _cancelHeartbeatTimer();
    _pendingRetryPoint = null;
    _isFetchingPosition = false;
    final sub = _positionSubscription;
    _positionSubscription = null;
    await sub?.cancel();
    try {
      await _backgroundTrackingService.stopTracking();
    } on Object {
      // Ignore platform stop failures so teardown always finishes cleanly.
    }
  }

  @override
  Future<void> close() async {
    _cancelRetryTimer();
    _cancelHeartbeatTimer();
    _pendingRetryPoint = null;
    _isFetchingPosition = false;
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    try {
      await _backgroundTrackingService.stopTracking();
    } on Object {
      // Ignore platform stop failures so teardown always finishes cleanly.
    }
    return super.close();
  }
}
