import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/network/backoff_policy.dart';
import '../../domain/entities/live_bus.dart';
import '../../domain/repositories/live_buses_repository.dart';
import 'live_buses_state.dart';

export 'live_buses_state.dart';

/// Subscribes to live bus SSE streams for a single active route variant with
/// bounded exponential backoff reconnection.
///
/// Guarantees that the previous [StreamSubscription] and reconnect [Timer] are
/// cancelled whenever switching variants, clearing, or closing the cubit.
class LiveBusesCubit extends Cubit<LiveBusesState> {
  LiveBusesCubit({
    required this._repository,
    BackoffPolicy? backoffPolicy,
    DateTime Function()? clock,
  })  : _backoffPolicy = backoffPolicy ?? BackoffPolicy(),
        _clock = clock ?? DateTime.now,
        super(const LiveBusesState());

  final LiveBusesRepository _repository;
  final BackoffPolicy _backoffPolicy;
  final DateTime Function() _clock;

  StreamSubscription<List<LiveBus>>? _subscription;
  Timer? _reconnectTimer;
  int _generation = 0;

  Future<void> watchVariant(int variantId) async {
    if (state.variantId == variantId &&
        (state.status == LiveBusesStatus.connecting ||
            state.status == LiveBusesStatus.live ||
            state.status == LiveBusesStatus.reconnecting)) {
      return;
    }

    _cancelReconnectTimer();
    await _cancelSubscription();
    final generation = ++_generation;

    emit(
      LiveBusesState(
        status: LiveBusesStatus.connecting,
        variantId: variantId,
      ),
    );

    _subscribe(variantId, generation);
  }

  void _subscribe(int variantId, int generation) {
    _subscription = _repository.watchVariant(variantId).listen(
      (buses) {
        if (isClosed || generation != _generation) return;
        _cancelReconnectTimer();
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
        final message = error is Failure
            ? error.message
            : 'Se perdió la conexión en tiempo real.';
        _scheduleReconnect(variantId, generation, message);
      },
      onDone: () {
        if (isClosed || generation != _generation) return;
        _scheduleReconnect(
          variantId,
          generation,
          'Se cerró la conexión en tiempo real.',
        );
      },
    );
  }

  void _scheduleReconnect(int variantId, int generation, String errorMessage) {
    _cancelReconnectTimer();
    final nextAttempt = state.reconnectAttempt + 1;
    final preservedBuses = state.variantId == variantId ? state.buses : const <LiveBus>[];
    final lastEventAt = state.variantId == variantId ? state.lastEventAt : null;

    emit(
      LiveBusesState(
        status: LiveBusesStatus.reconnecting,
        variantId: variantId,
        buses: preservedBuses,
        lastEventAt: lastEventAt,
        errorMessage: errorMessage,
        reconnectAttempt: nextAttempt,
      ),
    );

    final delay = _backoffPolicy.delayForAttempt(nextAttempt);
    _reconnectTimer = Timer(delay, () async {
      if (isClosed || generation != _generation) return;
      await _cancelSubscription();
      if (isClosed || generation != _generation) return;
      _subscribe(variantId, generation);
    });
  }

  Future<void> clear() async {
    _generation++;
    _cancelReconnectTimer();
    await _cancelSubscription();
    if (!isClosed) {
      emit(const LiveBusesState());
    }
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> _cancelSubscription() async {
    final sub = _subscription;
    _subscription = null;
    await sub?.cancel();
  }

  @override
  Future<void> close() async {
    _generation++;
    _cancelReconnectTimer();
    await _subscription?.cancel();
    _subscription = null;
    return super.close();
  }
}
