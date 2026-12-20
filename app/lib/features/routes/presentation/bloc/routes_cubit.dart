import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/bus_route.dart';
import '../../domain/entities/route_variant.dart';
import '../../domain/usecases/get_routes.dart';
import '../../domain/usecases/get_variant_detail.dart';
import 'routes_state.dart';

export 'routes_state.dart';

/// Manages the route catalog and the currently painted route variant.
class RoutesCubit extends Cubit<RoutesState> {
  RoutesCubit({
    required this._getRoutes,
    required this._getVariantDetail,
  }) : super(const RoutesState());

  final GetRoutes _getRoutes;
  final GetVariantDetail _getVariantDetail;

  int _detailRequestToken = 0;

  Future<void> loadRoutes({bool selectFirst = false}) async {
    emit(state.copyWith(status: RoutesStatus.loading, clearErrorMessage: true));
    final result = await _getRoutes();
    if (isClosed) return;

    result.fold(
      onFailure: (failure) {
        emit(
          state.copyWith(
            status: RoutesStatus.error,
            errorMessage: failure.message,
          ),
        );
      },
      onSuccess: (routes) {
        emit(
          state.copyWith(
            status: RoutesStatus.loaded,
            routes: routes,
            clearErrorMessage: true,
          ),
        );
        if (selectFirst && routes.isNotEmpty && state.selectedRoute == null) {
          selectRoute(routes.first);
        }
      },
    );
  }

  Future<void> selectRoute(
    BusRoute route, {
    int? preferredVariantId,
  }) async {
    final variant = _resolveVariant(route, preferredVariantId);
    if (variant == null) {
      emit(
        state.copyWith(
          selectedRoute: route,
          clearSelectedVariant: true,
          clearVariantDetail: true,
          detailStatus: VariantDetailStatus.idle,
          clearDetailErrorMessage: true,
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        selectedRoute: route,
        selectedVariant: variant,
        detailStatus: VariantDetailStatus.loading,
        clearDetailErrorMessage: true,
      ),
    );
    await _loadVariantDetail(variant.id);
  }

  Future<void> selectVariant(RouteVariant variant) async {
    BusRoute? parentRoute = state.selectedRoute;
    if (parentRoute == null || parentRoute.id != variant.routeId) {
      for (final route in state.routes) {
        if (route.id == variant.routeId) {
          parentRoute = route;
          break;
        }
      }
    }

    emit(
      state.copyWith(
        selectedRoute: parentRoute,
        selectedVariant: variant,
        detailStatus: VariantDetailStatus.loading,
        clearDetailErrorMessage: true,
      ),
    );
    await _loadVariantDetail(variant.id);
  }

  Future<void> selectVariantById(int variantId, {int? routeId}) async {
    BusRoute? matchedRoute;
    RouteVariant? matchedVariant;

    for (final route in state.routes) {
      if (routeId != null && route.id != routeId) {
        continue;
      }
      for (final variant in route.variants) {
        if (variant.id == variantId) {
          matchedRoute = route;
          matchedVariant = variant;
          break;
        }
      }
      if (matchedVariant != null) break;
    }

    emit(
      state.copyWith(
        selectedRoute: matchedRoute,
        selectedVariant: matchedVariant,
        detailStatus: VariantDetailStatus.loading,
        clearDetailErrorMessage: true,
      ),
    );
    await _loadVariantDetail(variantId);
  }

  void clearSelection() {
    _detailRequestToken++;
    emit(
      state.copyWith(
        clearSelectedRoute: true,
        clearSelectedVariant: true,
        clearVariantDetail: true,
        detailStatus: VariantDetailStatus.idle,
        clearDetailErrorMessage: true,
      ),
    );
  }

  Future<void> _loadVariantDetail(int variantId) async {
    final token = ++_detailRequestToken;
    final result = await _getVariantDetail(variantId);
    if (isClosed || token != _detailRequestToken) return;

    result.fold(
      onFailure: (failure) {
        emit(
          state.copyWith(
            detailStatus: VariantDetailStatus.error,
            detailErrorMessage: failure.message,
            clearVariantDetail: true,
          ),
        );
      },
      onSuccess: (detail) {
        emit(
          state.copyWith(
            detailStatus: VariantDetailStatus.loaded,
            variantDetail: detail,
            clearDetailErrorMessage: true,
          ),
        );
      },
    );
  }

  RouteVariant? _resolveVariant(BusRoute route, int? preferredVariantId) {
    if (route.variants.isEmpty) {
      return null;
    }
    if (preferredVariantId != null) {
      for (final v in route.variants) {
        if (v.id == preferredVariantId) return v;
      }
    }
    for (final v in route.variants) {
      if (v.direction == RouteDirection.outbound) return v;
    }
    return route.variants.first;
  }
}
