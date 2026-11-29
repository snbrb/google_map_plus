import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../support/point_generator.dart';

final class _StubPainter implements ClusterIconPainter {
  var paintCount = 0;

  @override
  Future<Uint8List> paintClusterIcon({
    required String label,
    required ClusterIconTier tier,
    required ClusterIconStyle style,
    required double devicePixelRatio,
  }) async {
    paintCount++;
    return Uint8List.fromList(<int>[137, 80, 78, 71, 13, 10, 26, 10]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const engine = GridClusteringEngine();

  ClusteringResult<int> clusterLondon({
    required double zoom,
    int count = 6000,
  }) {
    final dataset =
        ClusterDataset<int>.fromPoints(generatePoints(count: count));
    return engine.cluster<int>(
      dataset: dataset,
      index: LinearPointIndex(dataset),
      viewport: GeoViewport(
        southWest: const GeoCoordinate(50.5074, -1.1278),
        northEast: const GeoCoordinate(52.5074, 0.8722),
        zoom: zoom,
      ),
    );
  }

  late _StubPainter painter;
  late ClusterIconCache cache;

  setUp(() {
    painter = _StubPainter();
    cache = ClusterIconCache(painter: painter);
  });

  group('buildMarkers', () {
    test('produces one marker per entry, keeping their ids', () async {
      final result = clusterLondon(zoom: 11);
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);

      final markers = await builder.buildMarkers(
        result.entries,
        devicePixelRatio: 2,
      );

      expect(markers, hasLength(result.entries.length));
      expect(
        markers.map((marker) => marker.markerId.value).toSet(),
        result.entries.map((entry) => entry.id).toSet(),
      );
    });

    test('markers sit where the entries said', () async {
      final result = clusterLondon(zoom: 11);
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);
      final markers = await builder.buildMarkers(
        result.entries,
        devicePixelRatio: 2,
      );

      final byId = <String, Marker>{
        for (final marker in markers) marker.markerId.value: marker,
      };
      for (final entry in result.entries) {
        final marker = byId[entry.id]!;
        expect(marker.position.latitude, entry.position.latitude);
        expect(marker.position.longitude, entry.position.longitude);
      }
    });

    test('clusters are centred, individual points are pinned', () async {
      final result = clusterLondon(zoom: 11);
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);
      final markers = await builder.buildMarkers(
        result.entries,
        devicePixelRatio: 2,
      );

      final byId = <String, Marker>{
        for (final marker in markers) marker.markerId.value: marker,
      };
      for (final entry in result.entries) {
        final marker = byId[entry.id]!;
        if (entry.isCluster) {
          // A cluster stands for an area, so its bubble is centred on its
          // position rather than hanging beneath it like a pin.
          expect(marker.anchor, const Offset(0.5, 0.5));
        } else {
          expect(marker.icon, BitmapDescriptor.defaultMarker);
        }
      }
    });

    test('handles an empty result', () async {
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);
      expect(
        await builder.buildMarkers(const [], devicePixelRatio: 2),
        isEmpty,
      );
      expect(painter.paintCount, 0);
    });

