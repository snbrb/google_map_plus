import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

/// An independent implementation of the Web Mercator vertical axis, using the
/// tangent half-angle form:
///
/// ```
/// y = 0.5 - ln(tan(pi/4 + lat/2)) / (2 * pi)
/// ```
///
/// This is mathematically equivalent to the sine log-ratio form the package
/// uses, but arrives there by a different route. Agreement between the two is
/// therefore genuine evidence rather than the test simply restating the
/// implementation.
double _oracleY(double latitudeDegrees) =>
    0.5 -
    math.log(math.tan(math.pi / 4.0 + latitudeDegrees * math.pi / 360.0)) /
        (2.0 * math.pi);

void main() {
  const projection = WebMercatorProjection();

  group('toMapPosition — exact anchors', () {
    test('the origin sits at the centre of the map', () {
      final position = projection.toMapPosition(0, 0);
      expect(position.x, 0.5);
      expect(position.y, 0.5);
    });

    test('longitude -180 and +180 sit on opposite edges of the map', () {
      expect(projection.toMapPosition(0, -180).x, 0.0);
      expect(projection.toMapPosition(0, 180).x, 1.0);
    });

    test('the latitude cut-off maps to the exact top and bottom edges', () {
      const limit = WebMercatorProjection.maximumLatitude;
      expect(projection.toMapPosition(limit, 0).y, closeTo(0.0, 1e-12));
      expect(projection.toMapPosition(-limit, 0).y, closeTo(1.0, 1e-12));
    });
  });

  group('toMapPosition — golden values', () {
    // Computed with the independent tangent half-angle formulation above.
    const goldens = <String, List<double>>{
      // name: [latitude, longitude, expectedX, expectedY]
      'London': [51.5074, -0.1278, 0.499645, 0.3325255226156182],
      'Sydney': [-33.8688, 151.2093, 0.9200258333333333, 0.6000922514587762],
      'New York': [40.7128, -74.0060, 0.2944277777777778, 0.37598079825800873],
      'Quito': [-0.1807, -78.4678, 0.2820338888888889, 0.5005019452765463],
      'Latitude 45': [45.0, 0.0, 0.5, 0.35972503691520497],
    };

    for (final entry in goldens.entries) {
      test('${entry.key} projects to its known map position', () {
        final position = projection.toMapPosition(
          entry.value[0],
          entry.value[1],
        );
        expect(position.x, closeTo(entry.value[2], 1e-12));
        expect(position.y, closeTo(entry.value[3], 1e-12));
      });
    }
  });

  group('toMapPosition — agreement with the independent oracle', () {
    test('matches across a full latitude sweep', () {
      for (var latitude = -85.0; latitude <= 85.0; latitude += 0.25) {
        final position = projection.toMapPosition(latitude, 0);
        expect(
          position.y,
          closeTo(_oracleY(latitude), 1e-12),
          reason: 'latitude $latitude',
        );
      }
    });
  });

  group('toMapPosition — range and stability', () {
    test('stays within [0, 1] across a dense lat/lng sweep', () {
      for (var latitude = -90.0; latitude <= 90.0; latitude += 1.0) {
        for (var longitude = -180.0; longitude <= 180.0; longitude += 5.0) {
          final position = projection.toMapPosition(latitude, longitude);
          expect(position.x, inInclusiveRange(0.0, 1.0));
          expect(position.y, inInclusiveRange(0.0, 1.0));
          expect(position.x.isFinite, isTrue);
          expect(position.y.isFinite, isTrue);
        }
      }
    });

    test('clamps the poles instead of producing infinity', () {
      for (final latitude in <double>[
        90,
        -90,
        89.9999,
        -89.9999,
        1000,
        -1000,
      ]) {
        final position = projection.toMapPosition(latitude, 0);
        expect(position.y.isFinite, isTrue, reason: 'latitude $latitude');
        expect(position.y, inInclusiveRange(0.0, 1.0));
      }
    });

    test('latitude increases northward means y decreases', () {
      var previousY = double.infinity;
      for (var latitude = -85.0; latitude <= 85.0; latitude += 1.0) {
        final y = projection.toMapPosition(latitude, 0).y;
        expect(y, lessThan(previousY), reason: 'latitude $latitude');
        previousY = y;
      }
    });

    test('wraps longitudes outside [-180, 180]', () {
      expect(
        projection.toMapPosition(0, 190).x,
        closeTo(projection.toMapPosition(0, -170).x, 1e-12),
      );
      expect(
        projection.toMapPosition(0, -190).x,
        closeTo(projection.toMapPosition(0, 170).x, 1e-12),
      );
      expect(projection.toMapPosition(0, 540).x, inInclusiveRange(0.0, 1.0));
    });
  });

  group('toGeoCoordinate', () {
    test('round-trips across a dense lat/lng sweep', () {
      for (var latitude = -85.0; latitude <= 85.0; latitude += 0.5) {
        for (var longitude = -180.0; longitude <= 180.0; longitude += 10.0) {
          final restored = projection.toGeoCoordinate(
            projection.toMapPosition(latitude, longitude),
          );
          expect(
            restored.latitude,
            closeTo(latitude, 1e-9),
            reason: 'latitude $latitude, longitude $longitude',
          );
          expect(
            restored.longitude,
            closeTo(longitude, 1e-9),
            reason: 'latitude $latitude, longitude $longitude',
          );
        }
      }
    });

    test('the centre of the map is the origin', () {
      final coordinate = projection.toGeoCoordinate(
        const MapPosition(0.5, 0.5),
      );
      expect(coordinate.latitude, closeTo(0.0, 1e-12));
      expect(coordinate.longitude, closeTo(0.0, 1e-12));
    });
  });

  group('mapSizeInPixels', () {
    test('is one tile at zoom 0 and doubles each level', () {
      expect(projection.mapSizeInPixels(0), 256.0);
      expect(projection.mapSizeInPixels(1), 512.0);
      expect(projection.mapSizeInPixels(10), 262144.0);
      expect(projection.mapSizeInPixels(20), 268435456.0);
    });

    test('supports the fractional zoom Google Maps reports mid-pinch', () {
      final size = projection.mapSizeInPixels(1.5);
      expect(size, greaterThan(projection.mapSizeInPixels(1)));
      expect(size, lessThan(projection.mapSizeInPixels(2)));
      expect(size, closeTo(256.0 * math.sqrt(2) * 2, 1e-9));
    });

    test('the origin lands at the centre pixel at any zoom', () {
      for (final zoom in <double>[0, 1, 5, 12, 20]) {
        final size = projection.mapSizeInPixels(zoom);
        final position = projection.toMapPosition(0, 0);
        expect(position.x * size, closeTo(size / 2, 1e-6));
        expect(position.y * size, closeTo(size / 2, 1e-6));
      }
    });
  });
}
