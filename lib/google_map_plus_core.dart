/// The clustering engine of `google_map_plus`, with no dependency on Flutter
/// or on Google Maps.
///
/// Import this library when you want the clustering pipeline on its own: in
/// unit tests, in benchmarks, on a background isolate, or behind a different
/// map renderer. Everything exported here answers the question *"what should
/// currently appear on the map?"* and nothing here decides *"how should it be
/// drawn?"*.
///
/// For the Google Maps rendering layer as well, import
/// `package:google_map_plus/google_map_plus.dart` instead.
library;

export 'src/core/clustering/clustering_configuration.dart';
export 'src/core/clustering/clustering_engine.dart';
export 'src/core/clustering/grid_clustering_engine.dart';
export 'src/core/clustering/marker_budget_policy.dart';
export 'src/core/dataset/cluster_dataset.dart';
export 'src/core/dataset/linear_point_index.dart';
export 'src/core/dataset/spatial_index_selector.dart';
export 'src/core/dataset/spatial_point_index.dart';
export 'src/core/dataset/uniform_grid_point_index.dart';
export 'src/core/diffing/cluster_diff.dart';
export 'src/core/diffing/cluster_diff_calculator.dart';
export 'src/core/models/cluster_entry.dart';
export 'src/core/models/cluster_point.dart';
export 'src/core/models/clustering_result.dart';
export 'src/core/models/geo_coordinate.dart';
export 'src/core/models/geo_viewport.dart';
export 'src/core/models/map_bounds.dart';
export 'src/core/models/map_position.dart';
export 'src/core/projection/map_projection.dart';
export 'src/core/projection/web_mercator_projection.dart';
export 'src/core/runner/cluster_layout.dart';
export 'src/core/runner/clustering_runner.dart';
export 'src/core/runner/isolate_clustering_runner.dart'
    if (dart.library.js_interop) 'src/core/runner/web_clustering_runner.dart';
export 'src/core/runner/synchronous_clustering_runner.dart';
export 'src/core/viewport/viewport_padding_calculator.dart';
export 'src/core/viewport/viewport_point_filter.dart';
