import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/map/flutter_map_adapter.dart';
import '../../../../core/map/map_models.dart';
import '../bloc/live_buses_cubit.dart';

/// Isolated live bus overlay rendered inside [MapAdapter.liveBusLayerBuilder].
///
/// Owns a 1-second [Timer.periodic] (cancelled in [dispose]) so freshness
/// labels (`"hace Xs"`) tick live without rebuilding the base `TileLayer` or
/// `PolylineLayer`.
class LiveBusesLayer extends StatefulWidget {
  const LiveBusesLayer({
    super.key,
    required this.busColor,
    required this.routeLabel,
    this.onBusTap,
    this.clock,
  });

  final Color busColor;
  final String routeLabel;
  final ValueChanged<LiveBusMarker>? onBusTap;
  final DateTime Function()? clock;

  @override
  State<LiveBusesLayer> createState() => _LiveBusesLayerState();
}

class _LiveBusesLayerState extends State<LiveBusesLayer> {
  Timer? _freshnessTimer;
  late DateTime _now;

  DateTime _currentTime() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _now = _currentTime();
    _freshnessTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = _currentTime();
      });
    });
  }

  @override
  void dispose() {
    _freshnessTimer?.cancel();
    _freshnessTimer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LiveBusesCubit, LiveBusesState>(
      builder: (context, state) {
        if (state.buses.isEmpty) {
          return const SizedBox.shrink();
        }

        final nowUtc = _now.toUtc();
        final markers = state.buses.map((bus) {
          final elapsedSeconds =
              nowUtc.difference(bus.updatedAt.toUtc()).inSeconds;
          final freshnessSeconds = elapsedSeconds < 0 ? 0 : elapsedSeconds;
          return LiveBusMarker(
            id: bus.sessionId,
            position: GeoPoint(lat: bus.lat, lng: bus.lng),
            color: widget.busColor,
            label: widget.routeLabel,
            headingDegrees: bus.heading,
            freshnessSeconds: freshnessSeconds,
            reportCount: bus.reportCount,
            confidence: bus.confidence.score,
          );
        }).toList(growable: false);

        return FlutterMapLiveBusLayer(
          markers: markers,
          onBusTap: widget.onBusTap,
        );
      },
    );
  }
}
