import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';

import '../config/app_config.dart';
import 'api_client.dart';

/// Parsed Server-Sent Event frame.
class SseEvent extends Equatable {
  const SseEvent({
    required this.event,
    required this.data,
    this.id,
  });

  final String event;
  final String data;
  final String? id;

  @override
  List<Object?> get props => [event, data, id];
}

/// Lightweight SSE stream client backed by [Dio] (`ResponseType.stream`).
///
/// Handles arbitrary UTF-8 chunk boundaries, ignores `: keepalive` comment
/// lines, and cancels the underlying [CancelToken] when the stream subscription
/// is cancelled or closed.
class SseClient {
  SseClient({
    required AppConfig config,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: config.apiBaseUrl,
                connectTimeout: config.connectTimeout,
                receiveTimeout: Duration.zero,
                headers: const {
                  'Accept': 'text/event-stream',
                  'Cache-Control': 'no-cache',
                },
              ),
            );

  final Dio _dio;

  /// Connects to an SSE endpoint and emits parsed [SseEvent] frames.
  ///
  /// Errors from the transport or non-2xx responses are forwarded as typed
  /// `Failure` objects via [ApiClient.mapDioException].
  Stream<SseEvent> connect(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async* {
    final cancelToken = CancelToken();

    try {
      final response = await _dio.get<ResponseBody>(
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: Duration.zero,
          headers: <String, String>{
            'Accept': 'text/event-stream',
            'Cache-Control': 'no-cache',
            ...?headers,
          },
        ),
      );

      final body = response.data;
      if (body == null) {
        return;
      }

      var currentEvent = 'message';
      String? currentId;
      final dataLines = <String>[];

      final lineStream = body.stream
          .map<List<int>>((Uint8List chunk) => chunk)
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lineStream) {
        if (line.isEmpty) {
          if (dataLines.isNotEmpty) {
            yield SseEvent(
              event: currentEvent,
              data: dataLines.join('\n'),
              id: currentId,
            );
          }
          currentEvent = 'message';
          dataLines.clear();
          continue;
        }

        // Ignore SSE comment lines such as `: keepalive`.
        if (line.startsWith(':')) {
          continue;
        }

        final colonIndex = line.indexOf(':');
        final String field;
        final String rawValue;
        if (colonIndex == -1) {
          field = line;
          rawValue = '';
        } else {
          field = line.substring(0, colonIndex);
          rawValue = line.substring(colonIndex + 1);
        }

        final value =
            rawValue.startsWith(' ') ? rawValue.substring(1) : rawValue;

        switch (field) {
          case 'event':
            currentEvent = value.isEmpty ? 'message' : value;
          case 'data':
            dataLines.add(value);
          case 'id':
            if (!value.contains('\u0000')) {
              currentId = value;
            }
          case 'retry':
            break;
        }
      }

      if (dataLines.isNotEmpty) {
        yield SseEvent(
          event: currentEvent,
          data: dataLines.join('\n'),
          id: currentId,
        );
      }
    } on DioException catch (error) {
      if (!cancelToken.isCancelled) {
        throw ApiClient.mapDioException(error);
      }
    } finally {
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('SSE stream closed');
      }
    }
  }
}
