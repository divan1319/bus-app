import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/map/map_models.dart';
import '../../domain/entities/place_result.dart';
import '../../domain/usecases/search_direct_routes.dart';
import '../../domain/usecases/search_places.dart';
import '../../domain/usecases/search_routes.dart';
import 'route_search_state.dart';

export 'route_search_state.dart';

sealed class RouteSearchEvent extends Equatable {
  const RouteSearchEvent();

  @override
  List<Object?> get props => const [];
}

final class SearchQueryChanged extends RouteSearchEvent {
  const SearchQueryChanged({
    required this.query,
    required this.target,
  });

  final String query;
  final SearchTarget target;

  @override
  List<Object?> get props => [query, target];
}

final class _SearchPlacesDebounced extends RouteSearchEvent {
  const _SearchPlacesDebounced({
    required this.query,
    required this.target,
    required this.token,
  });

  final String query;
  final SearchTarget target;
  final int token;

  @override
  List<Object?> get props => [query, target, token];
}

final class SearchPlaceSelected extends RouteSearchEvent {
  const SearchPlaceSelected({
    required this.place,
    required this.target,
  });

  final PlaceResult place;
  final SearchTarget target;

  @override
  List<Object?> get props => [place, target];
}

final class SearchMapPickModeChanged extends RouteSearchEvent {
  const SearchMapPickModeChanged(this.mode);

  final MapPickMode mode;

  @override
  List<Object?> get props => [mode];
}

final class SearchMapPointPicked extends RouteSearchEvent {
  const SearchMapPointPicked(this.point);

  final GeoPoint point;

  @override
  List<Object?> get props => [point];
}

final class SearchOriginDestinationSwapped extends RouteSearchEvent {
  const SearchOriginDestinationSwapped();
}

final class SearchFieldCleared extends RouteSearchEvent {
  const SearchFieldCleared(this.target);

  final SearchTarget target;

  @override
  List<Object?> get props => [target];
}

final class SearchCleared extends RouteSearchEvent {
  const SearchCleared();
}

/// Manages debounced place search, map pin picking, and directional route lookup.
class RouteSearchBloc extends Bloc<RouteSearchEvent, RouteSearchState> {
  RouteSearchBloc({
    required this._searchPlaces,
    required this._searchDirectRoutes,
    this._searchRoutes,
    this.debounceDuration = const Duration(milliseconds: 450),
  }) : super(const RouteSearchState()) {
    on<SearchQueryChanged>(_onQueryChanged);
    on<_SearchPlacesDebounced>(_onSearchPlacesDebounced);
    on<SearchPlaceSelected>(_onPlaceSelected);
    on<SearchMapPickModeChanged>(_onMapPickModeChanged);
    on<SearchMapPointPicked>(_onMapPointPicked);
    on<SearchOriginDestinationSwapped>(_onSwapped);
    on<SearchFieldCleared>(_onFieldCleared);
    on<SearchCleared>(_onCleared);
  }

  final SearchPlaces _searchPlaces;
  final SearchDirectRoutes _searchDirectRoutes;
  final SearchRoutes? _searchRoutes;
  final Duration debounceDuration;

  Timer? _debounceTimer;
  int _placeRequestToken = 0;
  int _routeRequestToken = 0;

  void _onQueryChanged(
    SearchQueryChanged event,
    Emitter<RouteSearchState> emit,
  ) {
    _debounceTimer?.cancel();
    final trimmed = event.query.trim();
    final token = ++_placeRequestToken;

    final updatedState = event.target == SearchTarget.origin
        ? state.copyWith(
            activeTarget: event.target,
            originQuery: event.query,
            clearOrigin: true,
            routeStatus: RouteSearchStatus.idle,
            suggestions: const [],
            transfers: const [],
            clearRouteErrorMessage: true,
          )
        : state.copyWith(
            activeTarget: event.target,
            destinationQuery: event.query,
            clearDestination: true,
            routeStatus: RouteSearchStatus.idle,
            suggestions: const [],
            transfers: const [],
            clearRouteErrorMessage: true,
          );

    if (trimmed.length < 2) {
      emit(
        updatedState.copyWith(
          placeStatus: PlaceSearchStatus.idle,
          placeResults: const [],
          clearPlaceErrorMessage: true,
        ),
      );
      return;
    }

    emit(
      updatedState.copyWith(
        placeStatus: PlaceSearchStatus.loading,
        clearPlaceErrorMessage: true,
      ),
    );

    _debounceTimer = Timer(debounceDuration, () {
      if (!isClosed) {
        add(
          _SearchPlacesDebounced(
            query: trimmed,
            target: event.target,
            token: token,
          ),
        );
      }
    });
  }

