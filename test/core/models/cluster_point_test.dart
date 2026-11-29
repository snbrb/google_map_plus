import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

class _Store {
  const _Store(this.name);
  final String name;
}

void main() {
  group('ClusterPoint', () {
    test('carries the application payload through untouched', () {
      const store = _Store('Kensington');
      const point = ClusterPoint<_Store>(
        id: 'store-1',
        latitude: 51.5074,
        longitude: -0.1278,
        data: store,
      );

      expect(point.data, same(store));
      expect(point.id, 'store-1');
    });

    test('is usable without a payload', () {
      const point = ClusterPoint<Object>(
        id: 'bare',
        latitude: 1,
        longitude: 2,
      );
      expect(point.data, isNull);
    });

    test('exposes its position as a coordinate', () {
      const point = ClusterPoint<Object>(
        id: 'a',
        latitude: 51.5074,
        longitude: -0.1278,
      );
      expect(point.coordinate, const GeoCoordinate(51.5074, -0.1278));
    });

    test('compares by value', () {
      const first = ClusterPoint<String>(
        id: 'a',
        latitude: 1,
        longitude: 2,
        data: 'x',
      );
      const second = ClusterPoint<String>(
        id: 'a',
        latitude: 1,
        longitude: 2,
        data: 'x',
      );
      const differentId = ClusterPoint<String>(
        id: 'b',
        latitude: 1,
        longitude: 2,
        data: 'x',
      );

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(differentId));
    });
  });
}
