import 'geo_coordinate.dart';

/// A position on the flat map, normalised to the range `[0, 1]` on both axes.
///
/// Where a [GeoCoordinate] says where something is on the *globe*, a
/// [MapPosition] says where it is on the *flat picture of the globe* that a map
/// actually draws. Converting between the two is the job of a `MapProjection`.
///
/// ## Why normalised, and not pixels
///
/// Google Maps renders the whole planet into a single 256x256 pixel tile at
/// zoom 0, and doubles that size at every zoom level. A *pixel* position is
/// therefore only meaningful alongside the zoom it was computed for.
///
/// A normalised position is zoom-independent. Converting one to pixels for any
/// zoom is a single multiplication:
///
/// ```dart
/// final pixelX = position.x * projection.mapSizeInPixels(zoom);
/// ```
///
/// That is why every point in a dataset is converted exactly once, when it is
/// loaded, rather than on every camera change. Projection involves `sin` and
/// `log`; multiplication does not.
final class MapPosition {
  /// Creates a position from normalised [x] and [y] values.
  const MapPosition(this.x, this.y);

  /// Normalised horizontal position in `[0, 1]`.
  ///
  /// Increases eastward, from 0 at longitude -180 to 1 at longitude +180.
  final double x;

  /// Normalised vertical position in `[0, 1]`.
  ///
  /// Increases *downward*, from 0 at the northern edge of the map to 1 at the
  /// southern edge, matching screen coordinate conventions rather than
  /// geographic ones.
  final double y;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapPosition && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'MapPosition($x, $y)';
}
