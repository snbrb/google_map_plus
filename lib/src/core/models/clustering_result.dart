import 'cluster_entry.dart';

/// Everything that should currently be on the map, plus what it cost to work
/// out.
///
/// A result describes one camera position at one moment. It is immutable, so it
/// can be held onto and compared against the next one to work out which markers
/// actually need to change.
final class ClusteringResult<T> {
  /// Creates a result.
  const ClusteringResult({
    required this.entries,
    required this.zoomBand,
    required this.visiblePointCount,
    required this.totalPointCount,
    required this.computeDuration,
    required this.appliedRadiusPixels,
    this.wasTruncated = false,
  });

  /// An empty result, for a camera position with nothing in it.
  static ClusteringResult<T> empty<T>({
    double zoomBand = 0,
    int totalPointCount = 0,
    double appliedRadiusPixels = 0,
  }) =>
      ClusteringResult<T>(
        entries: const [],
        zoomBand: zoomBand,
        visiblePointCount: 0,
        totalPointCount: totalPointCount,
        computeDuration: Duration.zero,
        appliedRadiusPixels: appliedRadiusPixels,
      );

  /// The markers and clusters to draw, in a deterministic order.
  final List<ClusterEntry<T>> entries;

  /// The quantized zoom these entries were computed for.
  ///
  /// Not the camera's exact zoom: it is snapped to a step so the grid stays
  /// still during a pinch. Two results with the same band and the same dataset
  /// hold the same entries regardless of where the camera was panned to.
  final double zoomBand;

  /// How many points were inside the processed region.
  final int visiblePointCount;

  /// How many points the dataset holds in total.
  ///
  /// The gap between this and [visiblePointCount] is the work the viewport
  /// filter avoided.
  final int totalPointCount;

  /// How long the clustering pass took.
  final Duration computeDuration;

  /// The clustering radius, in pixels, that actually produced these entries.
  ///
  /// Usually the configured radius. A marker budget may have enlarged it to
  /// bring the marker count down, in which case this is the value it settled
  /// on — useful for showing the user what is really happening rather than
  /// what was asked for.
  final double appliedRadiusPixels;

  /// Whether entries were dropped to fit a marker budget.
  ///
  /// When true, [representedPointCount] no longer accounts for every visible
  /// point: some are genuinely not on the map. This only happens when
  /// enlarging the radius repeatedly still could not fit the budget, which
  /// takes a deliberately hostile combination of dataset and configuration.
  final bool wasTruncated;

  /// How many markers this result asks for.
  int get markerCount => entries.length;

  /// How many of those markers are clusters rather than individual points.
  int get clusterCount => entries.where((entry) => entry.isCluster).length;

  /// The number of points represented, which must equal [visiblePointCount].
  ///
  /// Every point inside the processed region belongs to exactly one entry, so
  /// this is a useful invariant to assert in tests.
  int get representedPointCount =>
      entries.fold(0, (total, entry) => total + entry.pointCount);

  /// A copy of this result with the given values replaced.
  ClusteringResult<T> copyWith({
    List<ClusterEntry<T>>? entries,
    Duration? computeDuration,
    double? appliedRadiusPixels,
    bool? wasTruncated,
  }) =>
      ClusteringResult<T>(
        entries: entries ?? this.entries,
        zoomBand: zoomBand,
        visiblePointCount: visiblePointCount,
        totalPointCount: totalPointCount,
        computeDuration: computeDuration ?? this.computeDuration,
        appliedRadiusPixels: appliedRadiusPixels ?? this.appliedRadiusPixels,
        wasTruncated: wasTruncated ?? this.wasTruncated,
      );

  @override
  String toString() => 'ClusteringResult(${entries.length} markers for '
      '$visiblePointCount of $totalPointCount points, '
      'zoom band $zoomBand, '
      '${computeDuration.inMicroseconds}µs)';
}
