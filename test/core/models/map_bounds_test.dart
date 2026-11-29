import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

void main() {
  const projection = WebMercatorProjection();

  GeoViewport viewport({
    required double west,
    required double east,
    double south = -10,
    double north = 10,
    double zoom = 5,
  }) =>
      GeoViewport(
        southWest: GeoCoordinate(south, west),
        northEast: GeoCoordinate(north, east),
        zoom: zoom,
      );

  group('fromViewport', () {
    test('projects an ordinary viewport onto the map', () {
      final bounds = MapBounds.fromViewport(
        viewport(west: -90, east: 90, south: -45, north: 45),
        projection,
      );

      expect(bounds.minX, closeTo(0.25, 1e-12));
      expect(bounds.maxX, closeTo(0.75, 1e-12));
      expect(bounds.isWrappedAcrossAntimeridian, isFalse);
      // North is the smaller y, because y grows downward.
      expect(bounds.minY, lessThan(bounds.maxY));
      expect(bounds.minY, closeTo(0.35972503691520497, 1e-12));
    });

    test('keeps a west edge east of the east edge, marking it wrapped', () {
      final bounds = MapBounds.fromViewport(
        viewport(west: 170, east: -170),
        projection,
      );

      expect(bounds.isWrappedAcrossAntimeridian, isTrue);
      expect(bounds.minX, greaterThan(bounds.maxX));
      expect(bounds.width, closeTo(20 / 360, 1e-12));
    });

    test('repairs latitudes supplied the wrong way round', () {
      final upsideDown = GeoViewport(
        southWest: const GeoCoordinate(45, -10),
        northEast: const GeoCoordinate(-45, 10),
        zoom: 5,
      );
      final bounds = MapBounds.fromViewport(upsideDown, projection);

      expect(bounds.minY, lessThan(bounds.maxY));
      expect(bounds.height, greaterThan(0));
    });

    test('a whole-world viewport covers the whole map', () {
      final bounds = MapBounds.fromViewport(
        viewport(
          west: -180,
          east: 180,
          south: -WebMercatorProjection.maximumLatitude,
          north: WebMercatorProjection.maximumLatitude,
        ),
        projection,
      );

      expect(bounds.minX, 0.0);
      expect(bounds.maxX, 1.0);
      expect(bounds.width, 1.0);
      expect(bounds.isWrappedAcrossAntimeridian, isFalse);
    });
  });

  group('contains — ordinary bounds', () {
    const bounds = MapBounds(minX: 0.2, minY: 0.3, maxX: 0.8, maxY: 0.7);

    test('accepts an interior position', () {
      expect(bounds.contains(0.5, 0.5), isTrue);
    });

    test('treats every edge as inclusive', () {
      expect(bounds.contains(0.2, 0.5), isTrue);
      expect(bounds.contains(0.8, 0.5), isTrue);
      expect(bounds.contains(0.5, 0.3), isTrue);
      expect(bounds.contains(0.5, 0.7), isTrue);
      expect(bounds.contains(0.2, 0.3), isTrue);
      expect(bounds.contains(0.8, 0.7), isTrue);
    });

    test('rejects positions outside on each axis', () {
      expect(bounds.contains(0.1, 0.5), isFalse);
      expect(bounds.contains(0.9, 0.5), isFalse);
      expect(bounds.contains(0.5, 0.2), isFalse);
      expect(bounds.contains(0.5, 0.8), isFalse);
    });
  });

  group('contains — wrapped bounds', () {
    // Longitudes 170 to -170: x from 0.9722 round past 1.0 to 0.0278.
    final bounds = MapBounds.fromViewport(
      viewport(west: 170, east: -170),
      projection,
    );
    final y = projection.toMapPosition(0, 0).y;

    double x(double longitude) => projection.toMapPosition(0, longitude).x;

    test('accepts longitudes on both sides of the antimeridian', () {
      expect(bounds.contains(x(175), y), isTrue);
      expect(bounds.contains(x(180), y), isTrue);
      expect(bounds.contains(x(-180), y), isTrue);
      expect(bounds.contains(x(-175), y), isTrue);
      expect(bounds.contains(x(170), y), isTrue);
      expect(bounds.contains(x(-170), y), isTrue);
    });

    test('rejects the whole rest of the map', () {
      for (final longitude in <double>[0, 45, -45, 90, -90, 160, -160]) {
        expect(
          bounds.contains(x(longitude), y),
          isFalse,
          reason: 'longitude $longitude should be outside',
        );
      }
    });

    test('still applies the vertical test', () {
      expect(bounds.contains(x(175), 0.95), isFalse);
    });
  });

  group('expanded', () {
    test('grows every side and leaves the centre where it was', () {
      const bounds = MapBounds(minX: 0.4, minY: 0.4, maxX: 0.6, maxY: 0.6);
      final grown = bounds.expanded(byX: 0.05, byY: 0.05);

      expect(grown.minX, closeTo(0.35, 1e-12));
      expect(grown.maxX, closeTo(0.65, 1e-12));
      expect(grown.minY, closeTo(0.35, 1e-12));
      expect(grown.maxY, closeTo(0.65, 1e-12));
    });

    test('growing by nothing changes nothing', () {
      const bounds = MapBounds(minX: 0.4, minY: 0.4, maxX: 1.0, maxY: 0.6);
      expect(bounds.expanded(byX: 0, byY: 0), bounds);
    });

    test('clamps the vertical axis rather than wrapping it', () {
      const bounds = MapBounds(minX: 0.4, minY: 0.02, maxX: 0.6, maxY: 0.98);
      final grown = bounds.expanded(byX: 0, byY: 0.1);

      expect(grown.minY, 0.0);
      expect(grown.maxY, 1.0);
    });

    test('wraps the horizontal axis past the eastern edge', () {
      const bounds = MapBounds(minX: 0.9, minY: 0.4, maxX: 0.98, maxY: 0.6);
      final grown = bounds.expanded(byX: 0.05, byY: 0);

      expect(grown.isWrappedAcrossAntimeridian, isTrue);
      expect(grown.minX, closeTo(0.85, 1e-12));
      expect(grown.maxX, closeTo(0.03, 1e-12));
      expect(grown.width, closeTo(0.18, 1e-12));
    });

    test('wraps the horizontal axis past the western edge', () {
      const bounds = MapBounds(minX: 0.02, minY: 0.4, maxX: 0.1, maxY: 0.6);
      final grown = bounds.expanded(byX: 0.05, byY: 0);

      expect(grown.isWrappedAcrossAntimeridian, isTrue);
      expect(grown.minX, closeTo(0.97, 1e-12));
      expect(grown.maxX, closeTo(0.15, 1e-12));
    });

    test('grows an already-wrapped rectangle on both ends', () {
      const bounds = MapBounds(minX: 0.95, minY: 0.4, maxX: 0.05, maxY: 0.6);
      final grown = bounds.expanded(byX: 0.02, byY: 0);

      expect(grown.isWrappedAcrossAntimeridian, isTrue);
      expect(grown.minX, closeTo(0.93, 1e-12));
      expect(grown.maxX, closeTo(0.07, 1e-12));
      expect(grown.width, closeTo(0.14, 1e-12));
    });

    test('clamps to the whole map instead of overlapping itself', () {
      const bounds = MapBounds(minX: 0.3, minY: 0.4, maxX: 0.9, maxY: 0.6);
      final grown = bounds.expanded(byX: 0.3, byY: 0);

      expect(grown.minX, 0.0);
      expect(grown.maxX, 1.0);
      expect(grown.width, 1.0);
      expect(grown.isWrappedAcrossAntimeridian, isFalse);
      expect(grown.contains(0.0, 0.5), isTrue);
      expect(grown.contains(1.0, 0.5), isTrue);
    });

    test('never loses a position that was already inside', () {
      const bounds = MapBounds(minX: 0.9, minY: 0.4, maxX: 0.05, maxY: 0.6);
      final grown = bounds.expanded(byX: 0.03, byY: 0.03);

      for (var x = 0.0; x <= 1.0; x += 0.001) {
        for (final y in <double>[0.4, 0.5, 0.6]) {
          if (bounds.contains(x, y)) {
            expect(
              grown.contains(x, y),
              isTrue,
              reason: 'expanding dropped ($x, $y)',
            );
          }
        }
      }
    });
  });

  group('value semantics', () {
    test('compares by value', () {
      const first = MapBounds(minX: 0.1, minY: 0.2, maxX: 0.3, maxY: 0.4);
      const second = MapBounds(minX: 0.1, minY: 0.2, maxX: 0.3, maxY: 0.4);
      const other = MapBounds(minX: 0.1, minY: 0.2, maxX: 0.3, maxY: 0.5);

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(other));
    });
  });
}
