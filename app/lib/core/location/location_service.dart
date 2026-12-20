import 'package:equatable/equatable.dart';

import '../error/result.dart';

/// Normalized location permission state decoupled from platform plugins.
enum LocationPermissionStatus {
  granted,
  denied,
  permanentlyDenied,
  serviceDisabled,
}

/// Immutable GPS sample decoupled from platform plugins.
class LocationPoint extends Equatable {
  const LocationPoint({
    required this.lat,
    required this.lng,
    required this.timestamp,
    this.accuracyMeters,
    this.speedMps,
    this.headingDegrees,
  });

  final double lat;
  final double lng;
  final double? accuracyMeters;
  final double? speedMps;
  final double? headingDegrees;
  final DateTime timestamp;

  @override
  List<Object?> get props => [
        lat,
        lng,
        accuracyMeters,
        speedMps,
        headingDegrees,
        timestamp,
      ];
}

/// Abstraction over device geolocation and runtime permission handling.
abstract interface class LocationService {
  Future<LocationPermissionStatus> checkPermission();

  Future<LocationPermissionStatus> requestPermission();

  Future<Result<LocationPoint>> getCurrentPosition();

  Stream<LocationPoint> positionStream({int distanceFilterMeters = 15});

  Future<bool> openAppSettings();
}
