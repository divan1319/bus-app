import 'package:bus_app_commuter/core/error/result.dart';
import 'package:bus_app_commuter/core/map/map_models.dart';
import 'package:bus_app_commuter/features/routes/data/dtos/route_dtos.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/place_result.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_search_bundle.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_suggestion.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_transfer_suggestion.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_variant.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/search_direct_routes.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/search_places.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/search_routes.dart';
import 'package:bus_app_commuter/features/routes/presentation/bloc/route_search_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSearchPlaces extends Mock implements SearchPlaces {}

class _MockSearchDirectRoutes extends Mock implements SearchDirectRoutes {}

class _MockSearchRoutes extends Mock implements SearchRoutes {}

void main() {
  late _MockSearchPlaces searchPlaces;
  late _MockSearchDirectRoutes searchDirectRoutes;
  late _MockSearchRoutes searchRoutes;

  setUp(() {
    searchPlaces = _MockSearchPlaces();
    searchDirectRoutes = _MockSearchDirectRoutes();
    searchRoutes = _MockSearchRoutes();
  });

  group('RouteDtos.parseRouteSearchBundle', () {
    test('parses direct results and 1-transfer suggestions', () {
      final result = RouteDtos.parseRouteSearchBundle(<String, dynamic>{
        'results': <dynamic>[],
        'transfers': <dynamic>[
          <String, dynamic>{
            'first_leg': <String, dynamic>{
              'variant_id': 1,
              'route_id': 1,
              'route_code': '42',
              'route_name': 'Centro - Salvador del Mundo',
              'color_hex': '#1D4ED8',
              'direction': 'outbound',
              'label': 'Hacia Salvador del Mundo',
              'origin_walk_meters': 120,
              'destination_walk_meters': 0,
              'total_walk_meters': 120,
              'origin_fraction': 0.1,
              'destination_fraction': 0.7,
            },
            'second_leg': <String, dynamic>{
              'variant_id': 4,
              'route_id': 2,
              'route_code': '101D',
              'route_name': 'Metrocentro - Santa Tecla',
              'color_hex': '#0F766E',
              'direction': 'outbound',
              'label': 'Hacia Santa Tecla',
              'origin_walk_meters': 0,
              'destination_walk_meters': 80,
              'total_walk_meters': 80,
              'origin_fraction': 0.2,
              'destination_fraction': 0.9,
            },
            'transfer_point': <String, dynamic>{
              'name': 'Salvador del Mundo',
              'lat': 13.7013,
              'lng': -89.2244,
            },
            'origin_walk_meters': 120,
            'transfer_walk_meters': 95,
            'destination_walk_meters': 80,
            'total_walk_meters': 295,
          },
        ],
      });

      expect(result.isSuccess, isTrue);
      final bundle = result.dataOrNull!;
      expect(bundle.direct, isEmpty);
      expect(bundle.transfers.length, 1);
      final transfer = bundle.transfers.first;
      expect(transfer.firstLeg.routeCode, '42');
      expect(transfer.secondLeg.routeCode, '101D');
      expect(transfer.transferPointName, 'Salvador del Mundo');
      expect(transfer.totalWalkMeters, 295);
    });

    test('stays backward-compatible when transfers key is omitted', () {
      final result = RouteDtos.parseRouteSearchBundle(<String, dynamic>{
        'results': <dynamic>[
          <String, dynamic>{
            'variant_id': 1,
            'route_id': 1,
            'route_code': '42',
            'route_name': 'Centro - Salvador del Mundo',
            'color_hex': '#1D4ED8',
            'direction': 'outbound',
            'label': 'Hacia Salvador del Mundo',
            'origin_walk_meters': 40,
            'destination_walk_meters': 60,
            'total_walk_meters': 100,
            'origin_fraction': 0.2,
            'destination_fraction': 0.8,
          },
        ],
      });

      expect(result.isSuccess, isTrue);
      final bundle = result.dataOrNull!;
      expect(bundle.direct.length, 1);
      expect(bundle.transfers, isEmpty);
    });
  });

  test('debounces place search queries, loads transfers, and swaps origin/destination',
      () async {
    const firstLeg = RouteSuggestion(
      variantId: 1,
      routeId: 1,
      routeCode: '42',
      routeName: 'Centro - Salvador del Mundo',
      colorHex: '#1D4ED8',
      direction: RouteDirection.outbound,
      label: 'Hacia Salvador del Mundo',
      originWalkMeters: 40,
      destinationWalkMeters: 60,
      totalWalkMeters: 100,
      originFraction: 0.2,
      destinationFraction: 0.8,
    );
    const secondLeg = RouteSuggestion(
      variantId: 4,
      routeId: 2,
      routeCode: '101D',
      routeName: 'Metrocentro - Santa Tecla',
      colorHex: '#0F766E',
      direction: RouteDirection.outbound,
      label: 'Hacia Santa Tecla',
      originWalkMeters: 0,
      destinationWalkMeters: 80,
      totalWalkMeters: 80,
      originFraction: 0.2,
      destinationFraction: 0.9,
    );

    when(() => searchPlaces(any())).thenAnswer(
      (_) async => const Success([
        PlaceResult(
          id: 1,
          source: 'poi',
          name: 'Hospital Rosales',
          category: 'hospital',
          lat: 13.7001,
          lng: -89.2063,
        ),
      ]),
    );
    when(
      () => searchRoutes(
        origLat: any(named: 'origLat'),
        origLng: any(named: 'origLng'),
        destLat: any(named: 'destLat'),
        destLng: any(named: 'destLng'),
        radiusMeters: any(named: 'radiusMeters'),
        includeTransfers: any(named: 'includeTransfers'),
      ),
    ).thenAnswer(
      (_) async => const Success(
        RouteSearchBundle(
          direct: [firstLeg],
          transfers: [
            RouteTransferSuggestion(
              firstLeg: firstLeg,
              secondLeg: secondLeg,
              transferPointName: 'Salvador del Mundo',
              transferPoint: GeoPoint(lat: 13.7013, lng: -89.2244),
              originWalkMeters: 40,
              transferWalkMeters: 90,
              destinationWalkMeters: 80,
              totalWalkMeters: 210,
            ),
          ],
        ),
      ),
    );

    final bloc = RouteSearchBloc(
      searchPlaces: searchPlaces,
      searchDirectRoutes: searchDirectRoutes,
      searchRoutes: searchRoutes,
      debounceDuration: const Duration(milliseconds: 50),
    );

    bloc.add(
      const SearchQueryChanged(query: 'Ho', target: SearchTarget.origin),
    );
    bloc.add(
      const SearchQueryChanged(query: 'Hos', target: SearchTarget.origin),
    );
    bloc.add(
      const SearchQueryChanged(query: 'Hosp', target: SearchTarget.origin),
    );

    await Future<void>.delayed(const Duration(milliseconds: 120));
    await pumpEventQueue();

    verify(() => searchPlaces('Hosp')).called(1);
    verifyNever(() => searchPlaces('Ho'));
    verifyNever(() => searchPlaces('Hos'));

    const origin = PlaceResult(
      id: 1,
      source: 'poi',
      name: 'Hospital Rosales',
      category: 'hospital',
      lat: 13.7001,
      lng: -89.2063,
    );
    const dest = PlaceResult(
      id: 2,
      source: 'poi',
      name: 'Salvador del Mundo',
      category: 'plaza',
      lat: 13.7013,
      lng: -89.2244,
    );

    bloc.add(
      const SearchPlaceSelected(place: origin, target: SearchTarget.origin),
    );
    bloc.add(
      const SearchPlaceSelected(place: dest, target: SearchTarget.destination),
    );
    await pumpEventQueue();

    expect(bloc.state.suggestions.length, 1);
    expect(bloc.state.transfers.length, 1);
    expect(bloc.state.transfers.first.transferPointName, 'Salvador del Mundo');

    bloc.add(const SearchOriginDestinationSwapped());
    await pumpEventQueue();

    expect(bloc.state.origin?.label, 'Salvador del Mundo');
    expect(bloc.state.destination?.label, 'Hospital Rosales');
    verify(
      () => searchRoutes(
        origLat: dest.lat,
        origLng: dest.lng,
        destLat: origin.lat,
        destLng: origin.lng,
      ),
    ).called(1);

    await bloc.close();
  });
}
