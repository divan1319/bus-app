import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../error/failure.dart';
import '../error/result.dart';
import 'location_service.dart';

/// [LocationService] implementation backed by `geolocator` and
/// `permission_handler`.
class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<LocationPermissionStatus> checkPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationPermissionStatus.serviceDisabled;
    }

    final status = await ph.Permission.locationWhenInUse.status;
    return _mapPermissionStatus(status);
  }

  @override
  Future<LocationPermissionStatus> requestPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationPermissionStatus.serviceDisabled;
    }

    final status = await ph.Permission.locationWhenInUse.request();
    return _mapPermissionStatus(status);
  }

  @override
  Future<Result<LocationPoint>> getCurrentPosition() async {
    try {
      final permission = await checkPermission();
      if (permission == LocationPermissionStatus.serviceDisabled) {
        return const Err(
          PermissionFailure(
            message: 'Activa el GPS del dispositivo para obtener tu ubicación.',
            code: 'service_disabled',
          ),
        );
      }
      if (permission != LocationPermissionStatus.granted) {
        return Err(
          PermissionFailure(
            message: permission == LocationPermissionStatus.permanentlyDenied
                ? 'Permiso de ubicación denegado permanentemente. Habilítalo en Ajustes.'
                : 'Se requiere permiso de ubicación para continuar.',
            code: permission == LocationPermissionStatus.permanentlyDenied
                ? 'permission_permanently_denied'
                : 'permission_denied',
          ),
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      return Success(_toLocationPoint(position));
    } on TimeoutException {
      try {
        final lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null) {
          return Success(_toLocationPoint(lastKnown));
        }
      } on Object {
        // Fall through to timeout error below.
      }
      return const Err(
        UnknownFailure(
          message: 'No se pudo obtener tu ubicación actual a tiempo.',
          code: 'location_timeout',
        ),
      );
    } on LocationServiceDisabledException {
      return const Err(
        PermissionFailure(
          message: 'Activa el GPS del dispositivo para obtener tu ubicación.',
          code: 'service_disabled',
        ),
      );
    } on PermissionDeniedException {
      return const Err(PermissionFailure());
    } on Object catch (error) {
      return Err(UnknownFailure(message: error.toString()));
    }
  }

  @override
  Stream<LocationPoint> positionStream({int distanceFilterMeters = 15}) {
    final settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: distanceFilterMeters,
    );

    return Geolocator.getPositionStream(locationSettings: settings)
        .map(_toLocationPoint);
  }

  @override
  Future<bool> openAppSettings() => ph.openAppSettings();

  LocationPermissionStatus _mapPermissionStatus(ph.PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return LocationPermissionStatus.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return LocationPermissionStatus.permanentlyDenied;
    }
    return LocationPermissionStatus.denied;
  }

  LocationPoint _toLocationPoint(Position position) => LocationPoint(
        lat: position.latitude,
        lng: position.longitude,
        accuracyMeters: position.accuracy.isFinite ? position.accuracy : null,
        speedMps: position.speed.isFinite && position.speed >= 0
            ? position.speed
            : null,
        headingDegrees: position.heading.isFinite &&
                position.heading >= 0 &&
                position.heading <= 360
            ? position.heading
            : null,
        timestamp: position.timestamp,
      );
}
