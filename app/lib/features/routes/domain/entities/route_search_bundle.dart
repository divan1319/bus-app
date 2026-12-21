import 'package:equatable/equatable.dart';

import 'route_suggestion.dart';
import 'route_transfer_suggestion.dart';

/// Combined direct and 1-transfer route suggestions returned by route search.
class RouteSearchBundle extends Equatable {
  const RouteSearchBundle({
    this.direct = const [],
    this.transfers = const [],
  });

  final List<RouteSuggestion> direct;
  final List<RouteTransferSuggestion> transfers;

  bool get isEmpty => direct.isEmpty && transfers.isEmpty;

  @override
  List<Object?> get props => [direct, transfers];
}
