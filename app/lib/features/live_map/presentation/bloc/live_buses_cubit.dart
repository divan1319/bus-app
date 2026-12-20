import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../domain/entities/live_bus.dart';
import '../../domain/repositories/live_buses_repository.dart';
import 'live_buses_state.dart';

export 'live_buses_state.dart';

/// Subscribes to live bus SSE streams for a single active route variant.
///
/// Guarantees that the previous [StreamSubscription] is cancelled whenever
/// switching variants, clearing, or closing the cubit.
class LiveBusesCubit extends Cubit<LiveBusesState> {
  LiveBusesCubit({
    required this._repository,
    DateTime Function()? clock,
  })  : _clock = clock ?? DateTime.now,
        super(const LiveBusesState());

  final LiveBusesRepository _repository;
  final DateTime Function() _clock;

  StreamSubscription<List<LiveBus>>? _subscription;
  int _generation = 0;

  Future<void> watchVariant(int variantId) async {
    if (state.variantId == variantId &&
        (state.status == LiveBusesStatus.connecting ||
            state.status == LiveBusesStatus.live)) {
      return;
    }

    await _cancelSubscription();
    final generation = ++_generation;

    emit(
      LiveBusesState(
        status: LiveBusesStatus.connecting,
        variantId: variantId,
      ),
    );

    _subscription = _repository.watchVariant(variantId).listen(
      (buses) {
        if (isClosed || generation != _generation) return;
        emit(
          LiveBusesState(
            status: LiveBusesStatus.live,
            variantId: variantId,
            buses: buses,
            lastEventAt: _clock(),
          ),
        );
      },
      onError: (Object error) {
        if (isClosed || generation != _generation) return;
        emit(
          LiveBusesState(
            status: LiveBusesStatus.error,
            variantId: variantId,
            errorMessage: error is Failure
                ? error.message
                : 'Se perdió la conexión en tiempo real.',
          ),
        );
      },
      onDone: () {
        if (isClosed || generation != _generation) return;
        if (state.status == LiveBusesStatus.connecting) {
          emit(
            LiveBusesState(
              status: LiveBusesStatus.live,
              variantId: variantId,
              buses: const [],
              lastEventAt: _clock(),
            ),
          );
        }
      },
    );
  }

  Future<void> clear() async {
    _generation++;
    await _cancelSubscription();
    if (!isClosed) {
      emit(const LiveBusesState());
    }
  }

  Future<void> _cancelSubscription() async {
    final sub = _subscription;
    _subscription = null;
    await sub?.cancel();
  }

  @override
  Future<void> close() async {
    _generation++;
    await _subscription?.cancel();
    _subscription = null;
    return super.close();
  }
}
