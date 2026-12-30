import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

void main() {
  group('GeoCoordinate', () {
    test('stores its values exactly, without clamping or wrapping', () {
      const coordinate = GeoCoordinate(1000, -1000);
      expect(coordinate.latitude, 1000);
      expect(coordinate.longitude, -1000);
    });

    test('compares by value', () {
      expect(const GeoCoordinate(1, 2), const GeoCoordinate(1, 2));
      expect(
        const GeoCoordinate(1, 2).hashCode,
        const GeoCoordinate(1, 2).hashCode,
      );
      expect(const GeoCoordinate(1, 2), isNot(const GeoCoordinate(2, 1)));
    });
  });

  group('MapPosition', () {
    test('compares by value', () {
      expect(const MapPosition(0.25, 0.75), const MapPosition(0.25, 0.75));
      expect(
        const MapPosition(0.25, 0.75).hashCode,
        const MapPosition(0.25, 0.75).hashCode,
      );
      expect(
        const MapPosition(0.25, 0.75),
        isNot(const MapPosition(0.75, 0.25)),
      );
    });
  });
}
