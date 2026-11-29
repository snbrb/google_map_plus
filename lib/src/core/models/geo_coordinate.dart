/// An immutable geographic position expressed in degrees.
///
/// This type exists so the clustering core never has to depend on
/// `google_maps_flutter`'s `LatLng`. Keeping the core free of that dependency
/// is what allows the whole clustering pipeline to be unit tested without a
/// map, benchmarked without a device, and moved onto a background isolate
/// later without a rewrite.
///
/// Values are stored exactly as supplied. Clamping and wrapping are the
/// responsibility of the projection, not of this value object, so that a
/// coordinate always round-trips through storage unchanged.
final class GeoCoordinate {
  /// Creates a coordinate from [latitude] and [longitude], both in degrees.
  const GeoCoordinate(this.latitude, this.longitude);

  /// Degrees north of the equator. Negative values are south.
  final double latitude;

  /// Degrees east of the prime meridian. Negative values are west.
  final double longitude;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeoCoordinate &&
          other.latitude == latitude &&
          other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);

  @override
  String toString() => 'GeoCoordinate($latitude, $longitude)';
}
