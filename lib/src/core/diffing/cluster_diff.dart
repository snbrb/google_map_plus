import '../models/cluster_entry.dart';

/// An entry that survived from one frame to the next but is no longer the same.
final class ChangedClusterEntry<T> {
  /// Pairs the old and new versions of one entry.
  const ChangedClusterEntry({required this.previous, required this.current});

  /// How the entry looked in the previous result.
  final ClusterEntry<T> previous;

  /// How it looks now.
  final ClusterEntry<T> current;

  /// Whether the number of points it stands for changed.
  bool get hasCountChanged => previous.pointCount != current.pointCount;

  /// Whether it moved.
  bool get hasMoved => previous.mapPosition != current.mapPosition;

  @override
  String toString() => 'ChangedClusterEntry(${current.id}: '
      '${previous.pointCount} → ${current.pointCount})';
}

/// What changed between two clustering results.
///
/// ## Why this is worth computing
///
/// `google_maps_flutter` already diffs the marker set it is given, by id. So
/// this is not about telling the map what changed — it is about not doing the
/// work of *describing* markers that did not change.
///
/// Building a marker means allocating a `Marker`, a `MarkerId`, a `LatLng` and
/// a tap closure, and awaiting an icon. For a frame of five hundred markers
/// that is thousands of allocations and five hundred asynchronous hops, all on
/// the UI isolate, repeated on every camera event.
///
/// A small pan changes almost nothing. Knowing precisely which entries are
/// genuinely new means the previous frame's marker objects can be handed
/// straight back for the rest.
///
/// ## Why so much stays unchanged
///
/// Because the clustering grid is anchored to the map rather than the viewport,
/// and zoom is quantized into bands, a cluster keeps its identity, its size and
/// its position for as long as the camera stays within one zoom band. Panning
/// changes only which entries are in frame — never what they are. That is what
/// makes [unchanged] the overwhelming majority in normal use.
final class ClusterDiff<T> {
  /// Creates a diff. Prefer `ClusterDiffCalculator` over building one by hand.
  const ClusterDiff({
    required this.added,
    required this.removed,
    required this.updated,
    required this.unchanged,
  });

  /// A diff describing no change at all.
  static ClusterDiff<T> empty<T>() => ClusterDiff<T>(
        added: const [],
        removed: const [],
        updated: const [],
        unchanged: const [],
      );

  /// Entries that were not in the previous result.
  final List<ClusterEntry<T>> added;

  /// Entries that were in the previous result and are gone.
  final List<ClusterEntry<T>> removed;

  /// Entries present in both, but changed in size or position.
  ///
  /// Rare in practice: within one zoom band a surviving id implies a surviving
  /// cell, and therefore the same members. Entries land here when the *data*
  /// changed, not when the camera did.
  final List<ChangedClusterEntry<T>> updated;

  /// Entries present in both and identical, whose markers can be reused as they
  /// are.
  final List<ClusterEntry<T>> unchanged;

  /// Whether nothing changed at all.
  bool get isEmpty => added.isEmpty && removed.isEmpty && updated.isEmpty;

  /// Whether anything changed.
  bool get isNotEmpty => !isEmpty;

  /// How many markers need building or discarding.
  int get changedCount => added.length + removed.length + updated.length;

  /// How many entries the new result holds.
  int get currentEntryCount => added.length + updated.length + unchanged.length;

  /// The share of the new frame that can be reused verbatim, from 0 to 1.
  ///
  /// A useful thing to watch while panning: it should sit close to 1. A value
  /// that collapses on every camera move means clusters are being rebuilt when
  /// they should be holding still, and something upstream has broken.
  double get reuseRatio =>
      currentEntryCount == 0 ? 1 : unchanged.length / currentEntryCount;

  @override
  String toString() => 'ClusterDiff(+${added.length} -${removed.length} '
      '~${updated.length} =${unchanged.length})';
}
