import 'package:flutter/foundation.dart';

/// Runtime configuration loaded from `--dart-define` compile-time constants.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    this.tileUrl = defaultTileUrl,
    this.userAgentPackageName = defaultUserAgentPackageName,
    this.defaultCenterLat = sanSalvadorLat,
    this.defaultCenterLng = sanSalvadorLng,
    this.defaultZoom = sanSalvadorZoom,
    this.connectTimeout = const Duration(seconds: 10),
    this.receiveTimeout = const Duration(seconds: 15),
  });

  /// Creates an [AppConfig] from `--dart-define` values with safe platform
  /// defaults for local development and widget tests.
  factory AppConfig.fromEnvironment() {
    const definedApiBaseUrl = String.fromEnvironment('API_BASE_URL');
    const definedTileUrl = String.fromEnvironment(
      'TILE_URL',
      defaultValue: defaultTileUrl,
    );

    final resolvedApiBaseUrl = definedApiBaseUrl.isNotEmpty
        ? definedApiBaseUrl
        : _defaultApiBaseUrl();

    return AppConfig(
      apiBaseUrl: resolvedApiBaseUrl,
      tileUrl: definedTileUrl,
    );
  }

  static const String defaultTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String defaultUserAgentPackageName = 'org.busapp.commuter';
  static const double sanSalvadorLat = 13.6929;
  static const double sanSalvadorLng = -89.2182;
  static const double sanSalvadorZoom = 13.5;

  final String apiBaseUrl;
  final String tileUrl;
  final String userAgentPackageName;
  final double defaultCenterLat;
  final double defaultCenterLng;
  final double defaultZoom;
  final Duration connectTimeout;
  final Duration receiveTimeout;

  static String _defaultApiBaseUrl() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }
}
