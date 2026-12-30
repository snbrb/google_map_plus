import 'dart:typed_data';

import '../models/cluster_point.dart';
import '../models/map_position.dart';
import '../projection/map_projection.dart';
import '../projection/web_mercator_projection.dart';

/// A collection of points prepared once for repeated clustering.
///
/// ## What "prepared" means
///
/// Two things happen at construction, and neither ever happens again:
///
/// 1. Every point is projected onto the flat map. Projection costs a `sin` and
///    a `log` per point; doing it here means a camera change never pays for it.
/// 2. The resulting positions are copied into two parallel [Float64List]s.
///
/// The second point is the one that is easy to underrate. Filtering has to
/// examine every candidate point, so it is the one place where walking a
/// `List<ClusterPoint>` — a pointer dereference and a likely cache miss per
/// point — actually shows up in a frame budget. Two `Float64List`s sit
/// contiguously in memory and can be scanned without allocating anything.
///
/// The public API still speaks in [ClusterPoint] objects. The arrays are how
/// the engine gets its work done, not what callers deal in.
///
/// ## Indices are the currency
///
/// Everything downstream — filtering, indexing, clustering — passes around
/// *indices* into these arrays rather than points. A [ClusterPoint] object is
/// only ever reached for when something genuinely needs one, such as a tap
/// handler asking what is inside a cluster.
///
/// Instances are immutable. Changing the dataset means building a new one,
/// which is deliberate: a half-updated dataset would silently corrupt every
/// index built over it.
final class ClusterDataset<T> {
  const ClusterDataset._(this._points, this.mapX, this.mapY);

  /// Projects [points] onto the flat map and stores them ready for clustering.
  ///
  /// Runs in a single pass and is the only expensive operation in the whole
  /// pipeline that scales with the *total* dataset size rather than with how
  /// much of it is visible. Call it when the data changes, not when the camera
  /// does.
  factory ClusterDataset.fromPoints(
    List<ClusterPoint<T>> points, {
    MapProjection projection = const WebMercatorProjection(),
  }) {
    final count = points.length;
    final mapX = Float64List(count);
    final mapY = Float64List(count);

    for (var index = 0; index < count; index++) {
      final point = points[index];
      final position = projection.toMapPosition(
        point.latitude,
        point.longitude,
      );
      mapX[index] = position.x;
      mapY[index] = position.y;
    }

    return ClusterDataset._(List<ClusterPoint<T>>.of(points), mapX, mapY);
  }

  /// Builds a dataset from positions that are already projected, with no point
  /// objects behind them.
  ///
  /// For callers that hold coordinates but not the objects they describe. The
  /// worker isolate is the case this exists for: it receives two arrays, runs
  /// the engine over them, and answers in indices — it never reads a point, so
  /// building hundreds of thousands of them would be pure waste. Skipping both
  /// the objects and the projection is most of the cost of handing a dataset to
  /// a worker.
  ///
  /// [pointAt] synthesises a placeholder rather than returning real data, so a
  /// result from such a dataset is only meaningful once its indices have been
  /// rebound to a real one. Do not use this to hold data you intend to read
  /// back.
  static ClusterDataset<T> forGeometry<T>({
    required Float64List mapX,
    required Float64List mapY,
  }) {
    assert(
      mapX.length == mapY.length,
      'Position arrays must be parallel: '
      'got ${mapX.length} x values and ${mapY.length} y values.',
    );
    return ClusterDataset<T>._(null, mapX, mapY);
  }

  /// An empty dataset.
  static ClusterDataset<T> empty<T>() => ClusterDataset<T>.fromPoints(const []);

  /// Null for a geometry-only dataset built by [forGeometry].
  final List<ClusterPoint<T>>? _points;

  /// Normalised horizontal map positions, parallel to [mapY].
  ///
  /// Exposed directly so the filtering and indexing hot paths can scan it
  /// without a copy or an accessor call. Treat it as read-only: mutating it
  /// invalidates every index built over this dataset.
  final Float64List mapX;

  /// Normalised vertical map positions, parallel to [mapX].
  ///
  /// The same read-only contract as [mapX] applies.
  final Float64List mapY;

  /// How many points this dataset holds.
  int get length => mapX.length;

  /// Whether this dataset holds no points.
  bool get isEmpty => mapX.isEmpty;

  /// Whether this dataset holds at least one point.
  bool get isNotEmpty => mapX.isNotEmpty;

  /// Whether real point objects sit behind these coordinates.
  ///
  /// False for a dataset built by [forGeometry], whose [pointAt] returns
  /// placeholders.
  bool get hasPointData => _points != null;

  /// The point at [index].
  ///
  /// For a geometry-only dataset this synthesises a placeholder carrying only
  /// the index, because there is nothing else to give. That is deliberate and
  /// harmless in the one situation it arises: a worker isolate whose results
  /// are rebound to a real dataset before anyone reads them.
  ClusterPoint<T> pointAt(int index) =>
      _points?[index] ??
      ClusterPoint<T>(id: '$index', latitude: 0, longitude: 0);

  /// The flat-map position of the point at [index].
  MapPosition positionAt(int index) => MapPosition(mapX[index], mapY[index]);

  /// The points at each of [indices], in the order given.
  ///
  /// This is the bridge back from the index-based interior of the pipeline to
  /// the caller's own objects, and is meant to be called for one cluster at a
  /// time rather than for a whole frame.
  List<ClusterPoint<T>> pointsAt(List<int> indices) => <ClusterPoint<T>>[
    for (final index in indices) pointAt(index),
  ];
}
