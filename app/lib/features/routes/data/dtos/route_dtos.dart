import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/map/map_models.dart';
import '../../domain/entities/bus_route.dart';
import '../../domain/entities/bus_stop.dart';
import '../../domain/entities/place_result.dart';
import '../../domain/entities/route_search_bundle.dart';
import '../../domain/entities/route_suggestion.dart';
import '../../domain/entities/route_transfer_suggestion.dart';
import '../../domain/entities/route_variant.dart';
import '../../domain/entities/route_variant_detail.dart';
import '../mappers/geojson_mapper.dart';

/// DTO parsers matching the `/api/v1/routes` and `/api/v1/search` JSON contract.
abstract final class RouteDtos {
  static Result<List<BusRoute>> parseRoutesResponse(dynamic data) {
    if (data is! Map<dynamic, dynamic>) {
      return const Err(
        ValidationFailure(message: 'Respuesta de rutas inválida.'),
      );
    }
    final rawRoutes = data['routes'];
    if (rawRoutes is! List<dynamic>) {
      return const Success(<BusRoute>[]);
    }

    final routes = <BusRoute>[];
    for (final item in rawRoutes) {
      if (item is Map<dynamic, dynamic>) {
        routes.add(parseBusRoute(item));
      }
    }
    return Success(List<BusRoute>.unmodifiable(routes));
  }

  static BusRoute parseBusRoute(Map<dynamic, dynamic> json) {
    final rawVariants = json['variants'];
    final variants = <RouteVariant>[];
    if (rawVariants is List<dynamic>) {
      for (final item in rawVariants) {
        if (item is Map<dynamic, dynamic>) {
          variants.add(parseRouteVariant(item));
        }
      }
    }

    return BusRoute(
      id: _asInt(json['id']),
      code: _asString(json['code']),
      name: _asString(json['name']),
      description: _asString(json['description']),
      colorHex: _asString(json['color_hex'], fallback: '#1D4ED8'),
      isActive: _asBool(json['is_active'], fallback: true),
      variants: List<RouteVariant>.unmodifiable(variants),
    );
  }

  static RouteVariant parseRouteVariant(Map<dynamic, dynamic> json) {
    return RouteVariant(
      id: _asInt(json['id']),
      routeId: _asInt(json['route_id']),
      direction: RouteDirection.fromWire(json['direction'] as String?),
      label: _asString(json['label']),
      isActive: _asBool(json['is_active'], fallback: true),
    );
  }

  static Result<RouteVariantDetail> parseVariantDetailResponse(dynamic data) {
    if (data is! Map<dynamic, dynamic>) {
      return const Err(
        ValidationFailure(message: 'Respuesta de detalle de ruta inválida.'),
      );
    }

    final geometryResult = GeoJsonMapper.parseLineString(data['geometry']);
    return geometryResult.fold(
      onFailure: Err.new,
      onSuccess: (points) {
        final rawStops = data['stops'];
        final stops = <BusStop>[];
        if (rawStops is List<dynamic>) {
          for (final item in rawStops) {
            if (item is Map<dynamic, dynamic>) {
              stops.add(parseBusStop(item));
            }
          }
        }

        return Success(
          RouteVariantDetail(
            id: _asInt(data['id']),
            routeId: _asInt(data['route_id']),
            routeCode: _asString(data['route_code']),
            routeName: _asString(data['route_name']),
            colorHex: _asString(data['color_hex'], fallback: '#1D4ED8'),
            direction: RouteDirection.fromWire(data['direction'] as String?),
            label: _asString(data['label']),
            isActive: _asBool(data['is_active'], fallback: true),
            points: points,
            stops: GeoJsonMapper.sortStops(stops),
          ),
        );
      },
    );
  }

  static BusStop parseBusStop(Map<dynamic, dynamic> json) {
    return BusStop(
      id: _asInt(json['id']),
      sequenceOrder: _asInt(json['sequence_order']),
      name: _asString(json['name']),
      referenceNote: _asString(json['reference_note']),
      lat: _asDouble(json['lat']),
      lng: _asDouble(json['lng']),
    );
  }

  static Result<List<PlaceResult>> parsePlacesResponse(dynamic data) {
    if (data is! Map<dynamic, dynamic>) {
      return const Err(
        ValidationFailure(message: 'Respuesta de búsqueda de lugares inválida.'),
      );
    }
    final rawPlaces = data['places'];
    if (rawPlaces is! List<dynamic>) {
      return const Success(<PlaceResult>[]);
    }
    final places = <PlaceResult>[];
    for (final item in rawPlaces) {
      if (item is Map<dynamic, dynamic>) {
        places.add(
          PlaceResult(
            id: _asInt(item['id']),
            source: _asString(item['source']),
            name: _asString(item['name']),
            category: _asString(item['category']),
            lat: _asDouble(item['lat']),
            lng: _asDouble(item['lng']),
          ),
        );
      }
    }
    return Success(List<PlaceResult>.unmodifiable(places));
  }

