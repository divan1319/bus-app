import 'package:bus_app_commuter/core/error/failure.dart';
import 'package:bus_app_commuter/core/map/map_models.dart';
import 'package:bus_app_commuter/features/routes/data/dtos/route_dtos.dart';
import 'package:bus_app_commuter/features/routes/data/mappers/geojson_mapper.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/bus_stop.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GeoJsonMapper.parseLineString', () {
    test('swaps GeoJSON [lng, lat] coordinates to GeoPoint(lat, lng)', () {
      final result = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'LineString',
        'coordinates': [
          [-89.2182, 13.6970],
          [-89.2240, 13.6985],
          [-89.2310, 13.7012],
        ],
      });

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull, const [
        GeoPoint(lat: 13.6970, lng: -89.2182),
        GeoPoint(lat: 13.6985, lng: -89.2240),
        GeoPoint(lat: 13.7012, lng: -89.2310),
      ]);
    });

    test('returns ValidationFailure for non-LineString geometry', () {
      final result = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'Point',
        'coordinates': [-89.2182, 13.6970],
      });

      expect(result.isErr, isTrue);
      expect(result.failureOrNull, isA<ValidationFailure>());
    });

    test('returns ValidationFailure when fewer than 2 coordinates exist', () {
      final emptyResult = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'LineString',
        'coordinates': <dynamic>[],
      });
      final singleResult = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'LineString',
        'coordinates': [
          [-89.2182, 13.6970],
        ],
      });

      expect(emptyResult.failureOrNull, isA<ValidationFailure>());
      expect(singleResult.failureOrNull, isA<ValidationFailure>());
    });

    test('returns ValidationFailure for out-of-range lat or lng', () {
      final badLat = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'LineString',
        'coordinates': [
          [-89.2182, 95.0],
          [-89.2240, 13.6985],
        ],
      });
      final badLng = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'LineString',
        'coordinates': [
          [-181.0, 13.6970],
          [-89.2240, 13.6985],
        ],
      });

      expect(badLat.failureOrNull, isA<ValidationFailure>());
      expect(badLng.failureOrNull, isA<ValidationFailure>());
    });

    test('returns ValidationFailure for non-numeric or NaN values', () {
      final nonNumeric = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'LineString',
        'coordinates': [
          ['-89.2182', 13.6970],
          [-89.2240, 13.6985],
        ],
      });
      final nanValue = GeoJsonMapper.parseLineString(<String, dynamic>{
        'type': 'LineString',
        'coordinates': [
          [-89.2182, double.nan],
          [-89.2240, 13.6985],
        ],
      });

      expect(nonNumeric.failureOrNull, isA<ValidationFailure>());
      expect(nanValue.failureOrNull, isA<ValidationFailure>());
    });
  });

  group('Stop ordering', () {
    test('sortStops orders stops by sequenceOrder ascending', () {
      final sorted = GeoJsonMapper.sortStops(const [
        BusStop(
          id: 3,
          sequenceOrder: 3,
          name: 'Hospital Rosales',
          referenceNote: '',
          lat: 13.7001,
          lng: -89.2063,
        ),
        BusStop(
          id: 1,
          sequenceOrder: 1,
          name: 'Plaza Gerardo Barrios',
          referenceNote: '',
          lat: 13.6970,
          lng: -89.1912,
        ),
        BusStop(
          id: 2,
          sequenceOrder: 2,
          name: 'Parque Bolívar',
          referenceNote: '',
          lat: 13.6980,
          lng: -89.1980,
        ),
      ]);

      expect(sorted.map((s) => s.sequenceOrder).toList(), [1, 2, 3]);
    });

    test('RouteDtos.parseVariantDetailResponse sorts stops and swaps coords', () {
      final result = RouteDtos.parseVariantDetailResponse(<String, dynamic>{
        'id': 1,
        'route_id': 1,
        'route_code': '42',
        'route_name': 'Centro - Salvador del Mundo',
        'color_hex': '#1D4ED8',
        'direction': 'outbound',
        'label': 'Hacia Salvador del Mundo',
        'is_active': true,
        'geometry': <String, dynamic>{
          'type': 'LineString',
          'coordinates': [
            [-89.2182, 13.6970],
            [-89.2240, 13.6985],
          ],
        },
        'stops': [
          <String, dynamic>{
            'id': 20,
            'sequence_order': 2,
            'name': 'Parque Cuscatlán',
            'reference_note': 'Alameda Roosevelt',
            'lat': 13.6990,
            'lng': -89.2070,
          },
          <String, dynamic>{
            'id': 10,
            'sequence_order': 1,
            'name': 'Hospital Rosales',
            'reference_note': 'Entrada principal',
            'lat': 13.7001,
            'lng': -89.2063,
          },
        ],
      });

      expect(result.isSuccess, isTrue);
      final detail = result.dataOrNull!;
      expect(detail.points.first, const GeoPoint(lat: 13.6970, lng: -89.2182));
      expect(detail.stops.map((s) => s.sequenceOrder).toList(), [1, 2]);
      expect(detail.stops.first.name, 'Hospital Rosales');
    });
  });
}
