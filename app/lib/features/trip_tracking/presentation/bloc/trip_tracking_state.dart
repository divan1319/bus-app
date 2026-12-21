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
    this.variantLabel,
    this.lastPingAt,
    this.isSending = false,
    this.rateLimited = false,
    this.isReconnecting = false,
    this.reconnectAttempt = 0,
    this.backgroundActive = false,
  });

  final String sessionId;
  final int variantId;
  final String? variantLabel;
  final DateTime? lastPingAt;
  final int pingsSent;
  final bool isSending;
  final bool rateLimited;
  final bool isReconnecting;
  final int reconnectAttempt;
  final bool backgroundActive;

  TripActive copyWith({
    String? variantLabel,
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
      variantLabel: variantLabel ?? this.variantLabel,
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
        variantLabel,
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
    this.variantLabel,
  });

  final int variantId;
  final double distanceMeters;
  final String? variantLabel;

  @override
  List<Object?> get props => [variantId, distanceMeters, variantLabel];
}

final class TripPausedImmobile extends TripTrackingState {
  const TripPausedImmobile({
    required this.variantId,
    required this.stationarySeconds,
    this.variantLabel,
  });

  final int variantId;
  final int stationarySeconds;
  final String? variantLabel;

  @override
  List<Object?> get props => [variantId, stationarySeconds, variantLabel];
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