  Future<void> _onSearchPlacesDebounced(
    _SearchPlacesDebounced event,
    Emitter<RouteSearchState> emit,
  ) async {
    if (event.token != _placeRequestToken) return;

    final result = await _searchPlaces(event.query);
    if (isClosed || event.token != _placeRequestToken) return;

    result.fold(
      onFailure: (failure) {
        emit(
          state.copyWith(
            placeStatus: PlaceSearchStatus.error,
            placeErrorMessage: failure.message,
            placeResults: const [],
          ),
        );
      },
      onSuccess: (places) {
        emit(
          state.copyWith(
            placeStatus: PlaceSearchStatus.loaded,
            placeResults: places,
            clearPlaceErrorMessage: true,
          ),
        );
      },
    );
  }

  Future<void> _onPlaceSelected(
    SearchPlaceSelected event,
    Emitter<RouteSearchState> emit,
  ) async {
    _debounceTimer?.cancel();
    _placeRequestToken++;

    final point = SearchPoint(
      label: event.place.name,
      lat: event.place.lat,
      lng: event.place.lng,
    );

    final next = event.target == SearchTarget.origin
        ? state.copyWith(
            origin: point,
            originQuery: event.place.name,
            clearActiveTarget: true,
            mapPickMode: MapPickMode.none,
            placeStatus: PlaceSearchStatus.idle,
            placeResults: const [],
            clearPlaceErrorMessage: true,
          )
        : state.copyWith(
            destination: point,
            destinationQuery: event.place.name,
            clearActiveTarget: true,
            mapPickMode: MapPickMode.none,
            placeStatus: PlaceSearchStatus.idle,
            placeResults: const [],
            clearPlaceErrorMessage: true,
          );

    emit(next);
    if (next.hasBothPoints) {
      await _runDirectRouteSearch(next.origin!, next.destination!, emit);
    }
  }

  void _onMapPickModeChanged(
    SearchMapPickModeChanged event,
    Emitter<RouteSearchState> emit,
  ) {
    emit(
      state.copyWith(
        mapPickMode: event.mode,
        clearActiveTarget: true,
        placeStatus: PlaceSearchStatus.idle,
        placeResults: const [],
      ),
    );
  }

  Future<void> _onMapPointPicked(
    SearchMapPointPicked event,
    Emitter<RouteSearchState> emit,
  ) async {
    final mode = state.mapPickMode;
    if (mode == MapPickMode.none) return;

    final coordsLabel =
        '${event.point.lat.toStringAsFixed(4)}, ${event.point.lng.toStringAsFixed(4)}';
    final searchPoint = SearchPoint(
      label: mode == MapPickMode.origin
          ? 'Origen ($coordsLabel)'
          : 'Destino ($coordsLabel)',
      lat: event.point.lat,
      lng: event.point.lng,
      isFromMap: true,
    );

    final next = mode == MapPickMode.origin
        ? state.copyWith(
            origin: searchPoint,
            originQuery: searchPoint.label,
            mapPickMode: MapPickMode.none,
          )
        : state.copyWith(
            destination: searchPoint,
            destinationQuery: searchPoint.label,
            mapPickMode: MapPickMode.none,
          );

    emit(next);
    if (next.hasBothPoints) {
      await _runDirectRouteSearch(next.origin!, next.destination!, emit);
    }
  }

