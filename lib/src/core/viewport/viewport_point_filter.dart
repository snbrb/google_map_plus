import 'dart:typed_data';

import '../models/map_bounds.dart';

/// Selects the points that fall inside a region of the flat map.
///
/// This is the step that keeps clustering cheap. A dataset may hold 40,000
/// points while only 2,000 are anywhere near the screen; everything downstream
/// should only ever see those 2,000.
///
/// ## Why it takes typed arrays rather than objects
///
/// Filtering touches every candidate point, so it is the one place where the
/// cost of walking a `List<ClusterPoint>` — one pointer dereference and one
/// possible cache miss per point — actually shows up. Positions are therefore
/// held in two parallel [Float64List]s, which sit contiguously in memory and
/// can be scanned without allocating anything.
///
/// The result is a list of *indices* into those arrays rather than the points
/// themselves, so nothing is copied and no `ClusterPoint` object is touched
/// until something downstream genuinely needs one.
///
/// ## Relationship to the spatial index
///
/// This is a straight linear scan: its cost is proportional to the size of the
/// whole dataset, not to how much of it is visible. That is fast in absolute
/// terms and is the right thing for small datasets, but it is not the goal for
/// large ones. A later phase introduces a spatial index that consults only the
/// regions a query overlaps; this filter then becomes both its fallback for
/// small datasets and the oracle its correctness is checked against.
final class ViewportPointFilter {
  /// Creates a filter. Instances hold no state and are interchangeable.
  const ViewportPointFilter();

  /// Returns the indices of the points inside [bounds].
  ///
  /// [mapX] and [mapY] are parallel arrays of normalised map positions and must
  /// be the same length. Indices come back in ascending order here, simply
  /// because scanning in order produces them that way; the
  /// `SpatialPointIndex` contract this feeds does not promise sorted results.
  Int32List selectIndices({
    required Float64List mapX,
    required Float64List mapY,
    required MapBounds bounds,
  }) {
    assert(
      mapX.length == mapY.length,
      'Position arrays must be parallel: '
      'got ${mapX.length} x values and ${mapY.length} y values.',
    );

    // Counting first and filling second costs one extra sequential pass over
    // memory that is already in cache, and in exchange the result is allocated
    // exactly once at exactly the right size. The alternative — allocating for
    // the worst case and trimming — would throw away most of a 40,000-element
    // buffer on every camera change.
    var matchCount = 0;
    for (var index = 0; index < mapX.length; index++) {
      if (bounds.contains(mapX[index], mapY[index])) {
        matchCount++;
      }
    }

    final selected = Int32List(matchCount);
    var writeIndex = 0;
    for (var index = 0; index < mapX.length; index++) {
      if (bounds.contains(mapX[index], mapY[index])) {
        selected[writeIndex++] = index;
      }
    }
    return selected;
  }
}
