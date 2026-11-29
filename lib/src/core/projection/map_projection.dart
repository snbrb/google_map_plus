import '../models/geo_coordinate.dart';
import '../models/map_position.dart';

/// Converts between positions on the globe and positions on the flat map.
///
/// ## Why this abstraction exists
///
/// Clustering has to answer "would these two locations appear close enough
/// together on the user's screen to be drawn as one marker?". That is a
/// question about *screen* distance, not geographic distance: two points five
/// kilometres apart are far apart at zoom 16 and occupy the same pixel at
/// zoom 4.
///
/// A projection is what makes the question answerable. It flattens the globe
/// onto a picture where a fixed pixel distance means the same thing everywhere
/// at a given zoom.
///
/// The interface is kept separate from its one implementation so the engine
/// depends on the *idea* of a projection rather than on Web Mercator
/// specifically. That keeps the door open for other map renderers later, and
/// lets tests substitute a trivial linear projection when the real formula
/// would only obscure what is being tested.
abstract interface class MapProjection {
  /// Converts a position on the globe to a position on the flat map.
  ///
  /// Implementations are responsible for clamping latitudes the projection
  /// cannot represent and for wrapping longitudes outside `[-180, 180]`, so
  /// callers never have to sanitise their input.
  MapPosition toMapPosition(double latitude, double longitude);

  /// Converts a position on the flat map back to a position on the globe.
  ///
  /// This is the inverse of [toMapPosition]. It is what turns a computed
  /// cluster position, which is an average taken on the flat map, back into
  /// something a map can be told to draw.
  GeoCoordinate toGeoCoordinate(MapPosition position);

  /// The width and height of the entire map, in pixels, at [zoom].
  ///
  /// Multiplying a [MapPosition] by this value yields a pixel position at that
  /// zoom. Fractional zoom values are supported, because Google Maps reports
  /// fractional zoom while a pinch gesture is in progress.
  double mapSizeInPixels(double zoom);
}
