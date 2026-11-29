import '../clustering/clustering_configuration.dart';
import '../dataset/cluster_dataset.dart';
import '../models/clustering_result.dart';
import '../models/geo_viewport.dart';

/// Runs the clustering pipeline, wherever it happens to run.
///
/// The pipeline is synchronous and lives on the calling isolate by default,
/// which is the right answer at the sizes this package targets — 40,000 points
/// cluster in a few hundred microseconds. A runner exists so that stops being a
/// structural assumption: moving the work off the UI isolate becomes a
/// substitution rather than a redesign.
///
/// The interface is asynchronous even though the default implementation is not,
/// because a synchronous interface could never have been made asynchronous
/// later without changing every call site.
abstract interface class ClusteringRunner<T> {
  /// Clusters [dataset] for [viewport].
  ///
  /// Implementations that keep their own copy of the dataset use [dataset] to
  /// detect that it has changed, and to rebind their results to the caller's
  /// objects.
  Future<ClusteringResult<T>> run({
    required ClusterDataset<T> dataset,
    required GeoViewport viewport,
    ClusteringConfiguration configuration,
  });

  /// Releases anything the runner is holding, such as a worker isolate.
  Future<void> dispose();
}
