import 'dart:typed_data';

import '../models/map_bounds.dart';
import '../viewport/viewport_point_filter.dart';
import 'cluster_dataset.dart';
import 'spatial_point_index.dart';

/// A [SpatialPointIndex] that simply scans every point.
///
/// There is no structure here and nothing to build, which is exactly the point.
/// For a few thousand points a contiguous scan of two [Float64List]s is faster
/// than anything that has to be constructed first, and it costs no memory
/// beyond the dataset itself.
///
/// It also serves a second purpose that outlasts its usefulness as a fast path:
/// it is the oracle. Its behaviour is obvious enough to reason about directly,
/// so the grid index is checked against it rather than against a hand-written
/// list of expected answers.
final class LinearPointIndex implements SpatialPointIndex {
  /// Creates an index over [dataset]. Nothing is precomputed.
  LinearPointIndex(ClusterDataset<Object?> dataset)
      : _mapX = dataset.mapX,
        _mapY = dataset.mapY;

  static const ViewportPointFilter _filter = ViewportPointFilter();

  final Float64List _mapX;
  final Float64List _mapY;

  @override
  int get pointCount => _mapX.length;

  @override
  Int32List queryBounds(MapBounds bounds) =>
      _filter.selectIndices(mapX: _mapX, mapY: _mapY, bounds: bounds);
}
