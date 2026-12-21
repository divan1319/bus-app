import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../error/failure.dart';
import '../error/result.dart';

/// HTTP client wrapper over [Dio] that maps backend error envelopes into typed
/// [Failure] values inside [Result].
class ApiClient {
  ApiClient({
    required AppConfig config,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: config.apiBaseUrl,
                connectTimeout: config.connectTimeout,
                receiveTimeout: config.receiveTimeout,
                headers: const {
                  'Accept': 'application/json',
                  'Content-Type': 'application/json',
                },
              ),
            );

  final Dio _dio;

  /// Exposes the underlying [Dio] instance for interceptors or testing.
  Dio get dio => _dio;

  Future<Result<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) decoder,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return Success(decoder(response.data));
    } on DioException catch (error) {
      return Err(mapDioException(error));
    } on Object catch (error) {
      return Err(UnknownFailure(message: error.toString()));
    }
  }

  Future<Result<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) decoder,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return Success(decoder(response.data));
    } on DioException catch (error) {
      return Err(mapDioException(error));
    } on Object catch (error) {
      return Err(UnknownFailure(message: error.toString()));
    }
  }

  Future<Result<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    T Function(dynamic data)? decoder,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.delete<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      if (decoder != null) {
        return Success(decoder(response.data));
      }
      return Success(response.data as T);
    } on DioException catch (error) {
      return Err(mapDioException(error));
    } on Object catch (error) {
      return Err(UnknownFailure(message: error.toString()));
    }
  }

  /// Maps a [DioException] using the backend error envelope:
  /// `{"error":{"code":"validation_error|not_found|rate_limited|off_route|internal_error","message":"..."}}`
  static Failure mapDioException(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
      case DioExceptionType.connectionError:
        return const NetworkFailure();
      case DioExceptionType.cancel:
        return const UnknownFailure(
          message: 'La solicitud fue cancelada.',
          code: 'cancelled',
        );
      case DioExceptionType.badCertificate:
        return const NetworkFailure(
          message: 'No se pudo verificar la conexión segura con el servidor.',
          code: 'bad_certificate',
        );
      case DioExceptionType.badResponse:
        return _mapBadResponse(error.response);
      case DioExceptionType.unknown:
        return UnknownFailure(
          message: error.message ?? 'Ocurrió un error inesperado de red.',
        );
    }
  }

  static Failure _mapBadResponse(Response<dynamic>? response) {
    final statusCode = response?.statusCode;
    final body = response?.data;

    String? code;
    String? message;
    String? status;
    double? distanceMeters;
    int? stationarySeconds;
    int? retryAfterSeconds;

    if (body is Map<dynamic, dynamic>) {
      status = body['status'] as String?;
      final errorObj = body['error'];
      if (errorObj is Map<dynamic, dynamic>) {
        code = errorObj['code'] as String?;
        message = errorObj['message'] as String?;
        distanceMeters = _toDouble(errorObj['distance_meters']);
        stationarySeconds = _toInt(errorObj['stationary_seconds']);
        retryAfterSeconds = _toInt(errorObj['retry_after_seconds']);
      } else {
        code = body['code'] as String?;
        message = body['message'] as String?;
      }
      distanceMeters ??= _toDouble(body['distance_meters']);
      stationarySeconds ??= _toInt(body['stationary_seconds']);
      retryAfterSeconds ??= _toInt(body['retry_after_seconds']);
    }

    retryAfterSeconds ??= _parseRetryAfterHeader(response?.headers);

    if (statusCode == 422 && (code == 'immobile' || status == 'immobile')) {
      return ImmobileFailure(
        stationarySeconds: stationarySeconds ?? 0,
        message: message ?? 'Sesión pausada por inmovilidad prolongada.',
      );
    }

    if (statusCode == 422 && (code == 'off_route' || distanceMeters != null)) {
      return OffRouteFailure(
        distanceMeters: distanceMeters ?? 0,
        message: message ?? 'Parece que te saliste del recorrido de la ruta.',
      );
    }

    if (statusCode == 429 &&
        (code == 'rate_limited' || retryAfterSeconds != null || statusCode == 429)) {
      return RateLimitFailure(
        retryAfterSeconds: retryAfterSeconds ?? 10,
        message: message ??
            'Demasiadas solicitudes. Intenta de nuevo en unos segundos.',
      );
    }

    if (code == 'validation_error' || statusCode == 400) {
      return ValidationFailure(
        message: message ?? 'Datos de solicitud inválidos.',
      );
    }

    return ServerFailure(
      message: message ?? 'El servidor devolvió un error ($statusCode).',
      code: code ?? (statusCode == 404 ? 'not_found' : 'server_error'),
      statusCode: statusCode,
    );
  }

  static int? _parseRetryAfterHeader(Headers? headers) {
    final raw = headers?.value('retry-after');
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return int.tryParse(raw.trim());
  }

  static double? _toDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
  }

  static int? _toInt(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.round();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }
}