  Future<void> _onSwapped(
    SearchOriginDestinationSwapped event,
    Emitter<RouteSearchState> emit,
  ) async {
    _debounceTimer?.cancel();
    _placeRequestToken++;

    final next = state.copyWith(
      origin: state.destination,
      clearOrigin: state.destination == null,
      destination: state.origin,
      clearDestination: state.origin == null,
      originQuery: state.destinationQuery,
      destinationQuery: state.originQuery,
      clearActiveTarget: true,
      placeStatus: PlaceSearchStatus.idle,
      placeResults: const [],
    );
    emit(next);

    if (next.hasBothPoints) {
      await _runDirectRouteSearch(next.origin!, next.destination!, emit);
    } else {
      emit(
        next.copyWith(
          routeStatus: RouteSearchStatus.idle,
          suggestions: const [],
          transfers: const [],
          clearRouteErrorMessage: true,
        ),
      );
    }
  }

  void _onFieldCleared(
    SearchFieldCleared event,
    Emitter<RouteSearchState> emit,
  ) {
    _debounceTimer?.cancel();
    _placeRequestToken++;
    _routeRequestToken++;

    if (event.target == SearchTarget.origin) {
      emit(
        state.copyWith(
          clearOrigin: true,
          originQuery: '',
          clearActiveTarget: state.activeTarget == SearchTarget.origin,
          placeStatus: PlaceSearchStatus.idle,
          placeResults: const [],
          routeStatus: RouteSearchStatus.idle,
          suggestions: const [],
          transfers: const [],
          clearRouteErrorMessage: true,
        ),
      );
    } else {
      emit(
        state.copyWith(
          clearDestination: true,
          destinationQuery: '',
          clearActiveTarget: state.activeTarget == SearchTarget.destination,
          placeStatus: PlaceSearchStatus.idle,
          placeResults: const [],
          routeStatus: RouteSearchStatus.idle,
          suggestions: const [],
          transfers: const [],
          clearRouteErrorMessage: true,
        ),
      );
    }
  }

  void _onCleared(
    SearchCleared event,
    Emitter<RouteSearchState> emit,
  ) {
    _debounceTimer?.cancel();
    _placeRequestToken++;
    _routeRequestToken++;
    emit(const RouteSearchState());
  }

  Future<void> _runDirectRouteSearch(
    SearchPoint origin,
    SearchPoint destination,
    Emitter<RouteSearchState> emit,
  ) async {
    final token = ++_routeRequestToken;
    emit(
      state.copyWith(
        routeStatus: RouteSearchStatus.loading,
        clearRouteErrorMessage: true,
      ),
    );

    final searchRoutes = _searchRoutes;
    if (searchRoutes != null) {
      final result = await searchRoutes(
        origLat: origin.lat,
        origLng: origin.lng,
        destLat: destination.lat,
        destLng: destination.lng,
      );
      if (isClosed || token != _routeRequestToken) return;

      result.fold(
        onFailure: (failure) {
          emit(
            state.copyWith(
              routeStatus: RouteSearchStatus.error,
              routeErrorMessage: failure.message,
              suggestions: const [],
              transfers: const [],
            ),
          );
        },
        onSuccess: (bundle) {
          emit(
            state.copyWith(
              routeStatus: RouteSearchStatus.loaded,
              suggestions: bundle.direct,
              transfers: bundle.transfers,
              clearRouteErrorMessage: true,
            ),
          );
        },
      );
      return;
    }

    final result = await _searchDirectRoutes(
      origLat: origin.lat,
      origLng: origin.lng,
      destLat: destination.lat,
      destLng: destination.lng,
    );
    if (isClosed || token != _routeRequestToken) return;

    result.fold(
      onFailure: (failure) {
        emit(
          state.copyWith(
            routeStatus: RouteSearchStatus.error,
            routeErrorMessage: failure.message,
            suggestions: const [],
            transfers: const [],
          ),
        );
      },
      onSuccess: (suggestions) {
        emit(
          state.copyWith(
            routeStatus: RouteSearchStatus.loaded,
            suggestions: suggestions,
            transfers: const [],
            clearRouteErrorMessage: true,
          ),
        );
      },
    );
  }

  @override
  Future<void> close() {
    _debounceTimer?.cancel();
    return super.close();
  }
}
