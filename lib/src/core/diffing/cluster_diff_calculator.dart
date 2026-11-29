import '../models/cluster_entry.dart';
import '../models/clustering_result.dart';
import 'cluster_diff.dart';

/// Works out what changed between two clustering results.
///
/// Comparison is by [ClusterEntry.id], which is exactly why those ids were made
/// stable. A cluster's id is built from its zoom band and its absolute grid
/// cell, so it survives panning; an individual point's id is the point's own.
/// Matching on identity rather than on position is what lets a marker be
/// recognised as *the same marker* rather than rebuilt.
///
/// ## When to pass no previous result
///
/// Pass `previous: null` whenever the dataset itself was replaced, even if the
/// new result looks similar. Reuse hands the previous frame's marker objects
/// back, and those markers carry tap callbacks holding the *old* dataset. Where
/// the data changed underneath them, that is a stale reference dressed up as an
/// optimisation.
final class ClusterDiffCalculator {
  /// Creates a calculator. It holds no state.
  const ClusterDiffCalculator();

  /// Compares [current] against [previous].
  ///
  /// A null [previous] means everything is new, which is the correct answer for
  /// a first frame and for one following a dataset change.
  ClusterDiff<T> calculateDifference<T>({
    required ClusteringResult<T> current,
    ClusteringResult<T>? previous,
  }) {
    if (previous == null || previous.entries.isEmpty) {
      return ClusterDiff<T>(
        added: List<ClusterEntry<T>>.of(current.entries),
        removed: const [],
        updated: const [],
        unchanged: const [],
      );
    }

    if (current.entries.isEmpty) {
      return ClusterDiff<T>(
        added: const [],
        removed: List<ClusterEntry<T>>.of(previous.entries),
        updated: const [],
        unchanged: const [],
      );
    }

    final previousById = <String, ClusterEntry<T>>{
      for (final entry in previous.entries) entry.id: entry,
    };

    final added = <ClusterEntry<T>>[];
    final updated = <ChangedClusterEntry<T>>[];
    final unchanged = <ClusterEntry<T>>[];

    for (final entry in current.entries) {
      // Removing rather than reading leaves the map holding exactly the entries
      // that no longer appear, so the removals fall out for free instead of
      // needing a second pass.
      final match = previousById.remove(entry.id);
      if (match == null) {
        added.add(entry);
      } else if (_isSame(match, entry)) {
        unchanged.add(entry);
      } else {
        updated.add(ChangedClusterEntry<T>(previous: match, current: entry));
      }
    }

    return ClusterDiff<T>(
      added: added,
      removed: previousById.values.toList(),
      updated: updated,
      unchanged: unchanged,
    );
  }

  /// Whether two entries sharing an id are interchangeable on screen.
  ///
  /// Only what the map can show is compared. Two entries with the same id,
  /// count and position draw the same marker, whatever differs inside them.
  static bool _isSame<T>(ClusterEntry<T> previous, ClusterEntry<T> current) =>
      previous.pointCount == current.pointCount &&
      previous.mapPosition == current.mapPosition;
}
