import 'package:equatable/equatable.dart';

/// Base sealed failure hierarchy shared across data, domain, and UI layers.
sealed class Failure extends Equatable {
  const Failure({required this.message, this.code});

  final String message;
  final String? code;

  @override
  List<Object?> get props => [message, code];
}

final class NetworkFailure extends Failure {
  const NetworkFailure({
    super.message = 'No se pudo conectar con el servidor.',
    super.code = 'network_error',
  });
}

final class ServerFailure extends Failure {
  const ServerFailure({
    required super.message,
    super.code = 'server_error',
    this.statusCode,
  });

  final int? statusCode;

  @override
  List<Object?> get props => [message, code, statusCode];
}

final class OffRouteFailure extends Failure {
  const OffRouteFailure({
    required this.distanceMeters,
    super.message = 'Parece que te saliste del recorrido de la ruta.',
    super.code = 'off_route',
  });

  final double distanceMeters;

  @override
  List<Object?> get props => [message, code, distanceMeters];
}

final class ImmobileFailure extends Failure {
  const ImmobileFailure({
    required this.stationarySeconds,
    super.message = 'Sesión pausada por inmovilidad prolongada.',
    super.code = 'immobile',
  });

  final int stationarySeconds;

  @override
  List<Object?> get props => [message, code, stationarySeconds];
}

final class RateLimitFailure extends Failure {
  const RateLimitFailure({
    required this.retryAfterSeconds,
    super.message = 'Demasiadas solicitudes. Intenta de nuevo en unos segundos.',
    super.code = 'rate_limited',
  });

  final int retryAfterSeconds;

  @override
  List<Object?> get props => [message, code, retryAfterSeconds];
}

final class PermissionFailure extends Failure {
  const PermissionFailure({
    super.message = 'Se requiere permiso de ubicación para continuar.',
    super.code = 'permission_denied',
  });
}

final class ValidationFailure extends Failure {
  const ValidationFailure({
    required super.message,
    super.code = 'validation_error',
  });
}

final class UnknownFailure extends Failure {
  const UnknownFailure({
    super.message = 'Ocurrió un error inesperado.',
    super.code = 'unknown_error',
  });
}
