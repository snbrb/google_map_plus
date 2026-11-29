import 'geo_coordinate.dart';

/// A single geographic point handed to the clustering engine.
///
/// This is deliberately the smallest thing the engine can work with: a
/// position, a stable identity, and an optional reference back to whatever the
/// application actually cares about. The engine never inspects [data]; it only
/// carries it through so that a tap on a cluster can hand the application its
/// own objects back.
///
/// The type is generic over [T] so applications keep their own models rather
/// than converting into a package-specific one.
///
/// ```dart
/// final points = stores
///     .map((store) => ClusterPoint<Store>(
///           id: store.id,
///           latitude: store.latitude,
///           longitude: store.longitude,
///           data: store,
///         ))
///     .toList();
/// ```
final class ClusterPoint<T> {
  /// Creates a point at [latitude] and [longitude], identified by [id].
  const ClusterPoint({
    required this.id,
    required this.latitude,
    required this.longitude,
    this.data,
  });

  /// Identity of this point, stable across rebuilds of the dataset.
  ///
  /// Used to build the marker id of an unclustered point, so that a marker
  /// which survives a camera change is never needlessly recreated.
  final String id;

  /// Degrees north of the equator. Negative values are south.
  final double latitude;

  /// Degrees east of the prime meridian. Negative values are west.
  final double longitude;

  /// The application's own object for this point, carried through untouched.
  final T? data;

  /// This point's position as a [GeoCoordinate].
  GeoCoordinate get coordinate => GeoCoordinate(latitude, longitude);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClusterPoint<T> &&
          other.id == id &&
          other.latitude == latitude &&
          other.longitude == longitude &&
          other.data == data;

  @override
  int get hashCode => Object.hash(id, latitude, longitude, data);

  @override
  String toString() => 'ClusterPoint($id, $latitude, $longitude)';
}
