import '../../../../core/error/result.dart';
import '../entities/route_search_bundle.dart';
import '../repositories/routes_repository.dart';

class SearchRoutes {
  const SearchRoutes(this._repository);

  final RoutesRepository _repository;

  Future<Result<RouteSearchBundle>> call({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
    bool includeTransfers = true,
  }) =>
      _repository.searchRoutes(
        origLat: origLat,
        origLng: origLng,
        destLat: destLat,
        destLng: destLng,
        radiusMeters: radiusMeters,
        includeTransfers: includeTransfers,
      );
}
