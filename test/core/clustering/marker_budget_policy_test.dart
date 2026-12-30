import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

import '../../support/point_generator.dart';

void main() {
  const engine = GridClusteringEngine();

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

  ClusteringResult<int> applyPolicy(
    MarkerBudgetPolicy policy,
    List<ClusterPoint<int>> points,
    GeoViewport viewport,
    ClusteringConfiguration configuration,
  ) {
    final prepared = prepare(points);
    return policy.apply<int>(
      engine: engine,
      dataset: prepared.dataset,
      index: prepared.index,
      viewport: viewport,
      configuration: configuration,
    );
  }

  group('UnlimitedBudgetPolicy', () {
    test('returns exactly what the engine produced', () {
      const policy = UnlimitedBudgetPolicy();
      final points = generatePoints(count: 5000);
      final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 11);
      const configuration = ClusteringConfiguration();

      final prepared = prepare(points);
      final direct = engine.cluster<int>(
        dataset: prepared.dataset,
        index: prepared.index,
        viewport: viewport,
        configuration: configuration,
      );
      final viaPolicy = applyPolicy(policy, points, viewport, configuration);

      expect(viaPolicy.markerCount, direct.markerCount);
      expect(
        viaPolicy.entries.map((e) => e.id),
        direct.entries.map((e) => e.id),
      );
      expect(viaPolicy.wasTruncated, isFalse);
    });

    test('ignores a configured maximum', () {
      final result = applyPolicy(
        const UnlimitedBudgetPolicy(),
        generatePoints(count: 5000),
        viewportAround(51.5074, -0.1278, span: 1, zoom: 13),
        const ClusteringConfiguration(maximumMarkerCount: 5),
      );
      expect(result.markerCount, greaterThan(5));
    });
  });

  group('AdaptiveRadiusBudgetPolicy', () {
    const policy = AdaptiveRadiusBudgetPolicy();

    test('leaves a result alone when it already fits', () {
      final points = generatePoints(count: 3000);
      final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 9);

      final unlimited = applyPolicy(
        const UnlimitedBudgetPolicy(),
        points,
        viewport,
        const ClusteringConfiguration(),
      );
      final budgeted = applyPolicy(
        policy,
        points,
        viewport,
        ClusteringConfiguration(
          maximumMarkerCount: unlimited.markerCount + 100,
        ),
      );

      expect(budgeted.markerCount, unlimited.markerCount);
      expect(budgeted.appliedRadiusPixels, 120);
      expect(budgeted.wasTruncated, isFalse);
    });

    test('does nothing when no maximum is configured', () {
      final result = applyPolicy(
        policy,
        generatePoints(count: 5000),
        viewportAround(51.5074, -0.1278, span: 1, zoom: 13),
        const ClusteringConfiguration(),
      );
      expect(result.wasTruncated, isFalse);
      expect(result.appliedRadiusPixels, 120);
    });

    test('enlarges the radius until the count fits', () {
      final points = generatePoints(count: 20000);
      final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 13);

      final unlimited = applyPolicy(
        const UnlimitedBudgetPolicy(),
        points,
        viewport,
        const ClusteringConfiguration(),
      );
      expect(
        unlimited.markerCount,
        greaterThan(60),
        reason: 'the test needs a result that actually exceeds the budget',
      );

      final budgeted = applyPolicy(
        policy,
        points,
        viewport,
        const ClusteringConfiguration(maximumMarkerCount: 60),
      );

      expect(budgeted.markerCount, lessThanOrEqualTo(60));
      expect(budgeted.appliedRadiusPixels, greaterThan(120));
      expect(budgeted.wasTruncated, isFalse);
    });

    // The reason to grow the radius rather than drop markers: every point is
    // still on the map, just represented more coarsely.
    test('no point is lost when the radius grows', () {
      final points = generatePoints(count: 20000);
      final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 13);

      final budgeted = applyPolicy(
        policy,
        points,
        viewport,
        const ClusteringConfiguration(maximumMarkerCount: 60),
      );

      expect(budgeted.wasTruncated, isFalse);
      expect(budgeted.representedPointCount, budgeted.visiblePointCount);

      final seen = <String>{};
      for (final entry in budgeted.entries) {
        for (final point in entry.points) {
          expect(seen.add(point.id), isTrue, reason: '${point.id} twice');
        }
      }
      expect(seen.length, budgeted.visiblePointCount);
    });

    test('reports the total time across every attempt', () {
      final points = generatePoints(count: 20000);
      final budgeted = applyPolicy(
        policy,
        points,
        viewportAround(51.5074, -0.1278, span: 1, zoom: 13),
        const ClusteringConfiguration(maximumMarkerCount: 60),
      );
      expect(budgeted.computeDuration, greaterThan(Duration.zero));
    });

    test('the growth factor controls how fast it converges', () {
      final points = generatePoints(count: 20000);
      final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 13);
      const configuration = ClusteringConfiguration(maximumMarkerCount: 60);

      final gentle = applyPolicy(
        const AdaptiveRadiusBudgetPolicy(growthFactor: 1.2),
        points,
        viewport,
        configuration,
      );
      final aggressive = applyPolicy(
        const AdaptiveRadiusBudgetPolicy(growthFactor: 3),
        points,
        viewport,
        configuration,
      );

      expect(gentle.markerCount, lessThanOrEqualTo(60));
      expect(aggressive.markerCount, lessThanOrEqualTo(60));
      // A bigger jump overshoots, so it merges more than strictly necessary.
      expect(
        aggressive.appliedRadiusPixels,
        greaterThan(gentle.appliedRadiusPixels),
      );
    });

    group('truncation, the bounded last resort', () {
      // maximumAttempts: 0 forces the fallback path without needing a
      // pathological dataset to provoke it.
      const neverRetries = AdaptiveRadiusBudgetPolicy(maximumAttempts: 0);

      test('caps the marker count and says so', () {
        final result = applyPolicy(
          neverRetries,
          generatePoints(count: 20000),
          viewportAround(51.5074, -0.1278, span: 1, zoom: 13),
          const ClusteringConfiguration(maximumMarkerCount: 10),
        );

        expect(result.markerCount, 10);
        expect(result.wasTruncated, isTrue);
      });

      test('keeps the largest clusters, so the most points survive', () {
        final points = generatePoints(count: 20000);
        final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 13);

        final full = applyPolicy(
          const UnlimitedBudgetPolicy(),
          points,
          viewport,
          const ClusteringConfiguration(),
        );
        final truncated = applyPolicy(
          neverRetries,
          points,
          viewport,
          const ClusteringConfiguration(maximumMarkerCount: 10),
        );

        final biggestTen =
            (List.of(full.entries)
                  ..sort((a, b) => b.pointCount.compareTo(a.pointCount)))
                .take(10)
                .map((e) => e.pointCount)
                .fold(0, (a, b) => a + b);

        expect(truncated.representedPointCount, biggestTen);
        expect(
          truncated.representedPointCount,
          lessThan(truncated.visiblePointCount),
          reason: 'truncation is meant to lose points; that is why it warns',
        );
      });

      test('surviving entries keep the engine order, not size order', () {
        final points = generatePoints(count: 20000);
        final viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 13);

        final full = applyPolicy(
          const UnlimitedBudgetPolicy(),
          points,
          viewport,
          const ClusteringConfiguration(),
        );
        final truncated = applyPolicy(
          neverRetries,
          points,
          viewport,
          const ClusteringConfiguration(maximumMarkerCount: 10),
        );

        final keptIds = truncated.entries.map((e) => e.id).toList();
        final orderInFull = full.entries
            .map((e) => e.id)
            .where(keptIds.contains)
            .toList();
        expect(keptIds, orderInFull);
      });

      test('is deterministic when clusters tie on size', () {
        final tied = <ClusterPoint<int>>[
          for (var group = 0; group < 40; group++)
            for (var index = 0; index < 5; index++)
              ClusterPoint<int>(
                id: 'g${group}p$index',
                latitude: 51.0 + group * 0.05,
                longitude: -0.1,
                data: index,
              ),
        ];
        final viewport = viewportAround(52.0, -0.1, span: 3, zoom: 12);
        const configuration = ClusteringConfiguration(maximumMarkerCount: 7);

        final first = applyPolicy(neverRetries, tied, viewport, configuration);
        final second = applyPolicy(neverRetries, tied, viewport, configuration);

        expect(first.entries.map((e) => e.id), second.entries.map((e) => e.id));
        expect(first.markerCount, 7);
      });

      test('terminates on a hostile dataset rather than spinning', () {
        // 30,000 points spread evenly, a budget of one, and a policy allowed
        // its full complement of retries.
        final spread = <ClusterPoint<int>>[
          for (var index = 0; index < 30000; index++)
            ClusterPoint<int>(
              id: 'p$index',
              latitude: -60 + (index % 300) * 0.4,
              longitude: -180 + (index ~/ 300) * 3.6,
              data: index,
            ),
        ];

        final result = applyPolicy(
          const AdaptiveRadiusBudgetPolicy(),
          spread,
          viewportAround(0, 0, span: 60, zoom: 4),
          const ClusteringConfiguration(maximumMarkerCount: 1),
        );

        expect(result.markerCount, lessThanOrEqualTo(1));
      });
    });
  });
}
