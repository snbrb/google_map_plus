import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

import '../../support/point_generator.dart';

void main() {
  const projection = WebMercatorProjection();

  /// A sorted copy, for comparing two implementations against each other.
  ///
  /// The [SpatialPointIndex] contract promises the same *set* of indices in a
  /// deterministic order, not a sorted one — sorting the grid's output
  /// measured as 43% of a typical query and made a zoomed-out query eighty
  /// times slower than a plain scan, so the guarantee was dropped. Ordering is
  /// normalised here instead, in the test, where it costs nothing.
  List<int> canonical(Int32List indices) => indices.toList()..sort();

  MapBounds randomBounds(math.Random random, {required bool allowWrapping}) {
    final width = 0.005 + random.nextDouble() * 0.4;
    final height = 0.005 + random.nextDouble() * 0.4;
    final minY = random.nextDouble() * (1.0 - height);
    final minX = random.nextDouble();
    final rawMaxX = minX + width;
    final wraps = rawMaxX > 1.0;
    return MapBounds(
      minX: allowWrapping || !wraps ? minX : minX - width,
      minY: minY,
      maxX: wraps ? (allowWrapping ? rawMaxX - 1.0 : minX) : rawMaxX,
      maxY: minY + height,
    );
  }

  // The only practical way to trust a spatial structure is to check it against
  // something whose behaviour is obvious. LinearPointIndex looks at every point
  // and applies the bounds test directly; if the grid ever disagrees with it,
  // the grid is wrong.
  group('UniformGridPointIndex agrees with LinearPointIndex', () {
    for (final pointCount in <int>[0, 1, 2, 100, 5000, 20000]) {
      test('over $pointCount points and 200 random viewports', () {
        final dataset = ClusterDataset<int>.fromPoints(
          generatePoints(count: pointCount),
        );
        final oracle = LinearPointIndex(dataset);
        final grid = UniformGridPointIndex.build(dataset);

        final random = math.Random(4242);
        var wrappedBoundsTested = 0;
        var nonEmptyResults = 0;

        for (var attempt = 0; attempt < 200; attempt++) {
          final bounds = randomBounds(random, allowWrapping: true);
          if (bounds.isWrappedAcrossAntimeridian) {
            wrappedBoundsTested++;
          }

          final expected = oracle.queryBounds(bounds);
          if (expected.isNotEmpty) {
            nonEmptyResults++;
          }

          expect(
            canonical(grid.queryBounds(bounds)),
            canonical(expected),
            reason: 'grid disagreed with the oracle for $bounds',
          );
        }

        expect(wrappedBoundsTested, greaterThan(10));
        if (pointCount > 100) {
          expect(
            nonEmptyResults,
            greaterThan(20),
            reason: 'almost every query came back empty, so this proves little',
          );
        }
      });
    }

    test('at every grid resolution, including degenerate ones', () {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 3000),
      );
      final oracle = LinearPointIndex(dataset);
      final random = math.Random(99);

      for (final resolution in <int>[1, 2, 3, 8, 64, 512]) {
        final grid = UniformGridPointIndex.build(
          dataset,
          resolution: resolution,
        );
        expect(grid.resolution, resolution);

        for (var attempt = 0; attempt < 40; attempt++) {
          final bounds = randomBounds(random, allowWrapping: true);
          expect(
            canonical(grid.queryBounds(bounds)),
            canonical(oracle.queryBounds(bounds)),
            reason: 'resolution $resolution disagreed for $bounds',
          );
        }
      }
    });

    // Regression: a wrapped query is two bucket-column ranges, and those ranges
    // overlap whenever the rectangle is wide relative to the grid — always, at
    // resolution 1. Visiting them separately scanned the shared columns twice
    // and returned their points twice, which would have quietly inflated every
    // cluster count near the antimeridian.
    test('never returns a point twice for a wrapped query', () {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 3000),
      );

      const wrapped = MapBounds(
        minX: 0.7579264379566977,
        minY: 0.6407618362032644,
        maxX: 0.029794771586765467,
        maxY: 0.9011369972012374,
      );
      expect(wrapped.isWrappedAcrossAntimeridian, isTrue);

      for (final resolution in <int>[1, 2, 3, 4, 8, 16, 64, 512]) {
        final result = UniformGridPointIndex.build(
          dataset,
          resolution: resolution,
        ).queryBounds(wrapped);

        expect(
          result.toSet().length,
          result.length,
          reason: 'resolution $resolution returned duplicate indices',
        );
        expect(
          canonical(result),
          canonical(LinearPointIndex(dataset).queryBounds(wrapped)),
          reason: 'resolution $resolution disagreed with the oracle',
        );
      }
    });

    test('for a whole-map query', () {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 2000),
      );
      final grid = UniformGridPointIndex.build(dataset);

      final everything = canonical(grid.queryBounds(MapBounds.wholeMap));

      expect(everything.length, 2000);
      expect(everything.first, 0);
      expect(everything.last, 1999);
    });

    test('for points piled on a single coordinate', () {
      final identical = <ClusterPoint<int>>[
        for (var index = 0; index < 5000; index++)
          ClusterPoint<int>(
            id: 'p$index',
            latitude: 51.5074,
            longitude: -0.1278,
            data: index,
          ),
      ];
      final dataset = ClusterDataset<int>.fromPoints(identical);
      final grid = UniformGridPointIndex.build(dataset);
      final oracle = LinearPointIndex(dataset);

      final bounds = MapBounds.fromViewport(
        const GeoViewport(
          southWest: GeoCoordinate(51.0, -1.0),
          northEast: GeoCoordinate(52.0, 1.0),
          zoom: 10,
        ),
        projection,
      );

      expect(grid.queryBounds(bounds).length, 5000);
      expect(
        canonical(grid.queryBounds(bounds)),
        canonical(oracle.queryBounds(bounds)),
      );
    });

    test('for points on the map edges', () {
      final edges = <ClusterPoint<int>>[
        const ClusterPoint<int>(id: 'nw', latitude: 85, longitude: -180),
        const ClusterPoint<int>(id: 'ne', latitude: 85, longitude: 180),
        const ClusterPoint<int>(id: 'sw', latitude: -85, longitude: -180),
        const ClusterPoint<int>(id: 'se', latitude: -85, longitude: 180),
        const ClusterPoint<int>(id: 'pole', latitude: 90, longitude: 0),
      ];
      final dataset = ClusterDataset<int>.fromPoints(edges);
      final grid = UniformGridPointIndex.build(dataset);
      final oracle = LinearPointIndex(dataset);

      expect(grid.queryBounds(MapBounds.wholeMap).length, 5);
      expect(
        canonical(grid.queryBounds(MapBounds.wholeMap)),
        canonical(oracle.queryBounds(MapBounds.wholeMap)),
      );
    });
  });

  group('contract', () {
    late ClusterDataset<int> dataset;

    setUp(() {
      dataset = ClusterDataset<int>.fromPoints(generatePoints(count: 4000));
    });

    test('both implementations report the same point count', () {
      expect(LinearPointIndex(dataset).pointCount, 4000);
      expect(UniformGridPointIndex.build(dataset).pointCount, 4000);
    });

    test('neither returns an index twice', () {
      final bounds = MapBounds.fromViewport(
        const GeoViewport(
          southWest: GeoCoordinate(-40, -60),
          northEast: GeoCoordinate(40, 60),
          zoom: 4,
        ),
        projection,
      );

      for (final index in <SpatialPointIndex>[
        LinearPointIndex(dataset),
        UniformGridPointIndex.build(dataset),
      ]) {
        final result = index.queryBounds(bounds);
        expect(result, isNotEmpty);
        expect(result.toSet().length, result.length);
      }
    });

    test('repeated identical queries return identical results', () {
      final grid = UniformGridPointIndex.build(dataset);
      final bounds = MapBounds.fromViewport(
        const GeoViewport(
          southWest: GeoCoordinate(-10, -10),
          northEast: GeoCoordinate(10, 10),
          zoom: 6,
        ),
        projection,
      );

      expect(grid.queryBounds(bounds), grid.queryBounds(bounds));
    });
  });

  group('resolutionFor', () {
    test('aims for about two points per bucket', () {
      expect(UniformGridPointIndex.resolutionFor(0), 1);
      expect(UniformGridPointIndex.resolutionFor(1), 1);
      expect(UniformGridPointIndex.resolutionFor(200), 10);
      expect(UniformGridPointIndex.resolutionFor(20000), 100);
      expect(UniformGridPointIndex.resolutionFor(40000), 141);
    });

    test('is clamped so huge datasets do not allocate unboundedly', () {
      expect(UniformGridPointIndex.resolutionFor(100000000), 1024);
    });
  });

  group('SpatialIndexSelector', () {
    test('scans below the threshold and builds a grid above it', () {
      const selector = SpatialIndexSelector(linearScanThreshold: 1000);

      final small = ClusterDataset<int>.fromPoints(generatePoints(count: 1000));
      final large = ClusterDataset<int>.fromPoints(generatePoints(count: 1001));

      expect(selector.select(small), isA<LinearPointIndex>());
      expect(selector.select(large), isA<UniformGridPointIndex>());
    });

    test('both choices answer identically', () {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 3000),
      );
      final scanned = const SpatialIndexSelector(
        linearScanThreshold: 100000,
      ).select(dataset);
      final gridded = const SpatialIndexSelector(
        linearScanThreshold: 0,
      ).select(dataset);

      final random = math.Random(5);
      for (var attempt = 0; attempt < 50; attempt++) {
        final bounds = randomBounds(random, allowWrapping: true);
        expect(
          canonical(gridded.queryBounds(bounds)),
          canonical(scanned.queryBounds(bounds)),
        );
      }
    });
  });
}
