import 'dart:ui' show Offset;

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/diffing/cluster_diff.dart';
import '../../core/models/cluster_entry.dart';
import 'cluster_icon_cache.dart';
import 'cluster_icon_style.dart';
import 'cluster_marker_builder.dart';
import 'marker_spread.dart';

/// Prefix of the id of every cluster marker the drop-in widget creates.
const String clusterMarkerIdPrefix = 'gmap_plus_cluster:';

/// Builds markers for a dataset that is itself made of [Marker]s.
///
/// Internal to the drop-in `GoogleMapPlus`: a lone point is handed back as the
/// caller's own marker, untouched, and only clusters are drawn by the package.
final class MarkerSetBuilder implements ClusterMarkerBuilder<Marker> {
  /// Creates a builder.
  MarkerSetBuilder({
    required this.style,
    required this.markerType,
    required this.onClusterTap,
    ClusterIconCache? iconCache,
  }) : _iconCache = iconCache ?? ClusterIconCache();

  final ClusterIconCache _iconCache;

  // Held against the marker objects, so it is forgotten along with them.
  final Expando<(int, Iterable<MarkerId> Function())> _members =
      Expando<(int, Iterable<MarkerId> Function())>();

  /// How many markers the bubble [marker] stands for, and their ids.
  (int, Iterable<MarkerId> Function())? membersOf(Marker marker) =>
      _members[marker];

  // Read through functions so the widget can change them without replacing the
  // controller that owns this builder.
  /// The current bubble appearance.
  final ClusterIconStyle Function() style;

  /// The kind of marker the map accepts.
  final GoogleMapMarkerType Function() markerType;

  /// Called when a cluster bubble is tapped.
  final void Function(LatLng position, List<Marker> markers) onClusterTap;

  @override
  Future<Set<Marker>> buildMarkers(
    List<ClusterEntry<Marker>> entries, {
    required double devicePixelRatio,
  }) async {
    // Past the maximum cluster zoom, markers on one spot arrive one by one and
    // would hide each other, so they share a bubble that can be spread out.
    final spots = <(int, int), List<Marker>>{};
    final pending = <Future<Marker>>[];
    for (final entry in entries) {
      switch (entry) {
        case SinglePointEntry<Marker>():
          final marker = entry.point.data!;
          spots.putIfAbsent(spotOf(marker.position), () => []).add(marker);
        case PointClusterEntry<Marker>():
          pending.add(
            _bubble(
              id: entry.id,
              position: LatLng(
                entry.position.latitude,
                entry.position.longitude,
              ),
              pointCount: entry.pointCount,
              members: () => [for (final point in entry.points) point.data!],
              devicePixelRatio: devicePixelRatio,
            ),
          );
      }
    }
    for (final MapEntry(key: spot, value: stack) in spots.entries) {
      pending.add(
        stack.length == 1
            ? Future<Marker>.value(stack.single)
            : _bubble(
                id: 'spot:${spot.$1}:${spot.$2}',
                position: stack.first.position,
                pointCount: stack.length,
                members: () => stack,
                devicePixelRatio: devicePixelRatio,
              ),
      );
    }
    final markers = await Future.wait(pending);
    return markers.toSet();
  }

  @override
  Future<Set<Marker>> applyDiff(
    ClusterDiff<Marker> diff, {
    required Set<Marker> previousMarkers,
    required double devicePixelRatio,
  }) =>
      // Lone markers cost nothing and cluster icons are cached, so there is
      // nothing worth carrying over from the previous frame.
      buildMarkers(<ClusterEntry<Marker>>[
        ...diff.unchanged,
        ...diff.added,
        for (final change in diff.updated) change.current,
      ], devicePixelRatio: devicePixelRatio);

  Future<Marker> _bubble({
    required String id,
    required LatLng position,
    required int pointCount,
    required List<Marker> Function() members,
    required double devicePixelRatio,
  }) async {
    final markerId = MarkerId('$clusterMarkerIdPrefix$id');
    final icon = await _iconCache.resolve(
      pointCount: pointCount,
      style: style(),
      devicePixelRatio: devicePixelRatio,
    );
    void onTap() => onClusterTap(position, members());
    const anchor = Offset(0.5, 0.5);
    final marker = markerType() == GoogleMapMarkerType.advancedMarker
        ? AdvancedMarker(
            markerId: markerId,
            position: position,
            icon: icon,
            anchor: anchor,
            onTap: onTap,
          )
        : Marker(
            markerId: markerId,
            position: position,
            icon: icon,
            anchor: anchor,
            onTap: onTap,
          );
    _members[marker] = (
      pointCount,
      () => members().map((member) => member.markerId),
    );
    return marker;
  }
}
