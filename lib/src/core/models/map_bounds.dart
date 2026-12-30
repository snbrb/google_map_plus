import 'dart:math' as math;

import '../projection/map_projection.dart';
import 'geo_viewport.dart';
import 'map_position.dart';

/// A rectangle on the flat map, in normalised `[0, 1]` coordinates.
///
/// This is a [GeoViewport] after projection: the same region, but expressed in
/// the space the clustering engine actually works in. Filtering, padding and
/// grid arithmetic all happen here rather than in degrees, because degrees are
/// not evenly spaced on the map and map units are.
///
/// ## The wrapped case
///
/// Like the viewport it comes from, this rectangle can wrap around the back of
/// the map. In map space the test is pleasingly simple: the rectangle is
/// wrapped exactly when [minX] is greater than [maxX]. See
/// [isWrappedAcrossAntimeridian].
///
/// The vertical axis never wraps, so [minY] is always the northern edge and
/// [maxY] always the southern one — remembering that y grows downward.
final class MapBounds {
  /// Creates bounds from its four edges, in normalised map coordinates.
  const MapBounds({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  /// Projects [viewport] onto the flat map.
  ///
  /// The corners are taken defensively with `min`/`max` on the vertical axis,
  /// so bounds arriving with their latitudes the wrong way round still produce
  /// a usable rectangle rather than one that silently contains nothing. The
  /// horizontal axis deliberately does *not* get that treatment: a west edge
  /// greater than the east edge is meaningful there, and means the rectangle
  /// wraps.
  factory MapBounds.fromViewport(
    GeoViewport viewport,
    MapProjection projection,
  ) {
    final southWest = projection.toMapPosition(
      viewport.southWest.latitude,
      viewport.southWest.longitude,
    );
    final northEast = projection.toMapPosition(
      viewport.northEast.latitude,
      viewport.northEast.longitude,
    );
    return MapBounds(
      minX: southWest.x,
      minY: math.min(southWest.y, northEast.y),
      maxX: northEast.x,
      maxY: math.max(southWest.y, northEast.y),
    );
  }

  /// Bounds covering the entire map.
  static const MapBounds wholeMap = MapBounds(
    minX: 0,
    minY: 0,
    maxX: 1,
    maxY: 1,
  );

  /// The western edge, in normalised map coordinates.
  final double minX;

  /// The northern edge, in normalised map coordinates. Y grows downward.
  final double minY;

  /// The eastern edge, in normalised map coordinates.
  final double maxX;

  /// The southern edge, in normalised map coordinates. Y grows downward.
  final double maxY;

  /// Whether this rectangle wraps around the back of the map.
  ///
  /// True exactly when the western edge lies to the east of the eastern edge,
  /// which is what a viewport crossing the antimeridian looks like once
  /// projected.
  bool get isWrappedAcrossAntimeridian => minX > maxX;

  /// The horizontal extent, accounting for wrapping.
  double get width =>
      isWrappedAcrossAntimeridian ? (1.0 - minX) + maxX : maxX - minX;

  /// The vertical extent.
  double get height => maxY - minY;

  /// Whether a position on the flat map falls inside these bounds.
  ///
  /// Edges are inclusive. When the rectangle is wrapped, the horizontal test
  /// becomes an `or` rather than an `and`, which is the whole reason
  /// [isWrappedAcrossAntimeridian] exists.
  bool contains(double x, double y) {
    if (y < minY || y > maxY) {
      return false;
    }
    return isWrappedAcrossAntimeridian
        ? x >= minX || x <= maxX
        : x >= minX && x <= maxX;
  }

  /// Whether [position] falls inside these bounds.
  bool containsPosition(MapPosition position) =>
      contains(position.x, position.y);

  /// Returns these bounds grown by [byX] horizontally and [byY] vertically on
  /// every side.
  ///
  /// The horizontal axis wraps: growing past the eastern edge of the map
  /// continues from the western edge, so padding a viewport near the
  /// antimeridian produces a correctly wrapped rectangle rather than an empty
  /// one. Once the growth would cover the map's full width, the result is
  /// clamped to the full width instead of wrapping back on itself.
  ///
  /// The vertical axis does not wrap, so it is simply clamped to `[0, 1]`.
  MapBounds expanded({required double byX, required double byY}) {
    final expandedMinY = (minY - byY).clamp(0.0, 1.0);
    final expandedMaxY = (maxY + byY).clamp(0.0, 1.0);

    if (width + byX * 2.0 >= 1.0) {
      return MapBounds(
        minX: 0,
        minY: expandedMinY,
        maxX: 1,
        maxY: expandedMaxY,
      );
    }

    return MapBounds(
      minX: _wrapHorizontally(minX - byX),
      minY: expandedMinY,
      maxX: _wrapHorizontally(maxX + byX),
      maxY: expandedMaxY,
    );
  }

  /// Brings a horizontal coordinate outside `[0, 1]` back onto the map.
  ///
  /// Values already on the map are returned untouched. Without that guard an
  /// edge sitting exactly on 1.0 would be folded onto 0.0, turning a rectangle
  /// that merely touches the eastern edge into one that appears to wrap.
  static double _wrapHorizontally(double x) {
    if (x >= 0.0 && x <= 1.0) {
      return x;
    }
    // Dart's `%` returns a non-negative result for a positive divisor, so this
    // always lands in [0, 1).
    return x % 1.0;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapBounds &&
          other.minX == minX &&
          other.minY == minY &&
          other.maxX == maxX &&
          other.maxY == maxY;

  @override
  int get hashCode => Object.hash(minX, minY, maxX, maxY);

  @override
  String toString() => 'MapBounds(x $minX..$maxX, y $minY..$maxY)';
}
