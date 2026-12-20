import '../entities/live_bus.dart';

/// Contract for streaming active buses along a route variant.
abstract interface class LiveBusesRepository {
  Stream<List<LiveBus>> watchVariant(int variantId);
}
