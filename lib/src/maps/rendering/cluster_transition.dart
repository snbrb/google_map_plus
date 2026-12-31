import 'package:google_maps_flutter/google_maps_flutter.dart';

/// One marker of a drawn frame, and the caller's markers it stands for.
final class DrawnMarker {
  /// Describes [marker], standing for [count] of the caller's markers.
  const DrawnMarker(this.marker, this.count, this.members);

  /// What is on the map.
  final Marker marker;

  /// How many markers it stands for.
  final int count;

  /// Their ids, resolved only when a transition needs them.
  final Iterable<MarkerId> Function() members;
}

/// A marker sliding from one position to another.
final class MarkerMove {
  /// Moves [marker] from [from] to [to].
  const MarkerMove(this.marker, this.from, this.to, {required this.isLeaving});

  /// The marker being moved.
  final Marker marker;

  /// Where it starts.
  final LatLng from;

  /// Where it ends.
  final LatLng to;

  /// Whether it is no longer part of the frame, and goes once it arrives.
  final bool isLeaving;

  /// The position [progress] of the way there, from 0 to 1.
  LatLng at(double progress) {
    // The short way round, which may be across the antimeridian.
    var across = to.longitude - from.longitude;
    if (across > 180) {
      across -= 360;
    } else if (across < -180) {
      across += 360;
    }
    return LatLng(
      from.latitude + (to.latitude - from.latitude) * progress,
      from.longitude + across * progress,
    );
  }
}

/// The moves that turn the [previous] frame into the [next] one.
///
/// When a cluster splits, its parts slide out from where it was. When markers
/// merge, they slide into their new cluster. Anything else, such as a marker
/// coming into view, just appears.
List<MarkerMove> planTransition(
  Map<MarkerId, DrawnMarker> previous,
  Map<MarkerId, DrawnMarker> next,
) {
  final arriving = <DrawnMarker>[
    for (final entry in next.entries)
      if (!previous.containsKey(entry.key)) entry.value,
  ];
  final leaving = <DrawnMarker>[
    for (final entry in previous.entries)
      if (!next.containsKey(entry.key)) entry.value,
  ];
  if (arriving.isEmpty || leaving.isEmpty) {
    return const <MarkerMove>[];
  }

  Map<MarkerId, DrawnMarker> byMember(List<DrawnMarker> drawn) => {
    for (final one in drawn)
      for (final id in one.members()) id: one,
  };
  final before = byMember(leaving);
  final after = byMember(arriving);

  return <MarkerMove>[
    for (final one in arriving)
      if (before[one.members().first] case final parent?
          when parent.count > one.count)
        MarkerMove(
          one.marker,
          parent.marker.position,
          one.marker.position,
          isLeaving: false,
        ),
    for (final one in leaving)
      if (after[one.members().first] case final parent?
          when parent.count > one.count)
        MarkerMove(
          one.marker,
          one.marker.position,
          parent.marker.position,
          isLeaving: true,
        ),
  ];
}
