import 'package:equatable/equatable.dart';

import '../../domain/entities/live_bus.dart';

enum LiveBusesStatus { idle, connecting, live, error }

class LiveBusesState extends Equatable {
  const LiveBusesState({
    this.status = LiveBusesStatus.idle,
    this.variantId,
    this.buses = const [],
    this.lastEventAt,
    this.errorMessage,
  });

  final LiveBusesStatus status;
  final int? variantId;
  final List<LiveBus> buses;
  final DateTime? lastEventAt;
  final String? errorMessage;

  @override
  List<Object?> get props => [
        status,
        variantId,
        buses,
        lastEventAt,
        errorMessage,
      ];
}
