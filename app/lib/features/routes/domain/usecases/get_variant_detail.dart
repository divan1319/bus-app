import '../../../../core/error/result.dart';
import '../entities/route_variant_detail.dart';
import '../repositories/routes_repository.dart';

class GetVariantDetail {
  const GetVariantDetail(this._repository);

  final RoutesRepository _repository;

  Future<Result<RouteVariantDetail>> call(int variantId) =>
      _repository.getVariantDetail(variantId);
}
