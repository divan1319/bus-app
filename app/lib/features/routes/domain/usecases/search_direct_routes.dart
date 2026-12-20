import '../../../../core/error/result.dart';
import '../entities/route_suggestion.dart';
import '../repositories/routes_repository.dart';

class SearchDirectRoutes {
  const SearchDirectRoutes(this._repository);

  final RoutesRepository _repository;

  Future<Result<List<RouteSuggestion>>> call({
    required double origLat,
    required double origLng,
    required double destLat,
    required double destLng,
    double radiusMeters = 600,
  }) =>
      _repository.searchDirectRoutes(
        origLat: origLat,
        origLng: origLng,
        destLat: destLat,
        destLng: destLng,
        radiusMeters: radiusMeters,
      );
}
