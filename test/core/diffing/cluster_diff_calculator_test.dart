import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

import '../../support/point_generator.dart';

void main() {
  const engine = GridClusteringEngine();
  const calculator = ClusterDiffCalculator();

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
  }) =>
      GeoViewport(
        southWest: GeoCoordinate(latitude - span, longitude - span),
        northEast: GeoCoordinate(latitude + span, longitude + span),
        zoom: zoom,
      );

  final points = generatePoints(count: 8000);
  final prepared = prepare(points);

  ClusteringResult<int> clusterAt(GeoViewport viewport) => engine.cluster<int>(
        dataset: prepared.dataset,
        index: prepared.index,
        viewport: viewport,
      );

  group('first frame', () {
    test('everything is added when there is no previous result', () {
      final current = clusterAt(
        viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
      );
      final diff = calculator.calculateDifference(current: current);

      expect(diff.added, hasLength(current.entries.length));
      expect(diff.removed, isEmpty);
      expect(diff.updated, isEmpty);
      expect(diff.unchanged, isEmpty);
      expect(diff.reuseRatio, 0);
    });

    test('an empty previous result is treated as no previous result', () {
      final current = clusterAt(
        viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
      );
      final diff = calculator.calculateDifference(
        current: current,
        previous: ClusteringResult.empty<int>(),
      );
      expect(diff.added, hasLength(current.entries.length));
    });
  });

  group('no movement', () {
    test('an identical result changes nothing', () {
      final viewport = viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11);
      final diff = calculator.calculateDifference(
        previous: clusterAt(viewport),
        current: clusterAt(viewport),
      );

      expect(diff.isEmpty, isTrue);
      expect(diff.added, isEmpty);
      expect(diff.removed, isEmpty);
      expect(diff.updated, isEmpty);
      expect(diff.unchanged, isNotEmpty);
      expect(diff.reuseRatio, 1);
    });
  });

  // The payoff. Because the grid is anchored to the map and zoom is banded, a
  // small pan should leave almost every marker exactly as it was.
  group('panning', () {
    test('a small pan reuses the overwhelming majority', () {
      final previous = clusterAt(
        viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
      );
      final current = clusterAt(
        viewportAround(51.5124, -0.1228, span: 0.5, zoom: 11),
      );

      final diff = calculator.calculateDifference(
        previous: previous,
        current: current,
      );

      expect(diff.unchanged, isNotEmpty);
      expect(
        diff.reuseRatio,
        greaterThan(0.9),
        reason: 'a small pan rebuilt ${diff.changedCount} of '
            '${diff.currentEntryCount} markers',
      );
      expect(
        diff.updated,
        isEmpty,
        reason: 'nothing should change size or position from panning alone',
      );
    });

    test('panning far enough replaces the frame entirely', () {
      final diff = calculator.calculateDifference(
        previous: clusterAt(
          viewportAround(51.5074, -0.1278, span: 0.3, zoom: 12),
        ),
        current: clusterAt(
          viewportAround(35.6762, 139.6503, span: 0.3, zoom: 12),
        ),
      );

      expect(diff.unchanged, isEmpty);
      expect(diff.added, isNotEmpty);
      expect(diff.removed, isNotEmpty);
    });
  });

  group('zooming', () {
    test('crossing a zoom band replaces most of the frame', () {
      final diff = calculator.calculateDifference(
        previous: clusterAt(
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
        ),
        current: clusterAt(
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 13),
        ),
      );

      expect(diff.reuseRatio, lessThan(0.5));
      expect(diff.added, isNotEmpty);
    });

    test('staying inside a zoom band changes nothing', () {
      final diff = calculator.calculateDifference(
        previous: clusterAt(
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11.4),
        ),
        current: clusterAt(
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11.6),
        ),
      );

      expect(diff.isEmpty, isTrue);
    });
  });

  group('data changes', () {
    test('a cluster that grew is reported as updated, not replaced', () {
      final before = prepare(points);
      final after = prepare(<ClusterPoint<int>>[
        ...points,
        // Twenty extra points dropped onto central London.
        for (var index = 0; index < 20; index++)
          ClusterPoint<int>(
            id: 'extra$index',
            latitude: 51.5074,
            longitude: -0.1278,
            data: index,
          ),
      ]);
      final viewport = viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11);

      final diff = calculator.calculateDifference(
        previous: engine.cluster<int>(
          dataset: before.dataset,
          index: before.index,
          viewport: viewport,
        ),
        current: engine.cluster<int>(
          dataset: after.dataset,
          index: after.index,
          viewport: viewport,
        ),
      );

      expect(diff.updated, isNotEmpty);
      final change = diff.updated.first;
      expect(
          change.current.pointCount, greaterThan(change.previous.pointCount));
      expect(change.hasCountChanged, isTrue);
      expect(change.current.id, change.previous.id);
    });
  });

  group('the diff is lossless', () {
    test('added, updated and unchanged reconstruct the new frame exactly', () {
      final viewports = <(GeoViewport, GeoViewport)>[
        (
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
          viewportAround(51.5124, -0.1228, span: 0.5, zoom: 11),
        ),
        (
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 14),
        ),
        (
          viewportAround(51.5074, -0.1278, span: 0.3, zoom: 12),
          viewportAround(-33.8688, 151.2093, span: 0.3, zoom: 12),
        ),
        (
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
          viewportAround(-40, -140, span: 0.1, zoom: 12),
        ),
      ];

      for (final (previousViewport, currentViewport) in viewports) {
        final previous = clusterAt(previousViewport);
        final current = clusterAt(currentViewport);
        final diff = calculator.calculateDifference(
          previous: previous,
          current: current,
        );

        final reconstructed = <String>{
          ...diff.added.map((entry) => entry.id),
          ...diff.unchanged.map((entry) => entry.id),
          ...diff.updated.map((change) => change.current.id),
        };
        expect(
          reconstructed,
          current.entries.map((entry) => entry.id).toSet(),
          reason: 'the diff did not describe the whole new frame',
        );

        final accountedFor = <String>{
          ...diff.removed.map((entry) => entry.id),
          ...diff.unchanged.map((entry) => entry.id),
          ...diff.updated.map((change) => change.previous.id),
        };
        expect(
          accountedFor,
          previous.entries.map((entry) => entry.id).toSet(),
          reason: 'the diff left some of the old frame unaccounted for',
        );

        // No entry may appear in more than one bucket.
        final total =
            diff.added.length + diff.unchanged.length + diff.updated.length;
        expect(total, current.entries.length);
      }
    });

    test('an emptied frame reports everything removed', () {
      final diff = calculator.calculateDifference(
        previous: clusterAt(
          viewportAround(51.5074, -0.1278, span: 0.5, zoom: 11),
        ),
        current: ClusteringResult.empty<int>(),
      );

      expect(diff.added, isEmpty);
      expect(diff.unchanged, isEmpty);
      expect(diff.removed, isNotEmpty);
    });

    test('two empty frames produce an empty diff', () {
      final diff = calculator.calculateDifference(
        previous: ClusteringResult.empty<int>(),
        current: ClusteringResult.empty<int>(),
      );
      expect(diff.isEmpty, isTrue);
      expect(diff.reuseRatio, 1);
    });
  });
}
