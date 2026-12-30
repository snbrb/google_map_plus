import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

import '../../support/point_generator.dart';

void main() {
  test('stops clustering at the maximum cluster zoom', () {
    final dataset = ClusterDataset<Object?>.fromPoints(const [
      ClusterPoint(id: 'a', latitude: 51.5, longitude: -0.1),
      ClusterPoint(id: 'b', latitude: 51.5, longitude: -0.1),
    ]);
    int markersAt(double zoom, [double? maximum = 20]) =>
        const GridClusteringEngine()
            .cluster<Object?>(
              dataset: dataset,
              index: LinearPointIndex(dataset),
              viewport: GeoViewport(
                southWest: const GeoCoordinate(51.499, -0.101),
                northEast: const GeoCoordinate(51.501, -0.099),
                zoom: zoom,
              ),
              configuration: ClusteringConfiguration(
                maximumClusterZoom: maximum,
              ),
            )
            .markerCount;

    expect(markersAt(19.9), 1);
    expect(markersAt(20), 2);
    expect(markersAt(21, null), 1);
  });

  const engine = GridClusteringEngine();
  const projection = WebMercatorProjection();

  ({ClusterDataset<int> dataset, SpatialPointIndex index}) prepare(
    List<ClusterPoint<int>> points,
  ) {
    final dataset = ClusterDataset<int>.fromPoints(points);
    return (dataset: dataset, index: LinearPointIndex(dataset));
  }

  GeoViewport viewportAround(
    double latitude,
    double longitude, {
    required double span,
    required double zoom,
  }) => GeoViewport(
    southWest: GeoCoordinate(latitude - span, longitude - span),
    northEast: GeoCoordinate(latitude + span, longitude + span),
    zoom: zoom,
  );

  ClusteringResult<int> clusterAt(
    List<ClusterPoint<int>> points,
    GeoViewport viewport, {
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) {
    final prepared = prepare(points);
    return engine.cluster<int>(
      dataset: prepared.dataset,
      index: prepared.index,
      viewport: viewport,
      configuration: configuration,
    );
  }

  /// Two points [metres] apart in longitude at the equator.
  List<ClusterPoint<int>> pairSeparatedByDegrees(double degrees) => [
    const ClusterPoint<int>(id: 'a', latitude: 0, longitude: 0, data: 0),
    ClusterPoint<int>(id: 'b', latitude: 0, longitude: degrees, data: 1),
  ];

  group('grouping by screen distance', () {
    test('merges points that would overlap on screen', () {
      // At zoom 10 the map is 262,144px wide, so one degree is ~728px.
      // 0.02° is ~15px — well inside a 120px radius.
      final result = clusterAt(
        pairSeparatedByDegrees(0.02),
        viewportAround(0, 0, span: 1, zoom: 10),
      );

      expect(result.entries, hasLength(1));
      expect(result.entries.single, isA<PointClusterEntry<int>>());
      expect(result.entries.single.pointCount, 2);
    });

    test('keeps points apart when they are far apart on screen', () {
      // 0.6° is ~437px at zoom 10, comfortably beyond a 120px radius.
      final result = clusterAt(
        pairSeparatedByDegrees(0.6),
        viewportAround(0, 0, span: 2, zoom: 10),
      );

      expect(result.entries, hasLength(2));
      expect(result.entries.every((entry) => !entry.isCluster), isTrue);
    });

    test('a larger radius produces fewer, bigger markers', () {
      final points = generatePoints(count: 4000);
      final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 12);

      var previousMarkerCount = 1 << 30;
      for (final radius in <double>[30, 60, 120, 240, 480]) {
        final result = clusterAt(
          points,
          viewport,
          configuration: ClusteringConfiguration(clusterRadiusPixels: radius),
        );
        expect(
          result.markerCount,
          lessThanOrEqualTo(previousMarkerCount),
          reason: 'radius $radius produced more markers than the tighter one',
        );
        previousMarkerCount = result.markerCount;
      }
    });

    // The documented cost of grouping by cell rather than by measured
    // distance. Two points can be a fraction of a pixel apart and still land
    // either side of a boundary, and enlarging the radius does not fix that
    // particular pair — it only moves where the boundaries fall.
    test('points either side of a cell boundary stay apart', () {
      final straddling = <ClusterPoint<int>>[
        const ClusterPoint<int>(id: 'west', latitude: 0, longitude: -0.0005),
        const ClusterPoint<int>(id: 'east', latitude: 0, longitude: 0.0005),
      ];

      final result = clusterAt(
        straddling,
        viewportAround(0, 0, span: 1, zoom: 10),
        configuration: const ClusteringConfiguration(clusterRadiusPixels: 128),
      );

      // Under a pixel apart on screen, yet separated, because a cell edge runs
      // between them. This is the trade the grid makes for O(n).
      expect(result.entries, hasLength(2));
    });
  });

  group('zoom behaviour', () {
    test('clusters break apart as the map zooms in', () {
      final points = generatePoints(count: 4000);
      final prepared = prepare(points);

      // Counted over a fixed patch of map rather than over the whole result.
      // The processed region is padded by at least one cell, and a cell is
      // enormous at low zoom, so total marker counts are not comparable
      // between zooms — but the number covering one fixed area is.
      const patch = GeoViewport(
        southWest: GeoCoordinate(51.4074, -0.2278),
        northEast: GeoCoordinate(51.6074, -0.0278),
        zoom: 11,
      );
      final patchBounds = MapBounds.fromViewport(patch, projection);

      var previousMarkerCount = 0;
      for (final zoom in <double>[6, 8, 10, 12, 14, 16]) {
        final result = engine.cluster<int>(
          dataset: prepared.dataset,
          index: prepared.index,
          viewport: viewportAround(51.5074, -0.1278, span: 0.5, zoom: zoom),
        );
        final withinPatch = result.entries
            .where(
              (entry) => patchBounds.contains(
                entry.mapPosition.x,
                entry.mapPosition.y,
              ),
            )
            .length;

        expect(
          withinPatch,
          greaterThanOrEqualTo(previousMarkerCount),
          reason: 'the patch held fewer markers at zoom $zoom than below it',
        );
        previousMarkerCount = withinPatch;
      }
      expect(previousMarkerCount, greaterThan(1));
    });

    test('every point is represented exactly once at every zoom', () {
      final points = generatePoints(count: 4000);
      final prepared = prepare(points);

      for (final zoom in <double>[2, 4, 6, 8, 10, 12, 14, 16, 18]) {
        final result = engine.cluster<int>(
          dataset: prepared.dataset,
          index: prepared.index,
          viewport: viewportAround(51.5074, -0.1278, span: 1, zoom: zoom),
        );

        expect(
          result.representedPointCount,
          result.visiblePointCount,
          reason: 'points were lost or double-counted at zoom $zoom',
        );

        final seen = <String>{};
        for (final entry in result.entries) {
          for (final point in entry.points) {
            expect(
              seen.add(point.id),
              isTrue,
              reason: '${point.id} appeared twice at zoom $zoom',
            );
          }
        }
        expect(seen.length, result.visiblePointCount);
      }
    });

    test('zoom is quantized, so a band produces one grid', () {
      final points = generatePoints(count: 2000);
      const configuration = ClusteringConfiguration(zoomQuantizationStep: 0.5);

      final withinBand = <ClusteringResult<int>>[
        for (final zoom in <double>[10.26, 10.4, 10.5, 10.6, 10.74])
          clusterAt(
            points,
            viewportAround(51.5074, -0.1278, span: 1, zoom: zoom),
            configuration: configuration,
          ),
      ];

      for (final result in withinBand) {
        expect(result.zoomBand, 10.5);
        expect(
          result.entries.map((entry) => entry.id),
          withinBand.first.entries.map((entry) => entry.id),
        );
      }
    });
  });

  // The headline test for this phase. A grid anchored to the map rather than
  // the viewport (so panning cannot change which points share a cell), plus
  // padding of at least one full cell (so every cluster sees all its members),
  // should mean the camera's pan position has no influence whatsoever on what
  // comes out.
  group('panning does not change the result', () {
    test('same zoom band, five pan positions, identical clusters', () {
      final points = generatePoints(count: 8000);
      final prepared = prepare(points);

      // Viewports that all contain London, approached from different sides.
      final viewports = <GeoViewport>[
        viewportAround(51.5074, -0.1278, span: 0.6, zoom: 11),
        viewportAround(51.4074, -0.2278, span: 0.6, zoom: 11),
        viewportAround(51.6074, -0.0278, span: 0.6, zoom: 11),
        viewportAround(51.4574, -0.0778, span: 0.6, zoom: 11),
        viewportAround(51.5574, -0.1778, span: 0.6, zoom: 11),
      ];

      final byId = <String, ClusterEntry<int>>{};
      var comparisons = 0;

      for (final viewport in viewports) {
        final result = engine.cluster<int>(
          dataset: prepared.dataset,
          index: prepared.index,
          viewport: viewport,
        );
        expect(result.entries, isNotEmpty);

        for (final entry in result.entries) {
          final previous = byId[entry.id];
          if (previous == null) {
            byId[entry.id] = entry;
            continue;
          }
          comparisons++;
          expect(
            entry.pointCount,
            previous.pointCount,
            reason: '${entry.id} changed size when the camera moved',
          );
          expect(
            entry.mapPosition,
            previous.mapPosition,
            reason: '${entry.id} moved when the camera moved',
          );
        }
      }

      expect(
        comparisons,
        greaterThan(20),
        reason: 'the viewports barely overlapped, so this proved little',
      );
    });

    test('no marker ever moves, even with padding turned down to nothing', () {
      // Every emitted marker must be positioned from its cell's *complete*
      // membership, not just the part inside the processed region. Reading one
      // cell further out than is drawn is what guarantees that; without it,
      // markers near the edge shifted by around ten pixels at zoom 11 the
      // moment the camera moved.
      final points = generatePoints(count: 8000);
      final prepared = prepare(points);
      const noExtraPadding = ClusteringConfiguration(
        clusterRadiusPixels: 120,
        viewportPaddingFraction: 0,
      );

      final positionsById = <String, Set<MapPosition>>{};
      final countsById = <String, Set<int>>{};

      for (final offset in <double>[0, 0.02, 0.05, 0.08, 0.12, 0.15, 0.2]) {
        final result = engine.cluster<int>(
          dataset: prepared.dataset,
          index: prepared.index,
          viewport: viewportAround(
            51.5074 + offset,
            -0.1278,
            span: 0.3,
            zoom: 11,
          ),
          configuration: noExtraPadding,
        );
        for (final entry in result.entries) {
          (positionsById[entry.id] ??= <MapPosition>{}).add(entry.mapPosition);
          (countsById[entry.id] ??= <int>{}).add(entry.pointCount);
        }
      }

      expect(
        positionsById.entries
            .where((e) => e.value.length > 1)
            .map((e) => e.key),
        isEmpty,
        reason: 'these markers moved when only the camera moved',
      );
      expect(
        countsById.entries.where((e) => e.value.length > 1).map((e) => e.key),
        isEmpty,
        reason: 'these markers changed size when only the camera moved',
      );
      expect(positionsById, isNotEmpty);
    });
  });

  group('identity', () {
    test('cluster ids encode the zoom band and absolute cell', () {
      final result = clusterAt(
        pairSeparatedByDegrees(0.02),
        viewportAround(0, 0, span: 1, zoom: 10),
      );
      expect(result.entries.single.id, matches(RegExp(r'^c:10\.000:\d+:\d+$')));
    });

    test('single points are identified by their own id', () {
      final result = clusterAt(
        pairSeparatedByDegrees(0.6),
        viewportAround(0, 0, span: 2, zoom: 10),
      );
      expect(result.entries.map((entry) => entry.id).toList()..sort(), <String>[
        'p:a',
        'p:b',
      ]);
    });

    test('ids within one result are unique', () {
      final result = clusterAt(
        generatePoints(count: 6000),
        viewportAround(51.5074, -0.1278, span: 2, zoom: 9),
      );
      final ids = result.entries.map((entry) => entry.id).toList();
      expect(ids.toSet().length, ids.length);
    });
  });

  group('position strategies', () {
    final points = <ClusterPoint<int>>[
      const ClusterPoint<int>(id: 'a', latitude: 0.00, longitude: 0.00),
      const ClusterPoint<int>(id: 'b', latitude: 0.02, longitude: 0.02),
    ];
    final viewport = GeoViewport(
      southWest: const GeoCoordinate(-1, -1),
      northEast: const GeoCoordinate(1, 1),
      zoom: 10,
    );

    test('centroid sits between the members', () {
      final result = clusterAt(
        points,
        viewport,
        configuration: const ClusteringConfiguration(),
      );
      final entry = result.entries.single;
      expect(entry.position.latitude, greaterThan(0.0));
      expect(entry.position.latitude, lessThan(0.02));
    });

    test('firstPoint lands exactly on a member', () {
      final result = clusterAt(
        points,
        viewport,
        configuration: const ClusteringConfiguration(
          clusterPositionStrategy: ClusterPositionStrategy.firstPoint,
        ),
      );
      final entry = result.entries.single;
      final expected = projection.toMapPosition(0, 0);
      expect(entry.mapPosition, expected);
    });

    test('cellCentre ignores where the members are', () {
      final centred = clusterAt(
        points,
        viewport,
        configuration: const ClusteringConfiguration(
          clusterPositionStrategy: ClusterPositionStrategy.cellCentre,
        ),
      );
      final shifted = clusterAt(
        <ClusterPoint<int>>[
          points.first,
          const ClusterPoint<int>(id: 'b', latitude: 0.03, longitude: 0.03),
        ],
        viewport,
        configuration: const ClusteringConfiguration(
          clusterPositionStrategy: ClusterPositionStrategy.cellCentre,
        ),
      );
      expect(
        centred.entries.single.mapPosition,
        shifted.entries.single.mapPosition,
      );
    });
  });

  group('minimumPointsPerCluster', () {
    test('a cell below the minimum becomes individual markers', () {
      final result = clusterAt(
        pairSeparatedByDegrees(0.02),
        viewportAround(0, 0, span: 1, zoom: 10),
        configuration: const ClusteringConfiguration(
          minimumPointsPerCluster: 3,
        ),
      );

      expect(result.entries, hasLength(2));
      expect(result.entries.every((entry) => !entry.isCluster), isTrue);
      expect(result.representedPointCount, 2);
    });
  });

  group('lazy member resolution', () {
    test('a cluster resolves back to the caller objects', () {
      final points = pairSeparatedByDegrees(0.02);
      final result = clusterAt(points, viewportAround(0, 0, span: 1, zoom: 10));

      final cluster = result.entries.single as PointClusterEntry<int>;
      expect(cluster.points.map((point) => point.id).toList()..sort(), <String>[
        'a',
        'b',
      ]);
      expect(cluster.points.first.data, isNotNull);
    });
  });

  group('degenerate input', () {
    test('an empty dataset produces an empty result', () {
      final result = clusterAt(
        const [],
        viewportAround(0, 0, span: 1, zoom: 5),
      );
      expect(result.entries, isEmpty);
      expect(result.visiblePointCount, 0);
      expect(result.totalPointCount, 0);
    });

    test('a viewport containing nothing produces an empty result', () {
      final result = clusterAt(
        generatePoints(count: 500),
        // Empty ocean, far from every generated city.
        viewportAround(-40, -140, span: 0.1, zoom: 12),
      );
      expect(result.entries, isEmpty);
    });

    test('one point produces one marker', () {
      final result = clusterAt(const [
        ClusterPoint<int>(id: 'only', latitude: 10, longitude: 10),
      ], viewportAround(10, 10, span: 1, zoom: 10));
      expect(result.entries.single, isA<SinglePointEntry<int>>());
    });

    test('thousands of points on one coordinate become one cluster', () {
      final result = clusterAt(<ClusterPoint<int>>[
        for (var index = 0; index < 5000; index++)
          ClusterPoint<int>(
            id: 'p$index',
            latitude: 51.5074,
            longitude: -0.1278,
            data: index,
          ),
      ], viewportAround(51.5074, -0.1278, span: 0.5, zoom: 12));

      expect(result.entries, hasLength(1));
      expect(result.entries.single.pointCount, 5000);
    });

    test('points at the poles survive the latitude clamp', () {
      final result = clusterAt(
        const [
          ClusterPoint<int>(id: 'n', latitude: 90, longitude: 0),
          ClusterPoint<int>(id: 's', latitude: -90, longitude: 0),
        ],
        const GeoViewport(
          southWest: GeoCoordinate(-85, -180),
          northEast: GeoCoordinate(85, 180),
          zoom: 1,
        ),
      );
      expect(result.representedPointCount, 2);
    });

    test('a viewport across the antimeridian clusters normally', () {
      final result = clusterAt(
        generatePoints(count: 4000),
        const GeoViewport(
          southWest: GeoCoordinate(-25, 170),
          northEast: GeoCoordinate(-8, -165),
          zoom: 7,
        ),
      );

      expect(result.entries, isNotEmpty);
      expect(result.representedPointCount, result.visiblePointCount);
    });
  });

  group('determinism', () {
    test('identical inputs produce identical output, entry for entry', () {
      final points = generatePoints(count: 6000);
      final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 11);

      final first = clusterAt(points, viewport);
      final second = clusterAt(points, viewport);

      expect(first.entries.length, second.entries.length);
      for (var index = 0; index < first.entries.length; index++) {
        expect(first.entries[index].id, second.entries[index].id);
        expect(
          first.entries[index].mapPosition,
          second.entries[index].mapPosition,
        );
        expect(
          first.entries[index].pointCount,
          second.entries[index].pointCount,
        );
      }
    });

    // What the sort actually buys: output order that does not depend on hash
    // map iteration, and therefore not on the order the points arrived in.
    test('output order does not depend on the order points were supplied', () {
      final points = generatePoints(count: 6000);
      final reversed = points.reversed.toList();
      final viewport = viewportAround(51.5074, -0.1278, span: 2, zoom: 9);

      final fromOriginal = clusterAt(points, viewport);
      final fromReversed = clusterAt(reversed, viewport);

      expect(
        fromReversed.entries.map((entry) => entry.id).toList(),
        fromOriginal.entries.map((entry) => entry.id).toList(),
      );
      expect(
        fromReversed.entries.map((entry) => entry.pointCount).toList(),
        fromOriginal.entries.map((entry) => entry.pointCount).toList(),
      );
    });
  });

  group('result metadata', () {
    test('reports how much work the viewport filter avoided', () {
      final points = generatePoints(count: 20000);
      final result = clusterAt(
        points,
        viewportAround(51.5074, -0.1278, span: 0.4, zoom: 12),
      );

      expect(result.totalPointCount, 20000);
      expect(result.visiblePointCount, lessThan(20000));
      expect(result.visiblePointCount, greaterThan(0));
      expect(result.computeDuration, greaterThan(Duration.zero));
      expect(result.clusterCount, lessThanOrEqualTo(result.markerCount));
    });
  });
}
