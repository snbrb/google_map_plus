import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

void main() {
  group('GeoViewport', () {
    test('an ordinary viewport is not wrapped', () {
      const viewport = GeoViewport(
        southWest: GeoCoordinate(-10, -20),
        northEast: GeoCoordinate(10, 20),
        zoom: 8,
      );
      expect(viewport.isWrappedAcrossAntimeridian, isFalse);
    });

    test('a Pacific viewport is wrapped', () {
      const viewport = GeoViewport(
        southWest: GeoCoordinate(-10, 170),
        northEast: GeoCoordinate(10, -170),
        zoom: 8,
      );
      expect(viewport.isWrappedAcrossAntimeridian, isTrue);
    });

    test('a viewport touching the antimeridian exactly is not wrapped', () {
      const viewport = GeoViewport(
        southWest: GeoCoordinate(-10, 170),
        northEast: GeoCoordinate(10, 180),
        zoom: 8,
      );
      expect(viewport.isWrappedAcrossAntimeridian, isFalse);
    });

    test('keeps fractional zoom as reported mid-pinch', () {
      const viewport = GeoViewport(
        southWest: GeoCoordinate(-10, -20),
        northEast: GeoCoordinate(10, 20),
        zoom: 14.37,
      );
      expect(viewport.zoom, 14.37);
    });

    test('compares by value', () {
      const first = GeoViewport(
        southWest: GeoCoordinate(-10, -20),
        northEast: GeoCoordinate(10, 20),
        zoom: 8,
      );
      const second = GeoViewport(
        southWest: GeoCoordinate(-10, -20),
        northEast: GeoCoordinate(10, 20),
        zoom: 8,
      );
      const differentZoom = GeoViewport(
        southWest: GeoCoordinate(-10, -20),
        northEast: GeoCoordinate(10, 20),
        zoom: 9,
      );

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(differentZoom));
    });
  });
}
