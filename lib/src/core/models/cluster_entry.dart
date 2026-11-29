import '../dataset/cluster_dataset.dart';
import 'cluster_point.dart';
import 'geo_coordinate.dart';
import 'map_position.dart';

/// One thing that should currently appear on the map: either a single point or
/// a cluster standing for several.
///
/// This is the boundary the whole package is built around. The engine answers
/// *what should appear*; it does not decide *how it should look*. A renderer
/// turns these into markers, and nothing here knows that Google Maps exists.
///
/// The type is sealed, so a `switch` over it is exhaustive and adding a third
/// kind later would be a compile error at every call site rather than a silent
/// omission.
///
/// ## Identity is stable on purpose
///
/// [id] is what lets a renderer tell "this marker is still here" from "this is
/// a new marker". A cluster keeps its id for as long as the zoom band and grid
/// cell are unchanged, which — because the grid is anchored to the map rather
/// than the viewport — means it survives all panning. That is what makes it
/// possible to reuse markers and their icons instead of rebuilding them on
/// every camera change.
sealed class ClusterEntry<T> {
  const ClusterEntry({
    required this.id,
    required this.position,
    required this.mapPosition,
  });

  /// Stable identity, unchanged across camera movements that do not change what
  /// this entry represents.
  final String id;

  /// Where to draw this entry, in degrees.
  final GeoCoordinate position;

  /// Where to draw this entry, on the flat map.
  final MapPosition mapPosition;

  /// How many of the caller's points this entry stands for.
  int get pointCount;

  /// Whether this entry represents more than one point.
  bool get isCluster => this is PointClusterEntry<T>;

  /// The points this entry stands for.
  ///
  /// For a cluster this resolves lazily — see [PointClusterEntry.points].
  List<ClusterPoint<T>> get points;
}

/// A single point, close to nothing else, drawn as its own marker.
final class SinglePointEntry<T> extends ClusterEntry<T> {
  /// Creates an entry for one unclustered [point].
  SinglePointEntry({
    required this.point,
    required this.datasetIndex,
    required super.position,
    required super.mapPosition,
  }) : super(id: 'p:${point.id}');

  /// The point this entry stands for.
  final ClusterPoint<T> point;

  /// Where [point] sits in the dataset this entry came from.
  ///
  /// Carried so an entry can be rebuilt from geometry alone — crossing an
  /// isolate boundary, say — without sending the point itself.
  final int datasetIndex;

  @override
  int get pointCount => 1;

  @override
  List<ClusterPoint<T>> get points => <ClusterPoint<T>>[point];

  @override
  String toString() => 'SinglePointEntry(${point.id})';
}

/// Several nearby points, drawn as one marker.
final class PointClusterEntry<T> extends ClusterEntry<T> {
  /// Creates a cluster entry.
  ///
  /// [memberIndices] are indices into [dataset]; the caller's own objects are
  /// only reached for when [points] is read.
  PointClusterEntry({
    required super.id,
    required super.position,
    required super.mapPosition,
    required this.pointCount,
    required this.cellX,
    required this.cellY,
    required ClusterDataset<T> dataset,
    required List<int> memberIndices,
  })  : _dataset = dataset,
        _memberIndices = memberIndices;

  @override
  final int pointCount;

  /// The grid column this cluster occupies, in absolute cell coordinates.
  ///
  /// Absolute rather than viewport-relative, which is why it — and therefore
  /// [id] — survives panning. Exposed because it is what a cluster *is*:
  /// everything that landed in one cell of the grid.
  final int cellX;

  /// The grid row this cluster occupies, in absolute cell coordinates.
  final int cellY;

  final ClusterDataset<T> _dataset;
  final List<int> _memberIndices;

  /// The points inside this cluster.
  ///
  /// Resolved on demand rather than during clustering. A frame may contain
  /// hundreds of clusters covering thousands of points, and building a list of
  /// objects for every one of them would be work thrown away — the application
  /// typically only ever asks about the single cluster somebody tapped.
  ///
  /// Each read builds a fresh list; hold onto the result if you need it twice.
  @override
  List<ClusterPoint<T>> get points => _dataset.pointsAt(_memberIndices);

  /// The indices of this cluster's members within the dataset it came from.
  ///
  /// The raw form behind [points], for callers that need to carry a cluster
  /// across an isolate boundary or rebind it to another dataset without
  /// materialising the point objects at all.
  List<int> get memberIndices => List<int>.unmodifiable(_memberIndices);

  @override
  String toString() => 'PointClusterEntry($id, $pointCount points)';
}
