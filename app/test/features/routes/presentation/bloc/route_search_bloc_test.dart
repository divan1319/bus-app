import 'package:bus_app_commuter/core/error/result.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/place_result.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_suggestion.dart';
import 'package:bus_app_commuter/features/routes/domain/entities/route_variant.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/search_direct_routes.dart';
import 'package:bus_app_commuter/features/routes/domain/usecases/search_places.dart';
import 'package:bus_app_commuter/features/routes/presentation/bloc/route_search_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSearchPlaces extends Mock implements SearchPlaces {}

class _MockSearchDirectRoutes extends Mock implements SearchDirectRoutes {}

void main() {
  late _MockSearchPlaces searchPlaces;
  late _MockSearchDirectRoutes searchDirectRoutes;

  setUp(() {
    searchPlaces = _MockSearchPlaces();
    searchDirectRoutes = _MockSearchDirectRoutes();
  });

  test('debounces place search queries and swaps origin/destination', () async {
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
      () => searchDirectRoutes(
        origLat: any(named: 'origLat'),
        origLng: any(named: 'origLng'),
        destLat: any(named: 'destLat'),
        destLng: any(named: 'destLng'),
        radiusMeters: any(named: 'radiusMeters'),
      ),
    ).thenAnswer(
      (_) async => const Success([
        RouteSuggestion(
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
        ),
      ]),
    );

    final bloc = RouteSearchBloc(
      searchPlaces: searchPlaces,
      searchDirectRoutes: searchDirectRoutes,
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

    bloc.add(const SearchOriginDestinationSwapped());
    await pumpEventQueue();

    expect(bloc.state.origin?.label, 'Salvador del Mundo');
    expect(bloc.state.destination?.label, 'Hospital Rosales');
    verify(
      () => searchDirectRoutes(
        origLat: dest.lat,
        origLng: dest.lng,
        destLat: origin.lat,
        destLng: origin.lng,
      ),
    ).called(1);

    await bloc.close();
  });
}
