import 'package:equatable/equatable.dart';

import '../../domain/entities/place_result.dart';
import '../../domain/entities/route_suggestion.dart';
import '../../domain/entities/route_transfer_suggestion.dart';

enum SearchTarget { origin, destination }

enum MapPickMode { none, origin, destination }

enum PlaceSearchStatus { idle, loading, loaded, error }

enum RouteSearchStatus { idle, loading, loaded, error }

class SearchPoint extends Equatable {
  const SearchPoint({
    required this.label,
    required this.lat,
    required this.lng,
    this.isFromMap = false,
  });

  final String label;
  final double lat;
  final double lng;
  final bool isFromMap;

  @override
  List<Object?> get props => [label, lat, lng, isFromMap];
}

class RouteSearchState extends Equatable {
  const RouteSearchState({
    this.activeTarget,
    this.originQuery = '',
    this.destinationQuery = '',
    this.origin,
    this.destination,
    this.mapPickMode = MapPickMode.none,
    this.placeStatus = PlaceSearchStatus.idle,
    this.placeResults = const [],
    this.placeErrorMessage,
    this.routeStatus = RouteSearchStatus.idle,
    this.suggestions = const [],
    this.transfers = const [],
    this.routeErrorMessage,
  });

  final SearchTarget? activeTarget;
  final String originQuery;
  final String destinationQuery;
  final SearchPoint? origin;
  final SearchPoint? destination;
  final MapPickMode mapPickMode;
  final PlaceSearchStatus placeStatus;
  final List<PlaceResult> placeResults;
  final String? placeErrorMessage;
  final RouteSearchStatus routeStatus;
  final List<RouteSuggestion> suggestions;
  final List<RouteTransferSuggestion> transfers;
  final String? routeErrorMessage;

  bool get hasBothPoints => origin != null && destination != null;

  RouteSearchState copyWith({
    SearchTarget? activeTarget,
    bool clearActiveTarget = false,
    String? originQuery,
    String? destinationQuery,
    SearchPoint? origin,
    bool clearOrigin = false,
    SearchPoint? destination,
    bool clearDestination = false,
    MapPickMode? mapPickMode,
    PlaceSearchStatus? placeStatus,
    List<PlaceResult>? placeResults,
    String? placeErrorMessage,
    bool clearPlaceErrorMessage = false,
    RouteSearchStatus? routeStatus,
    List<RouteSuggestion>? suggestions,
    List<RouteTransferSuggestion>? transfers,
    String? routeErrorMessage,
    bool clearRouteErrorMessage = false,
  }) {
    return RouteSearchState(
      activeTarget:
          clearActiveTarget ? null : (activeTarget ?? this.activeTarget),
      originQuery: originQuery ?? this.originQuery,
      destinationQuery: destinationQuery ?? this.destinationQuery,
      origin: clearOrigin ? null : (origin ?? this.origin),
      destination: clearDestination ? null : (destination ?? this.destination),
      mapPickMode: mapPickMode ?? this.mapPickMode,
      placeStatus: placeStatus ?? this.placeStatus,
      placeResults: placeResults ?? this.placeResults,
      placeErrorMessage: clearPlaceErrorMessage
          ? null
          : (placeErrorMessage ?? this.placeErrorMessage),
      routeStatus: routeStatus ?? this.routeStatus,
      suggestions: suggestions ?? this.suggestions,
      transfers: transfers ?? this.transfers,
      routeErrorMessage: clearRouteErrorMessage
          ? null
          : (routeErrorMessage ?? this.routeErrorMessage),
    );
  }

  @override
  List<Object?> get props => [
        activeTarget,
        originQuery,
        destinationQuery,
        origin,
        destination,
        mapPickMode,
        placeStatus,
        placeResults,
        placeErrorMessage,
        routeStatus,
        suggestions,
        transfers,
        routeErrorMessage,
      ];
}
