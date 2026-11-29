import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

import '../../support/point_generator.dart';

void main() {
  const projection = WebMercatorProjection();

  group('fromPoints', () {
    test('projects every point exactly once, in order', () {
      final points = generatePoints(count: 500);
      final dataset = ClusterDataset<int>.fromPoints(points);

      expect(dataset.length, 500);
      expect(dataset.mapX.length, 500);
      expect(dataset.mapY.length, 500);

      for (var index = 0; index < points.length; index++) {
        final expected = projection.toMapPosition(
          points[index].latitude,
          points[index].longitude,
        );
        expect(dataset.mapX[index], expected.x);
        expect(dataset.mapY[index], expected.y);
        expect(dataset.pointAt(index), points[index]);
      }
    });

    test('positionAt agrees with the arrays', () {
      final dataset = ClusterDataset<int>.fromPoints(generatePoints(count: 20));
      for (var index = 0; index < dataset.length; index++) {
        expect(
          dataset.positionAt(index),
          MapPosition(dataset.mapX[index], dataset.mapY[index]),
        );
      }
    });

    test('handles an empty list', () {
      final dataset = ClusterDataset<int>.fromPoints(const []);
      expect(dataset.length, 0);
      expect(dataset.isEmpty, isTrue);
      expect(dataset.isNotEmpty, isFalse);
      expect(dataset.mapX, isEmpty);
    });

    test('empty() builds an empty dataset', () {
      expect(ClusterDataset.empty<String>().isEmpty, isTrue);
    });

    test('does not alias the caller list', () {
      final points = generatePoints(count: 10);
      final dataset = ClusterDataset<int>.fromPoints(points);
      points.clear();

      expect(dataset.length, 10);
      expect(dataset.pointAt(0).id, 'p0');
    });

    test('accepts a substituted projection', () {
      final dataset = ClusterDataset<int>.fromPoints(
        const [ClusterPoint<int>(id: 'a', latitude: 0, longitude: 0, data: 1)],
        projection: const _HalvingProjection(),
      );
      expect(dataset.mapX[0], 0.25);
      expect(dataset.mapY[0], 0.25);
    });

    test('clamps polar latitudes rather than producing infinities', () {
      final dataset = ClusterDataset<int>.fromPoints(const [
        ClusterPoint<int>(id: 'north', latitude: 90, longitude: 0),
        ClusterPoint<int>(id: 'south', latitude: -90, longitude: 0),
      ]);

      expect(dataset.mapY[0], 0.0);
      expect(dataset.mapY[1], 1.0);
    });
  });

  group('pointsAt', () {
    test('resolves indices back to the caller objects, in order', () {
      final points = generatePoints(count: 50);
      final dataset = ClusterDataset<int>.fromPoints(points);

      expect(
        dataset.pointsAt(<int>[7, 3, 42]),
        <ClusterPoint<int>>[points[7], points[3], points[42]],
      );
    });

    test('returns an empty list for no indices', () {
      final dataset = ClusterDataset<int>.fromPoints(generatePoints(count: 5));
      expect(dataset.pointsAt(const <int>[]), isEmpty);
    });
  });
}

/// A trivial projection, used to prove the dataset really does defer to the
/// one it is given rather than reaching for Web Mercator regardless.
final class _HalvingProjection implements MapProjection {
  const _HalvingProjection();

  @override
  MapPosition toMapPosition(double latitude, double longitude) =>
      const MapPosition(0.25, 0.25);

  @override
  GeoCoordinate toGeoCoordinate(MapPosition position) =>
      const GeoCoordinate(0, 0);

  @override
  double mapSizeInPixels(double zoom) => 256;
}
