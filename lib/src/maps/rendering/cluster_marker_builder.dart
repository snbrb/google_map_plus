import 'dart:ui' show Offset;

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/diffing/cluster_diff.dart';
import '../../core/models/cluster_entry.dart';
import 'cluster_icon_cache.dart';
import 'cluster_icon_style.dart';

/// Called when the user taps a cluster.
typedef ClusterTapCallback<T> = void Function(PointClusterEntry<T> cluster);

/// Called when the user taps an individual point.
typedef PointTapCallback<T> = void Function(SinglePointEntry<T> point);

/// Turns clustering results into Google Maps markers.
///
/// This is the architectural boundary the package is built around. Everything
/// before it answers *what should be on the map*; this answers *how it should
/// look*. Nothing on the far side of it knows Google Maps exists, which is what
/// keeps the engine testable without a device and portable to another renderer.
///
/// It is an interface because appearance is the thing applications most want to
/// own. Replacing it costs nothing and requires no fork.
abstract interface class ClusterMarkerBuilder<T> {
  /// Builds every marker for one clustering pass.
  Future<Set<Marker>> buildMarkers(
    List<ClusterEntry<T>> entries, {
    required double devicePixelRatio,
  });

  /// Builds only what [diff] says changed, reusing the rest of
  /// [previousMarkers] as they are.
  ///
  /// Describing a marker is not free — a `Marker`, a `MarkerId`, a `LatLng`, a
  /// tap closure, and an awaited icon each time. A small pan leaves nearly
  /// every marker untouched, so nearly all of that work can simply not happen.
  Future<Set<Marker>> applyDiff(
    ClusterDiff<T> diff, {
    required Set<Marker> previousMarkers,
    required double devicePixelRatio,
  });
}

/// The built-in look: a numbered bubble for clusters, the standard pin for
/// individual points.
final class DefaultClusterMarkerBuilder<T> implements ClusterMarkerBuilder<T> {
  /// Creates a builder.
  ///
  /// Supplying an [iconCache] shared across rebuilds is what makes panning
  /// cheap; the default creates one, which is right for a single map.
  DefaultClusterMarkerBuilder({
    ClusterIconCache? iconCache,
    this.style = const ClusterIconStyle(),
    this.pointIcon,
    this.onClusterTap,
    this.onPointTap,
  }) : iconCache = iconCache ?? ClusterIconCache();

  /// The cache the drawn icons are kept in.
  final ClusterIconCache iconCache;

  /// How cluster bubbles look.
  final ClusterIconStyle style;

  /// The icon for an individual point, or null for the platform default pin.
  final BitmapDescriptor? pointIcon;

  /// Called when a cluster marker is tapped.
  ///
  /// Left null deliberately: whether tapping should zoom in, open a sheet, or
  /// do nothing at all is the application's decision, and guessing would make
  /// the package harder to use rather than easier.
  final ClusterTapCallback<T>? onClusterTap;

  /// Called when an individual point's marker is tapped.
  final PointTapCallback<T>? onPointTap;

  @override
  Future<Set<Marker>> buildMarkers(
    List<ClusterEntry<T>> entries, {
    required double devicePixelRatio,
  }) async {
    // Icons are requested for every entry before any is awaited, so identical
    // clusters collapse onto one drawing inside the cache and the distinct ones
    // are drawn concurrently rather than one after another.
    final pending = <Future<Marker>>[
      for (final entry in entries)
        _buildMarker(entry, devicePixelRatio: devicePixelRatio),
    ];
    return (await Future.wait(pending)).toSet();
  }

  @override
  Future<Set<Marker>> applyDiff(
    ClusterDiff<T> diff, {
    required Set<Marker> previousMarkers,
    required double devicePixelRatio,
  }) async {
    final previousById = <String, Marker>{
      for (final marker in previousMarkers) marker.markerId.value: marker,
    };

    final markers = <Marker>{};
    final pending = <Future<Marker>>[];

    for (final entry in diff.unchanged) {
      final existing = previousById[entry.id];
      if (existing != null) {
        // Handed back as the same object. Unchanged means the id, size and
        // position all match, so the marker already describes this entry
        // exactly and there is nothing to rebuild.
        markers.add(existing);
      } else {
        // The caller's previous marker set did not match the previous result
        // it was derived from. Rebuilding is the safe reading of that.
        pending.add(_buildMarker(entry, devicePixelRatio: devicePixelRatio));
      }
    }

    for (final entry in diff.added) {
      pending.add(_buildMarker(entry, devicePixelRatio: devicePixelRatio));
    }
    for (final change in diff.updated) {
      pending.add(
        _buildMarker(change.current, devicePixelRatio: devicePixelRatio),
      );
    }

    markers.addAll(await Future.wait(pending));
    return markers;
  }

  Future<Marker> _buildMarker(
    ClusterEntry<T> entry, {
    required double devicePixelRatio,
  }) async {
    final position = LatLng(
      entry.position.latitude,
      entry.position.longitude,
    );

    return switch (entry) {
      SinglePointEntry<T>() => Marker(
          // The entry's own id, so a marker that survives a camera change is
          // recognised as the same marker rather than replaced.
          markerId: MarkerId(entry.id),
          position: position,
          icon: pointIcon ?? BitmapDescriptor.defaultMarker,
          onTap: onPointTap == null ? null : () => onPointTap!(entry),
        ),
      PointClusterEntry<T>() => Marker(
          markerId: MarkerId(entry.id),
          position: position,
          icon: await iconCache.resolve(
            pointCount: entry.pointCount,
            style: style,
            devicePixelRatio: devicePixelRatio,
          ),
          // Centred on its position: a cluster stands for an area, not for a
          // pin stuck at a point.
          anchor: const Offset(0.5, 0.5),
          onTap: onClusterTap == null ? null : () => onClusterTap!(entry),
        ),
    };
  }
}
