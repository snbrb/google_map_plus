import 'cluster_dataset.dart';
import 'linear_point_index.dart';
import 'spatial_point_index.dart';
import 'uniform_grid_point_index.dart';

/// Chooses between scanning every point and building a grid.
///
/// ## What the measurements actually said
///
/// The expectation was a crossover: a grid costs a build pass and an offset
/// array, so below some dataset size it should not pay for itself.
///
/// There is no such crossover. [UniformGridPointIndex] measured faster than
/// [LinearPointIndex] at every size tested, down to 100 points, and never
/// slower — from 1.4× on a zoomed-out query up to 60× on a close one. Its build
/// cost is repaid within a handful of camera events at any size. See
/// `benchmark/results.md`.
///
/// So [linearScanThreshold] is conservatism rather than necessity. Its default
/// is the point at which a plain scan first takes as much as a microsecond;
/// below that neither choice is measurable, and not building a structure at all
/// is the simpler thing to do. Re-running the benchmark is the right way to
/// revisit it.
final class SpatialIndexSelector {
  /// Creates a selector that switches to a grid above [linearScanThreshold]
  /// points.
  const SpatialIndexSelector({this.linearScanThreshold = 256})
      : assert(linearScanThreshold >= 0, 'A threshold cannot be negative.');

  /// The dataset size at or below which a plain scan is used.
  final int linearScanThreshold;

  /// Builds the index best suited to [dataset].
  SpatialPointIndex select(ClusterDataset<Object?> dataset) =>
      dataset.length <= linearScanThreshold
          ? LinearPointIndex(dataset)
          : UniformGridPointIndex.build(dataset);
}