    test('an individual point icon can be replaced', () async {
      final custom = BitmapDescriptor.defaultMarkerWithHue(
        BitmapDescriptor.hueAzure,
      );
      final result = clusterLondon(zoom: 15);
      final builder = DefaultClusterMarkerBuilder<int>(
        iconCache: cache,
        pointIcon: custom,
      );

      final markers = await builder.buildMarkers(
        result.entries,
        devicePixelRatio: 2,
      );
      final singleIds = result.entries
          .where((entry) => !entry.isCluster)
          .map((entry) => entry.id)
          .toSet();
      expect(singleIds, isNotEmpty);

      for (final marker in markers) {
        if (singleIds.contains(marker.markerId.value)) {
          expect(marker.icon, custom);
        }
      }
    });
  });

  group('icon reuse', () {
    // The payoff for the whole phase: a busy frame draws far fewer icons than
    // it has clusters, and a second identical frame draws none at all.
    test('a frame draws only as many icons as it has distinct ones', () async {
      final result = clusterLondon(zoom: 11);
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);

      await builder.buildMarkers(result.entries, devicePixelRatio: 2);

      final clusterCount = result.entries.where((e) => e.isCluster).length;
      expect(clusterCount, greaterThan(1));
      expect(painter.paintCount, lessThanOrEqualTo(clusterCount));
      expect(painter.paintCount, cache.missCount);
    });

    test('rebuilding the same frame draws nothing at all', () async {
      final result = clusterLondon(zoom: 11);
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);

      await builder.buildMarkers(result.entries, devicePixelRatio: 2);
      final afterFirstFrame = painter.paintCount;
      expect(afterFirstFrame, greaterThan(0));

      await builder.buildMarkers(result.entries, devicePixelRatio: 2);

      expect(
        painter.paintCount,
        afterFirstFrame,
        reason: 'the second frame should have been served entirely from cache',
      );
    });

    test('a rounding formatter cuts the drawings down further', () async {
      // Built rather than generated. The point of this test is a frame whose
      // clusters have many *different* sizes, and the generated city clumps do
      // not produce that: at close zoom nearly every cell holds one point, so
      // there is almost nothing for rounding to collapse.
      //
      // Thirty well-separated groups, of thirty different sizes.
      final varied = <ClusterPoint<int>>[];
      for (var group = 0; group < 30; group++) {
        final size = 3 + group * 7;
        for (var member = 0; member < size; member++) {
          varied.add(
            ClusterPoint<int>(
              id: 'g${group}m$member',
              latitude: 50.0 + (group ~/ 6) * 0.4,
              longitude: -1.0 + (group % 6) * 0.4,
              data: member,
            ),
          );
        }
      }

      final dataset = ClusterDataset<int>.fromPoints(varied);
      final result = engine.cluster<int>(
        dataset: dataset,
        index: LinearPointIndex(dataset),
        viewport: const GeoViewport(
          southWest: GeoCoordinate(49.0, -2.0),
          northEast: GeoCoordinate(53.0, 2.0),
          zoom: 12,
        ),
      );

      final exactPainter = _StubPainter();
      await DefaultClusterMarkerBuilder<int>(
        iconCache: ClusterIconCache(painter: exactPainter),
      ).buildMarkers(result.entries, devicePixelRatio: 2);

      final roundedPainter = _StubPainter();
      await DefaultClusterMarkerBuilder<int>(
        iconCache: ClusterIconCache(painter: roundedPainter),
        style: const ClusterIconStyle(labelFormatter: roundedClusterLabel),
      ).buildMarkers(result.entries, devicePixelRatio: 2);

      expect(
        exactPainter.paintCount,
        greaterThan(20),
        reason: 'this frame is too uniform to show any collapsing',
      );
      expect(roundedPainter.paintCount, lessThan(exactPainter.paintCount / 2));
    });
  });

  group('applyDiff', () {
    const calculator = ClusterDiffCalculator();

    ClusteringResult<int> clusterVaried({required double zoom}) {
      final dataset =
          ClusterDataset<int>.fromPoints(generatePoints(count: 8000));
      return engine.cluster<int>(
        dataset: dataset,
        index: LinearPointIndex(dataset),
        viewport: GeoViewport(
          southWest: const GeoCoordinate(51.0074, -0.6278),
          northEast: const GeoCoordinate(52.0074, 0.3722),
          zoom: zoom,
        ),
      );
    }

    test('hands back the very same objects for unchanged entries', () async {
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);
      final result = clusterVaried(zoom: 11);

      final firstFrame = await builder.buildMarkers(
        result.entries,
        devicePixelRatio: 2,
      );
      final diff = calculator.calculateDifference(
        previous: result,
        current: result,
      );
      expect(diff.unchanged, hasLength(result.entries.length));

      final secondFrame = await builder.applyDiff(
        diff,
        previousMarkers: firstFrame,
        devicePixelRatio: 2,
      );

      final firstById = <String, Marker>{
        for (final marker in firstFrame) marker.markerId.value: marker,
      };
      for (final marker in secondFrame) {
        expect(
          identical(marker, firstById[marker.markerId.value]),
          isTrue,
          reason: '${marker.markerId.value} was rebuilt needlessly',
        );
      }
    });

    test('an unchanged frame draws no icons and builds no markers', () async {
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);
      final result = clusterVaried(zoom: 11);

      final firstFrame = await builder.buildMarkers(
        result.entries,
        devicePixelRatio: 2,
      );
      final hitsAfterFirstFrame = cache.hitCount;

      await builder.applyDiff(
        calculator.calculateDifference(previous: result, current: result),
        previousMarkers: firstFrame,
        devicePixelRatio: 2,
      );

      // Not merely cache hits: the icon cache is never consulted, because no
      // marker was described at all.
      expect(cache.hitCount, hitsAfterFirstFrame);
    });

    test('produces the same marker set a full rebuild would', () async {
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);
      final previous = clusterVaried(zoom: 11);
      final current = clusterVaried(zoom: 13);

      final previousMarkers = await builder.buildMarkers(
        previous.entries,
        devicePixelRatio: 2,
      );
      final incremental = await builder.applyDiff(
        calculator.calculateDifference(
          previous: previous,
          current: current,
        ),
        previousMarkers: previousMarkers,
        devicePixelRatio: 2,
      );
      final rebuilt = await builder.buildMarkers(
        current.entries,
        devicePixelRatio: 2,
      );

      expect(
        incremental.map((m) => m.markerId.value).toSet(),
        rebuilt.map((m) => m.markerId.value).toSet(),
      );
      expect(incremental, hasLength(current.entries.length));
    });

    test('builds only what changed', () async {
      final painter = _StubPainter();
      final builder = DefaultClusterMarkerBuilder<int>(
        iconCache: ClusterIconCache(painter: painter),
      );

      final dataset =
          ClusterDataset<int>.fromPoints(generatePoints(count: 8000));
      final index = LinearPointIndex(dataset);
      ClusteringResult<int> at(double latitude) => engine.cluster<int>(
            dataset: dataset,
            index: index,
            viewport: GeoViewport(
              southWest: GeoCoordinate(latitude - 0.5, -0.6278),
              northEast: GeoCoordinate(latitude + 0.5, 0.3722),
              zoom: 11,
            ),
          );

      final previous = at(51.5074);
      final current = at(51.5124);
      final previousMarkers =
          await builder.buildMarkers(previous.entries, devicePixelRatio: 2);

      final diff = calculator.calculateDifference(
        previous: previous,
        current: current,
      );
      expect(diff.unchanged, isNotEmpty);
      expect(diff.reuseRatio, greaterThan(0.8));

      final markers = await builder.applyDiff(
        diff,
        previousMarkers: previousMarkers,
        devicePixelRatio: 2,
      );

      // Identity, not equality: Marker compares by value, so `contains` would
      // pass even if every marker had been rebuilt from scratch.
      final previousById = <String, Marker>{
        for (final marker in previousMarkers) marker.markerId.value: marker,
      };
      final reusedCount = markers
          .where(
            (marker) => identical(marker, previousById[marker.markerId.value]),
          )
          .length;
      expect(reusedCount, diff.unchanged.length);
      expect(markers, hasLength(diff.currentEntryCount));
    });

    test('rebuilds an entry the previous marker set did not contain', () async {
      final builder = DefaultClusterMarkerBuilder<int>(iconCache: cache);
      final result = clusterVaried(zoom: 11);
      final diff = calculator.calculateDifference(
        previous: result,
        current: result,
      );

      // A caller who lost their previous markers should still get a full,
      // correct set rather than a hole where a marker ought to be.
      final markers = await builder.applyDiff(
        diff,
        previousMarkers: const <Marker>{},
        devicePixelRatio: 2,
      );

      expect(markers, hasLength(result.entries.length));
      expect(
        markers.map((m) => m.markerId.value).toSet(),
        result.entries.map((e) => e.id).toSet(),
      );
    });
  });

  group('tap callbacks', () {
    test('are absent unless supplied', () async {
      final result = clusterLondon(zoom: 11);
      final markers = await DefaultClusterMarkerBuilder<int>(iconCache: cache)
          .buildMarkers(result.entries, devicePixelRatio: 2);

      expect(markers.every((marker) => marker.onTap == null), isTrue);
    });

    test('a cluster tap hands back the cluster and its points', () async {
      final result = clusterLondon(zoom: 11);
      PointClusterEntry<int>? tapped;

      final markers = await DefaultClusterMarkerBuilder<int>(
        iconCache: cache,
        onClusterTap: (cluster) => tapped = cluster,
      ).buildMarkers(result.entries, devicePixelRatio: 2);

      final clusterEntry =
          result.entries.firstWhere((entry) => entry.isCluster);
      final marker = markers.firstWhere(
        (marker) => marker.markerId.value == clusterEntry.id,
      );

      marker.onTap!();

      expect(tapped, isNotNull);
      expect(tapped!.id, clusterEntry.id);
      expect(tapped!.points, hasLength(clusterEntry.pointCount));
      expect(tapped!.points.first.data, isNotNull);
    });

    test('a point tap hands back the caller object', () async {
      final result = clusterLondon(zoom: 15);
      SinglePointEntry<int>? tapped;

      final markers = await DefaultClusterMarkerBuilder<int>(
        iconCache: cache,
        onPointTap: (point) => tapped = point,
      ).buildMarkers(result.entries, devicePixelRatio: 2);

      final singleEntry =
          result.entries.firstWhere((entry) => !entry.isCluster);
      markers
          .firstWhere((marker) => marker.markerId.value == singleEntry.id)
          .onTap!();

      expect(tapped, isNotNull);
      expect(tapped!.point.id, (singleEntry as SinglePointEntry<int>).point.id);
    });
  });
}
