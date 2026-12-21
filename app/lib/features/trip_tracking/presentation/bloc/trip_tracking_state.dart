import 'package:equatable/equatable.dart';

/// Strict finite-state hierarchy for anonymous trip sharing.
sealed class TripTrackingState extends Equatable {
  const TripTrackingState();

  @override
  List<Object?> get props => const [];
}

final class TripIdle extends TripTrackingState {
  const TripIdle();
}

final class TripRequestingPermission extends TripTrackingState {
  const TripRequestingPermission();
}

final class TripActive extends TripTrackingState {
  const TripActive({
    required this.sessionId,
    required this.variantId,
    required this.pingsSent,
    this.lastPingAt,
    this.isSending = false,
    this.rateLimited = false,
    this.isReconnecting = false,
    this.reconnectAttempt = 0,
    this.backgroundActive = false,
  });

  final String sessionId;
  final int variantId;
  final DateTime? lastPingAt;
  final int pingsSent;
  final bool isSending;
  final bool rateLimited;
  final bool isReconnecting;
  final int reconnectAttempt;
  final bool backgroundActive;

  TripActive copyWith({
    DateTime? lastPingAt,
    int? pingsSent,
    bool? isSending,
    bool? rateLimited,
    bool? isReconnecting,
    int? reconnectAttempt,
    bool? backgroundActive,
  }) {
    return TripActive(
      sessionId: sessionId,
      variantId: variantId,
      lastPingAt: lastPingAt ?? this.lastPingAt,
      pingsSent: pingsSent ?? this.pingsSent,
      isSending: isSending ?? this.isSending,
      rateLimited: rateLimited ?? this.rateLimited,
      isReconnecting: isReconnecting ?? this.isReconnecting,
      reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
      backgroundActive: backgroundActive ?? this.backgroundActive,
    );
  }

  @override
  List<Object?> get props => [
        sessionId,
        variantId,
        lastPingAt,
        pingsSent,
        isSending,
        rateLimited,
        isReconnecting,
        reconnectAttempt,
        backgroundActive,
      ];
}

final class TripPausedOffRoute extends TripTrackingState {
  const TripPausedOffRoute({
    required this.variantId,
    required this.distanceMeters,
  });

  final int variantId;
  final double distanceMeters;

  @override
  List<Object?> get props => [variantId, distanceMeters];
}

final class TripPausedImmobile extends TripTrackingState {
  const TripPausedImmobile({
    required this.variantId,
    required this.stationarySeconds,
  });

  final int variantId;
  final int stationarySeconds;

  @override
  List<Object?> get props => [variantId, stationarySeconds];
}

final class TripStopped extends TripTrackingState {
  const TripStopped();
}

final class TripError extends TripTrackingState {
  const TripError({
    required this.message,
    this.isPermanentlyDenied = false,
  });

  final String message;
  final bool isPermanentlyDenied;

  @override
  List<Object?> get props => [message, isPermanentlyDenied];
}
