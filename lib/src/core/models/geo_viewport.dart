import 'geo_coordinate.dart';

/// The region of the globe a map is currently showing, plus the zoom it is
/// showing it at.
///
/// This is the package's own description of a camera position, expressed in
/// degrees. The Google Maps integration layer builds one of these from
/// `GoogleMapController.getVisibleRegion()` and the current `CameraPosition`;
/// the clustering core never sees Google's types.
///
/// ## Bounds can wrap across the antimeridian
///
/// A viewport centred on the Pacific is perfectly ordinary and perfectly
/// awkward: its south-west corner can sit at longitude 170 while its north-east
/// corner sits at longitude -170. The rectangle has *wrapped* around the back
/// of the globe, and [southWest] is then numerically greater than [northEast].
///
/// Any code testing whether a longitude falls inside such a viewport has to
/// switch from "greater than the west edge **and** less than the east edge" to
/// "greater than the west edge **or** less than the east edge". Getting this
/// wrong makes the map go blank in the Pacific and nowhere else, which is a
/// memorable way to find out about it.
///
/// [isWrappedAcrossAntimeridian] reports the condition. Latitude never wraps,
/// so only longitude needs the treatment.
final class GeoViewport {
  /// Creates a viewport from its two opposite corners and a [zoom].
  const GeoViewport({
    required this.southWest,
    required this.northEast,
    required this.zoom,
  });

  /// The south-west corner of the visible region.
  final GeoCoordinate southWest;

  /// The north-east corner of the visible region.
  final GeoCoordinate northEast;

  /// The map's current zoom level.
  ///
  /// Google Maps reports fractional values while a pinch gesture is in
  /// progress, so this is a `double` rather than an `int`.
  final double zoom;

  /// Whether this viewport crosses the antimeridian, the 180th meridian.
  ///
  /// True when the west edge has a numerically greater longitude than the east
  /// edge, which happens whenever the visible region wraps around the back of
  /// the globe.
  bool get isWrappedAcrossAntimeridian =>
      southWest.longitude > northEast.longitude;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeoViewport &&
          other.southWest == southWest &&
          other.northEast == northEast &&
          other.zoom == zoom;

  @override
  int get hashCode => Object.hash(southWest, northEast, zoom);

  @override
  String toString() => 'GeoViewport($southWest → $northEast, zoom $zoom)';
}
