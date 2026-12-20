import '../../../../core/error/result.dart';
import '../entities/place_result.dart';
import '../repositories/routes_repository.dart';

class SearchPlaces {
  const SearchPlaces(this._repository);

  final RoutesRepository _repository;

  Future<Result<List<PlaceResult>>> call(String query) =>
      _repository.searchPlaces(query);
}
