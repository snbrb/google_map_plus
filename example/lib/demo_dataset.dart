import 'dart:math' as math;

import 'package:google_map_plus/google_map_plus.dart';

/// A made-up business, standing in for whatever the host application's own
/// model would be.
///
/// The clustering engine never looks inside this. It carries it through so a
/// tap on a cluster can hand back real objects rather than coordinates.
final class Store {
  const Store({
    required this.id,
    required this.name,
    required this.city,
    required this.rating,
  });

  final String id;
  final String name;
  final String city;
  final double rating;
}

/// Cities the generated stores cluster around.
///
/// Real map data piles up where people are and leaves oceans empty. Scattering
/// points uniformly would make clustering look better than it is, because every
/// grid cell would end up the same size.
const _cities = <({String name, double latitude, double longitude})>[
  (name: 'London', latitude: 51.5074, longitude: -0.1278),
  (name: 'Paris', latitude: 48.8566, longitude: 2.3522),
  (name: 'Berlin', latitude: 52.5200, longitude: 13.4050),
  (name: 'Madrid', latitude: 40.4168, longitude: -3.7038),
  (name: 'Rome', latitude: 41.9028, longitude: 12.4964),
  (name: 'Istanbul', latitude: 41.0082, longitude: 28.9784),
  (name: 'Cairo', latitude: 30.0444, longitude: 31.2357),
  (name: 'Lagos', latitude: 6.5244, longitude: 3.3792),
  (name: 'Johannesburg', latitude: -26.2041, longitude: 28.0473),
  (name: 'Dubai', latitude: 25.2048, longitude: 55.2708),
  (name: 'Mumbai', latitude: 19.0760, longitude: 72.8777),
  (name: 'Delhi', latitude: 28.6139, longitude: 77.2090),
  (name: 'Bangkok', latitude: 13.7563, longitude: 100.5018),
  (name: 'Singapore', latitude: 1.3521, longitude: 103.8198),
  (name: 'Shanghai', latitude: 31.2304, longitude: 121.4737),
  (name: 'Tokyo', latitude: 35.6762, longitude: 139.6503),
  (name: 'Seoul', latitude: 37.5665, longitude: 126.9780),
  (name: 'Sydney', latitude: -33.8688, longitude: 151.2093),
  (name: 'Auckland', latitude: -36.8485, longitude: 174.7633),
  (name: 'Los Angeles', latitude: 34.0522, longitude: -118.2437),
  (name: 'New York', latitude: 40.7128, longitude: -74.0060),
  (name: 'Mexico City', latitude: 19.4326, longitude: -99.1332),
  (name: 'Sao Paulo', latitude: -23.5505, longitude: -46.6333),
  (name: 'Buenos Aires', latitude: -34.6037, longitude: -58.3816),
  (name: 'Vancouver', latitude: 49.2827, longitude: -123.1207),
  // Either side of the antimeridian, so panning across it can be tried out.
  (name: 'Suva', latitude: -18.1416, longitude: 178.4419),
  (name: 'Apia', latitude: -13.8333, longitude: -171.7667),
];

const _streetNames = <String>[
  'High',
  'Market',
  'Station',
  'Bridge',
  'Church',
  'Mill',
  'Park',
  'Queen',
  'King',
  'Victoria',
  'Albert',
  'Union',
  'Water',
  'Castle',
  'Garden',
];

/// Builds [count] stores, deterministically.
///
/// The same [seed] always produces the same data, so switching dataset size and
/// switching back gives an identical map — which makes the numbers in the
/// overlay comparable between runs.
List<ClusterPoint<Store>> generateStores({
  required int count,
  int seed = 20260901,
}) {
  final random = math.Random(seed);
  final points = <ClusterPoint<Store>>[];

  for (var index = 0; index < count; index++) {
    // Most stores sit in a city; the rest are scattered as a rural background.
    final inCity = random.nextDouble() < 0.85;
    final city = _cities[random.nextInt(_cities.length)];

    final latitude = inCity
        ? (city.latitude + (random.nextDouble() - 0.5) * 0.45).clamp(
            -85.0,
            85.0,
          )
        : random.nextDouble() * 150.0 - 75.0;
    final longitude = inCity
        ? _wrapLongitude(city.longitude + (random.nextDouble() - 0.5) * 0.45)
        : random.nextDouble() * 360.0 - 180.0;

    final street = _streetNames[random.nextInt(_streetNames.length)];
    points.add(
      ClusterPoint<Store>(
        id: 'store-$index',
        latitude: latitude,
        longitude: longitude,
        data: Store(
          id: 'store-$index',
          name: '$street Street Store',
          city: inCity ? city.name : 'Outlying',
          rating: 3.0 + random.nextDouble() * 2.0,
        ),
      ),
    );
  }

  return points;
}

double _wrapLongitude(double longitude) {
  if (longitude >= -180.0 && longitude <= 180.0) {
    return longitude;
  }
  return (longitude + 180.0) % 360.0 - 180.0;
}
