import '../clustering/clustering_configuration.dart';
import '../dataset/cluster_dataset.dart';
import '../models/clustering_result.dart';
import '../models/geo_viewport.dart';
import '../projection/map_projection.dart';
import '../projection/web_mercator_projection.dart';
import 'clustering_runner.dart';
import 'synchronous_clustering_runner.dart';

/// The web version of `IsolateClusteringRunner`.
///
/// Web has no isolates, so this clusters on the main thread. It has the same
/// API as the native runner, so the same code compiles for every platform.
final class IsolateClusteringRunner<T> implements ClusteringRunner<T> {
  /// Creates a runner.
  IsolateClusteringRunner({this.projection = const WebMercatorProjection()});

  /// Unused on web, where results never leave the caller's dataset.
  final MapProjection projection;

  final SynchronousClusteringRunner<T> _runner =
      SynchronousClusteringRunner<T>();
  var _isDisposed = false;

  /// Always false: there is no worker on web.
  bool get isRunning => false;

  /// Does nothing on web.
  Future<void> warmUp() async {}

  @override
  Future<ClusteringResult<T>> run({
    required ClusterDataset<T> dataset,
    required GeoViewport viewport,
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) {
    if (_isDisposed) {
      throw StateError('This runner has been disposed.');
    }
    return _runner.run(
      dataset: dataset,
      viewport: viewport,
      configuration: configuration,
    );
  }

  @override
  Future<void> dispose() {
    _isDisposed = true;
    return _runner.dispose();
  }
}
