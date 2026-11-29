import 'dart:math' as math;

import 'package:google_map_plus/google_map_plus_core.dart';

/// Real city coordinates used as the centres of dense clumps.
///
/// Real map data is not scattered evenly: it piles up where people are and
/// leaves oceans empty. Uniform random points are the easy case for any spatial
/// structure — every bucket ends up the same size and nothing degenerates — so
/// generating them would flatter the index and tell us nothing.
///
/// Using fixed, well-known coordinates also means a benchmark can point a
/// viewport at somewhere that definitely has data in it.
const cityCentres = <({String name, double latitude, double longitude})>[
  (name: 'London', latitude: 51.5074, longitude: -0.1278),
  (name: 'Paris', latitude: 48.8566, longitude: 2.3522),
  (name: 'Berlin', latitude: 52.5200, longitude: 13.4050),
  (name: 'Madrid', latitude: 40.4168, longitude: -3.7038),
  (name: 'Rome', latitude: 41.9028, longitude: 12.4964),
  (name: 'Istanbul', latitude: 41.0082, longitude: 28.9784),
  (name: 'Moscow', latitude: 55.7558, longitude: 37.6173),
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
  // Deliberately close to the antimeridian, so wrapped viewports have
  // something real to find.
  (name: 'Suva', latitude: -18.1416, longitude: 178.4419),
  (name: 'Apia', latitude: -13.8333, longitude: -171.7667),
];

/// Builds a deterministic dataset shaped like real geographic data.
///
/// [clusteredFraction] of the points land in a tight clump around one of
/// [cityCentres]; the rest are scattered across the globe as a sparse
/// background. The [seed] makes every run reproducible, so benchmark figures
/// are comparable between runs and a failing test can be replayed exactly.
List<ClusterPoint<int>> generatePoints({
  required int count,
  int seed = 20260829,
  double clusteredFraction = 0.85,
  double spreadInDegrees = 0.4,
}) {
  final random = math.Random(seed);

  return <ClusterPoint<int>>[
    for (var index = 0; index < count; index++)
      if (random.nextDouble() < clusteredFraction)
        _nearCity(
          cityCentres[random.nextInt(cityCentres.length)],
          random,
          index,
          spreadInDegrees,
        )
      else
        ClusterPoint<int>(
          id: 'p$index',
          latitude: random.nextDouble() * 160.0 - 80.0,
          longitude: random.nextDouble() * 360.0 - 180.0,
          data: index,
        ),
  ];
}

ClusterPoint<int> _nearCity(
  ({String name, double latitude, double longitude}) centre,
  math.Random random,
  int index,
  double spread,
) =>
    ClusterPoint<int>(
      id: 'p$index',
      latitude: (centre.latitude + (random.nextDouble() - 0.5) * spread)
          .clamp(-85.0, 85.0),
      longitude: _wrapLongitude(
        centre.longitude + (random.nextDouble() - 0.5) * spread,
      ),
      data: index,
    );

double _wrapLongitude(double longitude) {
  if (longitude >= -180.0 && longitude <= 180.0) {
    return longitude;
  }
  return (longitude + 180.0) % 360.0 - 180.0;
}
