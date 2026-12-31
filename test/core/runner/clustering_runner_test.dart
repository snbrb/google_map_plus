import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

import '../../support/point_generator.dart';

void main() {
  const projection = WebMercatorProjection();

  GeoViewport viewportAround(
    double latitude,
    double longitude, {
    double span = 0.5,
    double zoom = 12,
  }) => GeoViewport(
    southWest: GeoCoordinate(latitude - span, longitude - span),
    northEast: GeoCoordinate(latitude + span, longitude + span),
    zoom: zoom,
  );

  group('SynchronousClusteringRunner', () {
    test('matches calling the engine directly', () async {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 5000),
      );
      final viewport = viewportAround(51.5074, -0.1278);

      final direct = const AdaptiveRadiusBudgetPolicy().apply<int>(
        engine: const GridClusteringEngine(),
        dataset: dataset,
        index: const SpatialIndexSelector().select(dataset),
        viewport: viewport,
      );

      final runner = SynchronousClusteringRunner<int>();
      addTearDown(runner.dispose);
      final viaRunner = await runner.run(dataset: dataset, viewport: viewport);

      expect(
        viaRunner.entries.map((entry) => entry.id),
        direct.entries.map((entry) => entry.id),
      );
    });

    test('rebuilds its index only when the dataset changes', () async {
      final runner = SynchronousClusteringRunner<int>();
      addTearDown(runner.dispose);

      final first = ClusterDataset<int>.fromPoints(generatePoints(count: 3000));
      final second = ClusterDataset<int>.fromPoints(
        generatePoints(count: 3000, seed: 5),
      );
      final viewport = viewportAround(51.5074, -0.1278);

      final a = await runner.run(dataset: first, viewport: viewport);
      final b = await runner.run(dataset: first, viewport: viewport);
      final c = await runner.run(dataset: second, viewport: viewport);

      expect(a.entries.map((e) => e.id), b.entries.map((e) => e.id));
      expect(c.totalPointCount, 3000);
      // Different data, so the answer must differ.
      expect(
        c.entries.map((e) => e.id).toSet(),
        isNot(a.entries.map((e) => e.id).toSet()),
      );
    });
  });

  group('ClusterLayout round trip', () {
    test('rebinding reproduces the original result exactly', () {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 6000),
      );
      const engine = GridClusteringEngine();

      for (final zoom in <double>[4, 8, 11, 14, 17]) {
        final original = engine.cluster<int>(
          dataset: dataset,
          index: const SpatialIndexSelector().select(dataset),
          viewport: viewportAround(51.5074, -0.1278, zoom: zoom),
        );

        final rebound = ClusterLayout.fromResult<int>(
          original,
        ).bindTo<int>(dataset, projection);

        expect(rebound.entries.length, original.entries.length);
        expect(rebound.zoomBand, original.zoomBand);
        expect(rebound.visiblePointCount, original.visiblePointCount);
        expect(rebound.totalPointCount, original.totalPointCount);
        expect(rebound.appliedRadiusPixels, original.appliedRadiusPixels);

        for (var index = 0; index < original.entries.length; index++) {
          final before = original.entries[index];
          final after = rebound.entries[index];
          expect(after.id, before.id, reason: 'id changed at zoom $zoom');
          expect(after.mapPosition, before.mapPosition);
          expect(after.pointCount, before.pointCount);
          expect(after.isCluster, before.isCluster);
          expect(
            after.points.map((point) => point.id).toList(),
            before.points.map((point) => point.id).toList(),
            reason: 'members changed at zoom $zoom',
          );
        }
      }
    });

    test('survives a result with no entries', () {
      final dataset = ClusterDataset<int>.fromPoints(generatePoints(count: 10));
      final empty = ClusteringResult.empty<int>(appliedRadiusPixels: 120);

      final rebound = ClusterLayout.fromResult<int>(
        empty,
      ).bindTo<int>(dataset, projection);

      expect(rebound.entries, isEmpty);
    });

    test('carries a truncation warning through', () {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 8000),
      );
      final truncated = const AdaptiveRadiusBudgetPolicy(maximumAttempts: 0)
          .apply<int>(
            engine: const GridClusteringEngine(),
            dataset: dataset,
            index: const SpatialIndexSelector().select(dataset),
            viewport: viewportAround(51.5074, -0.1278, zoom: 14),
            configuration: const ClusteringConfiguration(maximumMarkerCount: 5),
          );
      expect(truncated.wasTruncated, isTrue);

      final rebound = ClusterLayout.fromResult<int>(
        truncated,
      ).bindTo<int>(dataset, projection);

      expect(rebound.wasTruncated, isTrue);
      expect(rebound.entries, hasLength(5));
    });
  });

  // The only way to trust a second implementation of anything is to check it
  // against the first. The isolate runs the same engine over the same
  // coordinates, so it must not merely be close — it must be identical.
  group('IsolateClusteringRunner agrees with the synchronous runner', () {
    test('across zoom levels and viewports', () async {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 8000),
      );

      final synchronous = SynchronousClusteringRunner<int>();
      final isolated = IsolateClusteringRunner<int>();
      addTearDown(synchronous.dispose);
      addTearDown(isolated.dispose);

      final viewports = <GeoViewport>[
        viewportAround(51.5074, -0.1278, zoom: 4),
        viewportAround(51.5074, -0.1278, zoom: 9),
        viewportAround(51.5074, -0.1278, span: 0.2, zoom: 13),
        viewportAround(35.6762, 139.6503, span: 0.3, zoom: 11),
        // Across the antimeridian.
        const GeoViewport(
          southWest: GeoCoordinate(-25, 170),
          northEast: GeoCoordinate(-8, -165),
          zoom: 7,
        ),
      ];

      for (final viewport in viewports) {
        final expected = await synchronous.run(
          dataset: dataset,
          viewport: viewport,
        );
        final actual = await isolated.run(dataset: dataset, viewport: viewport);

        expect(
          actual.entries.map((entry) => entry.id).toList(),
          expected.entries.map((entry) => entry.id).toList(),
          reason: 'entry identities differ at zoom ${viewport.zoom}',
        );
        expect(
          actual.entries.map((entry) => entry.pointCount).toList(),
          expected.entries.map((entry) => entry.pointCount).toList(),
        );
        expect(
          actual.entries.map((entry) => entry.mapPosition).toList(),
          expected.entries.map((entry) => entry.mapPosition).toList(),
        );
        expect(actual.visiblePointCount, expected.visiblePointCount);
        expect(actual.zoomBand, expected.zoomBand);
      }
    });

    test(
      'members resolve to the caller objects, never the worker copies',
      () async {
        final points = generatePoints(count: 5000);
        final dataset = ClusterDataset<int>.fromPoints(points);
        final isolated = IsolateClusteringRunner<int>();
        addTearDown(isolated.dispose);

        final result = await isolated.run(
          dataset: dataset,
          viewport: viewportAround(51.5074, -0.1278, zoom: 11),
        );

        final cluster =
            result.entries.firstWhere((entry) => entry.isCluster)
                as PointClusterEntry<int>;
        final members = cluster.points;

        expect(members, hasLength(cluster.pointCount));
        // The worker builds its own points with synthetic ids and no payload. If
        // any of that leaked back, these would be wrong.
        for (final member in members) {
          expect(member.id, startsWith('p'));
          expect(member.data, isNotNull);
        }
        expect(members.first, same(points[cluster.memberIndices.first]));
      },
    );

    test('honours a configuration change', () async {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 8000),
      );
      final isolated = IsolateClusteringRunner<int>();
      addTearDown(isolated.dispose);
      final viewport = viewportAround(51.5074, -0.1278, zoom: 13);

      final wide = await isolated.run(
        dataset: dataset,
        viewport: viewport,
        configuration: const ClusteringConfiguration(clusterRadiusPixels: 400),
      );
      final tight = await isolated.run(
        dataset: dataset,
        viewport: viewport,
        configuration: const ClusteringConfiguration(clusterRadiusPixels: 40),
      );

      expect(wide.markerCount, lessThan(tight.markerCount));
    });

    test('re-shares the dataset when it changes', () async {
      final isolated = IsolateClusteringRunner<int>();
      addTearDown(isolated.dispose);
      final viewport = viewportAround(51.5074, -0.1278, zoom: 11);

      final first = ClusterDataset<int>.fromPoints(generatePoints(count: 2000));
      final second = ClusterDataset<int>.fromPoints(
        generatePoints(count: 9000, seed: 3),
      );

      final a = await isolated.run(dataset: first, viewport: viewport);
      final b = await isolated.run(dataset: second, viewport: viewport);

      expect(a.totalPointCount, 2000);
      expect(b.totalPointCount, 9000);
    });
  });

  group('IsolateClusteringRunner lifecycle', () {
    test('is not running until it is needed', () async {
      final isolated = IsolateClusteringRunner<int>();
      addTearDown(isolated.dispose);
      expect(isolated.isRunning, isFalse);

      await isolated.warmUp();
      expect(isolated.isRunning, isTrue);
    }, testOn: 'vm');

    test('concurrent requests all resolve, and to the right answers', () async {
      final dataset = ClusterDataset<int>.fromPoints(
        generatePoints(count: 4000),
      );
      final isolated = IsolateClusteringRunner<int>();
      final synchronous = SynchronousClusteringRunner<int>();
      addTearDown(isolated.dispose);
      addTearDown(synchronous.dispose);

      final zooms = <double>[8, 10, 12, 14];
      final results = await Future.wait(<Future<ClusteringResult<int>>>[
        for (final zoom in zooms)
          isolated.run(
            dataset: dataset,
            viewport: viewportAround(51.5074, -0.1278, zoom: zoom),
          ),
      ]);

      for (var index = 0; index < zooms.length; index++) {
        final expected = await synchronous.run(
          dataset: dataset,
          viewport: viewportAround(51.5074, -0.1278, zoom: zooms[index]),
        );
        expect(
          results[index].entries.map((entry) => entry.id).toList(),
          expected.entries.map((entry) => entry.id).toList(),
          reason: 'response for zoom ${zooms[index]} was mismatched',
        );
      }
    });

    test('disposing stops the isolate', () async {
      final isolated = IsolateClusteringRunner<int>();
      await isolated.warmUp();
      expect(isolated.isRunning, isTrue);

      await isolated.dispose();

      expect(isolated.isRunning, isFalse);
    }, testOn: 'vm');

    test('using a disposed runner fails loudly', () async {
      final isolated = IsolateClusteringRunner<int>();
      await isolated.dispose();

      expect(
        () => isolated.run(
          dataset: ClusterDataset<int>.fromPoints(generatePoints(count: 10)),
          viewport: viewportAround(51.5074, -0.1278),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('disposing twice is harmless', () async {
      final isolated = IsolateClusteringRunner<int>();
      await isolated.warmUp();
      await isolated.dispose();
      await isolated.dispose();
    });
  });
}