  static Result<List<RouteSuggestion>> parseRouteSuggestionsResponse(
    dynamic data,
  ) {
    return parseRouteSearchBundle(data).fold(
      onFailure: Err.new,
      onSuccess: (bundle) => Success(bundle.direct),
    );
  }

  /// Parses direct `results[]` and optional 1-transfer `transfers[]`.
  static Result<RouteSearchBundle> parseRouteSearchBundle(dynamic data) {
    if (data is! Map<dynamic, dynamic>) {
      return const Err(
        ValidationFailure(
          message: 'Respuesta de búsqueda de rutas inválida.',
        ),
      );
    }

    final suggestions = <RouteSuggestion>[];
    final rawResults = data['results'];
    if (rawResults is List<dynamic>) {
      for (final item in rawResults) {
        if (item is Map<dynamic, dynamic>) {
          suggestions.add(_parseRouteSuggestion(item));
        }
      }
    }
    suggestions.sort(
      (a, b) => a.totalWalkMeters.compareTo(b.totalWalkMeters),
    );

    final transfers = <RouteTransferSuggestion>[];
    final rawTransfers = data['transfers'];
    if (rawTransfers is List<dynamic>) {
      for (final item in rawTransfers) {
        if (item is Map<dynamic, dynamic>) {
          final parsed = _parseTransferSuggestion(item);
          if (parsed != null) {
            transfers.add(parsed);
          }
        }
      }
    }
    transfers.sort(
      (a, b) => a.totalWalkMeters.compareTo(b.totalWalkMeters),
    );

    return Success(
      RouteSearchBundle(
        direct: List<RouteSuggestion>.unmodifiable(suggestions),
        transfers: List<RouteTransferSuggestion>.unmodifiable(transfers),
      ),
    );
  }

  static RouteSuggestion _parseRouteSuggestion(Map<dynamic, dynamic> item) {
    return RouteSuggestion(
      variantId: _asInt(item['variant_id']),
      routeId: _asInt(item['route_id']),
      routeCode: _asString(item['route_code']),
      routeName: _asString(item['route_name']),
      colorHex: _asString(item['color_hex'], fallback: '#1D4ED8'),
      direction: RouteDirection.fromWire(item['direction'] as String?),
      label: _asString(item['label']),
      originWalkMeters: _asDouble(item['origin_walk_meters']),
      destinationWalkMeters: _asDouble(item['destination_walk_meters']),
      totalWalkMeters: _asDouble(item['total_walk_meters']),
      originFraction: _asDouble(item['origin_fraction']),
      destinationFraction: _asDouble(item['destination_fraction']),
    );
  }

  static RouteTransferSuggestion? _parseTransferSuggestion(
    Map<dynamic, dynamic> item,
  ) {
    final firstLegRaw = item['first_leg'];
    final secondLegRaw = item['second_leg'];
    if (firstLegRaw is! Map<dynamic, dynamic> ||
        secondLegRaw is! Map<dynamic, dynamic>) {
      return null;
    }

    final transferPointRaw = item['transfer_point'];
    final transferPointName = transferPointRaw is Map<dynamic, dynamic>
        ? _asString(transferPointRaw['name'], fallback: 'Punto de transbordo')
        : 'Punto de transbordo';
    final transferLat = transferPointRaw is Map<dynamic, dynamic>
        ? _asDouble(transferPointRaw['lat'])
        : 0.0;
    final transferLng = transferPointRaw is Map<dynamic, dynamic>
        ? _asDouble(transferPointRaw['lng'])
        : 0.0;

    return RouteTransferSuggestion(
      firstLeg: _parseRouteSuggestion(firstLegRaw),
      secondLeg: _parseRouteSuggestion(secondLegRaw),
      transferPointName: transferPointName,
      transferPoint: GeoPoint(lat: transferLat, lng: transferLng),
      originWalkMeters: _asDouble(item['origin_walk_meters']),
      transferWalkMeters: _asDouble(item['transfer_walk_meters']),
      destinationWalkMeters: _asDouble(item['destination_walk_meters']),
      totalWalkMeters: _asDouble(item['total_walk_meters']),
    );
  }

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static double _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0;
    return 0;
  }

  static String _asString(dynamic value, {String fallback = ''}) {
    if (value is String) return value;
    return fallback;
  }

  static bool _asBool(dynamic value, {required bool fallback}) {
    if (value is bool) return value;
    return fallback;
  }
}
