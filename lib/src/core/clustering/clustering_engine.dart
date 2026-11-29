import '../dataset/cluster_dataset.dart';
import '../dataset/spatial_point_index.dart';
import '../models/clustering_result.dart';
import '../models/geo_viewport.dart';
import 'clustering_configuration.dart';

/// Turns a dataset and a camera position into the set of markers and clusters
/// that should currently be on the map.
///
/// The interface exists so that clustering strategy is a choice rather than an
/// assumption, and so that tests and the marker budget can drive clustering
/// without depending on how it is implemented.
///
/// Implementations must be **deterministic**: the same dataset, viewport and
/// configuration must produce the same result, every time, in the same order.
/// Everything downstream — diffing markers, reusing icons, not making clusters
/// jump around — rests on that.
abstract interface class ClusteringEngine {
  /// Clusters the points of [dataset] that are relevant to [viewport].
  ///
  /// [index] must have been built over [dataset]; it is passed in rather than
  /// built here because it is reused across camera changes and rebuilt only
  /// when the data changes.
  ClusteringResult<T> cluster<T>({
    required ClusterDataset<T> dataset,
    required SpatialPointIndex index,
    required GeoViewport viewport,
    ClusteringConfiguration configuration,
  });
}
