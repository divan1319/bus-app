import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/map/map_models.dart';
import '../../domain/entities/bus_stop.dart';

/// Strict mapper from GeoJSON geometries to domain [GeoPoint] lists.
///
/// GeoJSON encodes coordinates as `[lng, lat]`, whereas [GeoPoint] stores
/// `(lat, lng)`.
abstract final class GeoJsonMapper {
  /// Parses a GeoJSON `LineString` object into ordered [GeoPoint] coordinates.
  ///
  /// Returns [Err] with [ValidationFailure] if:
  /// - [raw] is not a JSON object (`Map`)
  /// - `type` is not `'LineString'`
  /// - `coordinates` is missing, not a `List`, or has fewer than 2 points
  /// - any coordinate pair does not contain 2 finite numeric values
  /// - any latitude is outside `[-90, 90]` or longitude outside `[-180, 180]`
  static Result<List<GeoPoint>> parseLineString(dynamic raw) {
    if (raw is! Map<dynamic, dynamic>) {
      return const Err(
        ValidationFailure(message: 'Geometría GeoJSON inválida: se esperaba un objeto.'),
      );
    }

    final type = raw['type'];
    if (type != 'LineString') {
      return Err(
        ValidationFailure(
          message: 'Tipo de geometría no soportado: $type (se esperaba LineString).',
        ),
      );
    }

    final coordinates = raw['coordinates'];
    if (coordinates is! List<dynamic>) {
      return const Err(
        ValidationFailure(
          message: 'Geometría GeoJSON inválida: falta la lista de coordenadas.',
        ),
      );
    }

    if (coordinates.length < 2) {
      return const Err(
        ValidationFailure(
          message: 'La ruta debe tener al menos 2 coordenadas.',
        ),
      );
    }

    final points = <GeoPoint>[];
    for (var i = 0; i < coordinates.length; i++) {
      final pair = coordinates[i];
      if (pair is! List<dynamic> || pair.length < 2) {
        return Err(
          ValidationFailure(
            message: 'Coordenada inválida en el índice $i: se esperaba [lng, lat].',
          ),
        );
      }

      final lng = _toFiniteDouble(pair[0]);
      final lat = _toFiniteDouble(pair[1]);

      if (lng == null || lat == null) {
        return Err(
          ValidationFailure(
            message: 'Coordenada no numérica en el índice $i.',
          ),
        );
      }

      if (lat < -90 || lat > 90) {
        return Err(
          ValidationFailure(
            message: 'Latitud fuera de rango [-90, 90] en el índice $i: $lat.',
          ),
        );
      }

      if (lng < -180 || lng > 180) {
        return Err(
          ValidationFailure(
            message: 'Longitud fuera de rango [-180, 180] en el índice $i: $lng.',
          ),
        );
      }

      // Swap GeoJSON [lng, lat] -> GeoPoint(lat, lng).
      points.add(GeoPoint(lat: lat, lng: lng));
    }

    return Success(List<GeoPoint>.unmodifiable(points));
  }

  /// Returns stops sorted strictly by ascending [BusStop.sequenceOrder].
  static List<BusStop> sortStops(List<BusStop> stops) {
    final sorted = List<BusStop>.of(stops)
      ..sort((a, b) => a.sequenceOrder.compareTo(b.sequenceOrder));
    return List<BusStop>.unmodifiable(sorted);
  }

  static double? _toFiniteDouble(dynamic value) {
    if (value is num) {
      final d = value.toDouble();
      return d.isFinite ? d : null;
    }
    return null;
  }
}
