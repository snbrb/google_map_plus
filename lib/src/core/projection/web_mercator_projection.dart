import 'dart:math' as math;

import '../models/geo_coordinate.dart';
import '../models/map_position.dart';
import 'map_projection.dart';

/// The Web Mercator projection, as used by Google Maps.
///
/// ## How Google Maps represents the world
///
/// The entire planet is drawn into one 256x256 pixel tile at zoom 0. Each zoom
/// level doubles the linear size, so at zoom `z` the map is `256 * 2^z` pixels
/// on a side: 256 at zoom 0, 262,144 at zoom 10, and roughly 268 million at
/// zoom 20.
///
/// ## The projection itself
///
/// Longitude maps linearly onto the horizontal axis. Latitude does not: it is
/// stretched progressively toward the poles so that small shapes keep their
/// true form. That stretching is what makes the projection *conformal*, and it
/// is also why the poles sit at infinity and can never be drawn.
///
/// ```
/// x = (longitude + 180) / 360
/// y = 0.5 - ln((1 + sin(latitude)) / (1 - sin(latitude))) / (4 * pi)
/// ```
///
/// Because the poles are unreachable, the map is cut off at [maximumLatitude].
/// That specific value is not arbitrary: it is exactly the latitude at which
/// the map's vertical extent equals its horizontal one, making the map a
/// perfect square and therefore evenly divisible into square tiles.
///
/// This class is stateless and `const`-constructible, so a single instance can
/// be shared freely.
final class WebMercatorProjection implements MapProjection {
  /// Creates the projection. Instances hold no state and are interchangeable.
  const WebMercatorProjection();

  /// The edge length in pixels of a single map tile, and therefore the size of
  /// the whole map at zoom 0.
  static const double tileSizeInPixels = 256;

  /// The latitude at which the projection is cut off, in degrees.
  ///
  /// At this latitude the map becomes exactly square. Latitudes beyond it are
  /// clamped rather than rejected, so a dataset containing polar points still
  /// renders instead of throwing.
  static const double maximumLatitude = 85.05112877980659;

  @override
  MapPosition toMapPosition(double latitude, double longitude) {
    final clampedLatitude = latitude.clamp(-maximumLatitude, maximumLatitude);
    final sineOfLatitude = math.sin(clampedLatitude * math.pi / 180.0);

    final x = (_wrapLongitude(longitude) + 180.0) / 360.0;
    final y =
        0.5 -
        math.log((1.0 + sineOfLatitude) / (1.0 - sineOfLatitude)) /
            (4.0 * math.pi);

    // Clamping absorbs the last few ulps of floating point error at the poles
    // so callers can rely on the range without defensive checks of their own.
    return MapPosition(x, y.clamp(0.0, 1.0));
  }

  @override
  GeoCoordinate toGeoCoordinate(MapPosition position) {
    final longitude = position.x * 360.0 - 180.0;
    final mercatorY = math.pi * (1.0 - 2.0 * position.y);
    final latitude = math.atan(_hyperbolicSine(mercatorY)) * 180.0 / math.pi;
    return GeoCoordinate(latitude, longitude);
  }

  @override
  double mapSizeInPixels(double zoom) =>
      tileSizeInPixels * math.pow(2.0, zoom).toDouble();

  /// Brings a longitude outside `[-180, 180]` back into range.
  ///
  /// Values already in range are returned untouched, which keeps -180 and +180
  /// on opposite edges of the map rather than collapsing them onto the same
  /// one. Only genuinely out-of-range input is wrapped.
  static double _wrapLongitude(double longitude) {
    if (longitude >= -180.0 && longitude <= 180.0) {
      return longitude;
    }
    // Dart's `%` returns a non-negative result for a positive divisor, so this
    // lands in [0, 360) before being shifted back to [-180, 180).
    return (longitude + 180.0) % 360.0 - 180.0;
  }

  /// `sinh(x)`, which `dart:math` does not provide.
  static double _hyperbolicSine(double x) => (math.exp(x) - math.exp(-x)) / 2.0;
}
