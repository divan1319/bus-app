import '../../../../core/error/result.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/entities/bus_route.dart';
import '../../domain/entities/place_result.dart';
import '../../domain/entities/route_search_bundle.dart';
import '../../domain/entities/route_suggestion.dart';
import '../../domain/entities/route_variant_detail.dart';
import '../../domain/repositories/routes_repository.dart';
import '../dtos/route_dtos.dart';

/// [RoutesRepository] backed by [ApiClient].
class RoutesRepositoryImpl implements RoutesRepository {
  const RoutesRepositoryImpl(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<Result<List<BusRoute>>> getRoutes() async {
    final result = await _apiClient.get<Result<List<BusRoute>>>(
      '/api/v1/routes',
      decoder: RouteDtos.parseRoutesResponse,
    );
    return result.fold(
      onFailure: Err.new,
      onSuccess: (inner) => inner,
    );
  }

  @override
  Future<Result<RouteVariantDetail>> getVariantDetail(int variantId) async {
    final result = await _apiClient.get<Result<RouteVariantDetail>>(
      '/api/v1/routes/$variantId',
      decoder: RouteDtos.parseVariantDetailResponse,
    );
    return result.fold(
      onFailure: Err.new,
      onSuccess: (inner) => inner,
    );
  }

  @override
  Future<Result<List<PlaceResult>>> searchPlaces(String query) async {
    final result = await _apiClient.get<Result<List<PlaceResult>>>(
      '/api/v1/search/places',
      queryParameters: <String, dynamic>{'q': query},
      decoder: RouteDtos.parsePlacesResponse,
    );
    return result.fold(
      onFailure: Err.new,
      onSuccess: (inner) => inner,
    );
  }

  @override
  Future<Result<List<RouteSuggestion>>> searchDirectRoutes({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
  }) async {
    final result = await searchRoutes(
      origLat: origLat,
      origLng: origLng,
      destLat: destLat,
      destLng: destLng,
      radiusMeters: radiusMeters,
      includeTransfers: false,
    );
    return result.fold(
      onFailure: Err.new,
      onSuccess: (bundle) => Success(bundle.direct),
    );
  }

  @override
  Future<Result<RouteSearchBundle>> searchRoutes({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
    bool includeTransfers = true,
  }) async {
    final result = await _apiClient.get<Result<RouteSearchBundle>>(
      '/api/v1/search/routes',
      queryParameters: <String, dynamic>{
        'origLat': origLat,
        'origLng': origLng,
        'destLat': destLat,
        'destLng': destLng,
        'radiusMeters': radiusMeters,
        'includeTransfers': includeTransfers,
      },
      decoder: RouteDtos.parseRouteSearchBundle,
    );
    return result.fold(
      onFailure: Err.new,
      onSuccess: (inner) => inner,
    );
  }
}
