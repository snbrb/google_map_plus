import '../clustering/clustering_configuration.dart';
import '../clustering/clustering_engine.dart';
import '../clustering/grid_clustering_engine.dart';
import '../clustering/marker_budget_policy.dart';
import '../dataset/cluster_dataset.dart';
import '../dataset/spatial_index_selector.dart';
import '../dataset/spatial_point_index.dart';
import '../models/clustering_result.dart';
import '../models/geo_viewport.dart';
import 'clustering_runner.dart';

/// Clusters on the calling isolate.
///
/// The default, and the right choice at the sizes this package targets. At
/// 40,000 points a full pass takes a few hundred microseconds — comfortably
/// inside a frame, and cheaper than the cost of talking to another isolate at
/// all.
///
/// It keeps the spatial index between calls, rebuilding it only when the
/// dataset changes, because that is the one operation whose cost scales with
/// the total number of points rather than with what is visible.
final class SynchronousClusteringRunner<T> implements ClusteringRunner<T> {
  /// Creates a runner.
  SynchronousClusteringRunner({
    ClusteringEngine engine = const GridClusteringEngine(),
    MarkerBudgetPolicy budgetPolicy = const AdaptiveRadiusBudgetPolicy(),
    SpatialIndexSelector indexSelector = const SpatialIndexSelector(),
  })  : _engine = engine,
        _budgetPolicy = budgetPolicy,
        _indexSelector = indexSelector;

  final ClusteringEngine _engine;
  final MarkerBudgetPolicy _budgetPolicy;
  final SpatialIndexSelector _indexSelector;

  ClusterDataset<T>? _indexedDataset;
  SpatialPointIndex? _index;

  @override
  Future<ClusteringResult<T>> run({
    required ClusterDataset<T> dataset,
    required GeoViewport viewport,
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) async {
    if (!identical(dataset, _indexedDataset)) {
      _indexedDataset = dataset;
      _index = _indexSelector.select(dataset);
    }

    return _budgetPolicy.apply<T>(
      engine: _engine,
      dataset: dataset,
      index: _index!,
      viewport: viewport,
      configuration: configuration,
    );
  }

  @override
  Future<void> dispose() async {
    _indexedDataset = null;
    _index = null;
  }
}
