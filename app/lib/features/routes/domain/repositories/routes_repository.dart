import '../../../../core/error/result.dart';
import '../entities/bus_route.dart';
import '../entities/place_result.dart';
import '../entities/route_search_bundle.dart';
import '../entities/route_suggestion.dart';
import '../entities/route_variant_detail.dart';

/// Contract for fetching bus routes, variant geometry, places, and route search.
abstract interface class RoutesRepository {
  Future<Result<List<BusRoute>>> getRoutes();

  Future<Result<RouteVariantDetail>> getVariantDetail(int variantId);

  Future<Result<List<PlaceResult>>> searchPlaces(String query);

  Future<Result<List<RouteSuggestion>>> searchDirectRoutes({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
  });

  Future<Result<RouteSearchBundle>> searchRoutes({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
    bool includeTransfers = true,
  });
}
