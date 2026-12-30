import 'dart:ui' show Offset;

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/diffing/cluster_diff.dart';
import '../../core/models/cluster_entry.dart';
import 'cluster_icon_cache.dart';
import 'cluster_icon_style.dart';
import 'cluster_marker_builder.dart';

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
    final markers = await Future.wait(<Future<Marker>>[
      for (final entry in entries) _build(entry, devicePixelRatio),
    ]);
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

  Future<Marker> _build(
    ClusterEntry<Marker> entry,
    double devicePixelRatio,
  ) async {
    switch (entry) {
      case SinglePointEntry<Marker>():
        return entry.point.data!;
      case PointClusterEntry<Marker>():
        final id = MarkerId('$clusterMarkerIdPrefix${entry.id}');
        final position = LatLng(
          entry.position.latitude,
          entry.position.longitude,
        );
        final icon = await _iconCache.resolve(
          pointCount: entry.pointCount,
          style: style(),
          devicePixelRatio: devicePixelRatio,
        );
        void onTap() => onClusterTap(position, <Marker>[
          for (final point in entry.points) point.data!,
        ]);
        const anchor = Offset(0.5, 0.5);
        return markerType() == GoogleMapMarkerType.advancedMarker
            ? AdvancedMarker(
                markerId: id,
                position: position,
                icon: icon,
                anchor: anchor,
                onTap: onTap,
              )
            : Marker(
                markerId: id,
                position: position,
                icon: icon,
                anchor: anchor,
                onTap: onTap,
              );
    }
  }
}
