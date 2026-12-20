import 'package:equatable/equatable.dart';

import '../../domain/entities/bus_route.dart';
import '../../domain/entities/route_variant.dart';
import '../../domain/entities/route_variant_detail.dart';

enum RoutesStatus { initial, loading, loaded, error }

enum VariantDetailStatus { idle, loading, loaded, error }

class RoutesState extends Equatable {
  const RoutesState({
    this.status = RoutesStatus.initial,
    this.routes = const [],
    this.selectedRoute,
    this.selectedVariant,
    this.detailStatus = VariantDetailStatus.idle,
    this.variantDetail,
    this.errorMessage,
    this.detailErrorMessage,
  });

  final RoutesStatus status;
  final List<BusRoute> routes;
  final BusRoute? selectedRoute;
  final RouteVariant? selectedVariant;
  final VariantDetailStatus detailStatus;
  final RouteVariantDetail? variantDetail;
  final String? errorMessage;
  final String? detailErrorMessage;

  RoutesState copyWith({
    RoutesStatus? status,
    List<BusRoute>? routes,
    BusRoute? selectedRoute,
    bool clearSelectedRoute = false,
    RouteVariant? selectedVariant,
    bool clearSelectedVariant = false,
    VariantDetailStatus? detailStatus,
    RouteVariantDetail? variantDetail,
    bool clearVariantDetail = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    String? detailErrorMessage,
    bool clearDetailErrorMessage = false,
  }) {
    return RoutesState(
      status: status ?? this.status,
      routes: routes ?? this.routes,
      selectedRoute:
          clearSelectedRoute ? null : (selectedRoute ?? this.selectedRoute),
      selectedVariant: clearSelectedVariant
          ? null
          : (selectedVariant ?? this.selectedVariant),
      detailStatus: detailStatus ?? this.detailStatus,
      variantDetail:
          clearVariantDetail ? null : (variantDetail ?? this.variantDetail),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      detailErrorMessage: clearDetailErrorMessage
          ? null
          : (detailErrorMessage ?? this.detailErrorMessage),
    );
  }

  @override
  List<Object?> get props => [
        status,
        routes,
        selectedRoute,
        selectedVariant,
        detailStatus,
        variantDetail,
        errorMessage,
        detailErrorMessage,
      ];
}
