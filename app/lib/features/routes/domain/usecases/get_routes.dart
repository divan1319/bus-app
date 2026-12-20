import '../../../../core/error/result.dart';
import '../entities/bus_route.dart';
import '../repositories/routes_repository.dart';

class GetRoutes {
  const GetRoutes(this._repository);

  final RoutesRepository _repository;

  Future<Result<List<BusRoute>>> call() => _repository.getRoutes();
}
