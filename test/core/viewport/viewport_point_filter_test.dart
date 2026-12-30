import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

void main() {
  const filter = ViewportPointFilter();

  ({Float64List x, Float64List y}) arrays(List<List<double>> positions) => (
    x: Float64List.fromList([for (final p in positions) p[0]]),
    y: Float64List.fromList([for (final p in positions) p[1]]),
  );

  group('selectIndices', () {
    test('returns only the points inside the bounds', () {
      final points = arrays([
        [0.10, 0.50], // west of the bounds
        [0.30, 0.50], // inside
        [0.50, 0.50], // inside
        [0.90, 0.50], // east of the bounds
        [0.50, 0.10], // north of the bounds
        [0.50, 0.90], // south of the bounds
      ]);
      const bounds = MapBounds(minX: 0.2, minY: 0.2, maxX: 0.8, maxY: 0.8);

      final selected = filter.selectIndices(
        mapX: points.x,
        mapY: points.y,
        bounds: bounds,
      );

      expect(selected, <int>[1, 2]);
    });

    test('returns indices in ascending order', () {
      final random = math.Random(7);
      final x = Float64List(500);
      final y = Float64List(500);
      for (var index = 0; index < 500; index++) {
        x[index] = random.nextDouble();
        y[index] = random.nextDouble();
      }
      const bounds = MapBounds(minX: 0.2, minY: 0.2, maxX: 0.8, maxY: 0.8);

      final selected = filter.selectIndices(mapX: x, mapY: y, bounds: bounds);

      for (var i = 1; i < selected.length; i++) {
        expect(selected[i], greaterThan(selected[i - 1]));
      }
    });

    test('includes points sitting exactly on the boundary', () {
      final points = arrays([
        [0.2, 0.5],
        [0.8, 0.5],
        [0.5, 0.2],
        [0.5, 0.8],
        [0.2, 0.2],
        [0.8, 0.8],
      ]);
      const bounds = MapBounds(minX: 0.2, minY: 0.2, maxX: 0.8, maxY: 0.8);

      final selected = filter.selectIndices(
        mapX: points.x,
        mapY: points.y,
        bounds: bounds,
      );

      expect(selected, <int>[0, 1, 2, 3, 4, 5]);
    });

    test('returns an empty result rather than null when nothing matches', () {
      final points = arrays([
        [0.1, 0.1],
        [0.9, 0.9],
      ]);
      const bounds = MapBounds(minX: 0.4, minY: 0.4, maxX: 0.6, maxY: 0.6);

      final selected = filter.selectIndices(
        mapX: points.x,
        mapY: points.y,
        bounds: bounds,
      );

      expect(selected, isEmpty);
    });

    test('handles an empty dataset', () {
      final selected = filter.selectIndices(
        mapX: Float64List(0),
        mapY: Float64List(0),
        bounds: MapBounds.wholeMap,
      );
      expect(selected, isEmpty);
    });

    test('whole-map bounds keep every point', () {
      final random = math.Random(11);
      final x = Float64List(1000);
      final y = Float64List(1000);
      for (var index = 0; index < 1000; index++) {
        x[index] = random.nextDouble();
        y[index] = random.nextDouble();
      }

      final selected = filter.selectIndices(
        mapX: x,
        mapY: y,
        bounds: MapBounds.wholeMap,
      );

      expect(selected.length, 1000);
    });
  });

  group('selectIndices — across the antimeridian', () {
    const projection = WebMercatorProjection();
    final bounds = MapBounds.fromViewport(
      const GeoViewport(
        southWest: GeoCoordinate(-10, 170),
        northEast: GeoCoordinate(10, -170),
        zoom: 5,
      ),
      projection,
    );

    test('keeps points on both sides and drops the rest', () {
      const longitudes = <double>[175, -175, 180, 171, -171, 0, 90, -90, 160];
      final positions = [
        for (final longitude in longitudes)
          projection.toMapPosition(0, longitude),
      ];
      final x = Float64List.fromList([for (final p in positions) p.x]);
      final y = Float64List.fromList([for (final p in positions) p.y]);

      final selected = filter.selectIndices(mapX: x, mapY: y, bounds: bounds);

      // The first five longitudes are inside the wrapped region; the rest
      // are the far side of the map.
      expect(selected, <int>[0, 1, 2, 3, 4]);
    });

    test('a naive and-based test would have returned nothing', () {
      // Documents why the wrap matters: min is east of max in map space.
      expect(bounds.minX, greaterThan(bounds.maxX));
    });
  });

  group('selectIndices — differential check', () {
    /// An independent containment test, written a different way on purpose.
    ///
    /// Rather than branching on whether the bounds wrap, this shifts the
    /// horizontal axis so the bounds begin at zero and then compares linearly.
    /// The wrapped and unwrapped cases collapse into one expression, so it
    /// shares no logic with [MapBounds.contains] beyond the intent. Agreement
    /// between the two is therefore real evidence, not the test restating the
    /// implementation.
    bool referenceContains(MapBounds bounds, double x, double y) {
      if (y < bounds.minY || y > bounds.maxY) {
        return false;
      }
      final width = bounds.maxX >= bounds.minX
          ? bounds.maxX - bounds.minX
          : (1.0 - bounds.minX) + bounds.maxX;
      var offsetFromWestEdge = x - bounds.minX;
      if (offsetFromWestEdge < 0) {
        offsetFromWestEdge += 1.0;
      }
      return offsetFromWestEdge <= width;
    }

    test('matches an independently written containment test', () {
      final random = math.Random(20260829);
      const count = 5000;
      final x = Float64List(count);
      final y = Float64List(count);
      for (var index = 0; index < count; index++) {
        x[index] = random.nextDouble();
        y[index] = random.nextDouble();
      }

      var wrappedBoundsTested = 0;

      for (var attempt = 0; attempt < 200; attempt++) {
        final width = random.nextDouble() * 0.6;
        final height = random.nextDouble() * 0.6;
        final minX = random.nextDouble();
        final minY = random.nextDouble() * (1.0 - height);
        // Deliberately allow maxX past 1.0 so a good share of these wrap.
        final rawMaxX = minX + width;
        final bounds = MapBounds(
          minX: minX,
          minY: minY,
          maxX: rawMaxX > 1.0 ? rawMaxX - 1.0 : rawMaxX,
          maxY: minY + height,
        );
        if (bounds.isWrappedAcrossAntimeridian) {
          wrappedBoundsTested++;
        }

        final reference = <int>[
          for (var index = 0; index < count; index++)
            if (referenceContains(bounds, x[index], y[index])) index,
        ];

        expect(
          filter.selectIndices(mapX: x, mapY: y, bounds: bounds),
          reference,
          reason: 'mismatch for $bounds',
        );
      }

      // Guards against the whole check quietly becoming vacuous if the
      // generator above is ever changed.
      expect(
        wrappedBoundsTested,
        greaterThan(20),
        reason: 'the wrapped case was barely exercised',
      );
    });
  });

  group('argument checking', () {
    test('rejects position arrays of different lengths', () {
      expect(
        () => filter.selectIndices(
          mapX: Float64List(3),
          mapY: Float64List(4),
          bounds: MapBounds.wholeMap,
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });
}
