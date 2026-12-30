/// Where a cluster's marker is placed relative to the points it stands for.
enum ClusterPositionStrategy {
  /// The average of the member positions.
  ///
  /// The natural choice: the marker sits where the points actually are. It
  /// relies on the padding rule being honoured — a cluster whose members are
  /// only partly inside the processed region would average the visible ones and
  /// visibly slide as the user pans.
  centroid,

  /// The centre of the grid cell.
  ///
  /// Ignores where the points are, so it cannot drift under any circumstances.
  /// Useful when absolute stability matters more than accuracy, at the cost of
  /// markers that can sit slightly away from their points.
  cellCentre,

  /// The position of the first member encountered.
  ///
  /// Cheapest, and places the marker on a real location rather than an
  /// interpolated one — worth having when a cluster stands for a set of places
  /// and landing between them would be misleading.
  firstPoint,
}

/// The knobs that control how aggressively points are grouped.
///
/// Every value here is expressed in terms a developer can reason about
/// directly — screen pixels, fractions, counts — rather than in the internal
/// units the engine works in.
final class ClusteringConfiguration {
  /// Creates a configuration. Every value has a usable default.
  const ClusteringConfiguration({
    this.clusterRadiusPixels = 120,
    this.viewportPaddingFraction = 0.2,
    this.zoomQuantizationStep = 0.5,
    this.minimumPointsPerCluster = 2,
    this.maximumMarkerCount,
    this.clusterPositionStrategy = ClusterPositionStrategy.centroid,
    this.maximumClusterZoom = 20,
  }) : assert(clusterRadiusPixels > 0, 'A cluster radius must be positive.'),
       assert(
         viewportPaddingFraction >= 0,
         'Padding cannot be negative; that would shrink the viewport.',
       ),
       assert(
         zoomQuantizationStep >= 0,
         'A quantization step cannot be negative.',
       ),
       assert(
         minimumPointsPerCluster >= 2,
         'A cluster of one point is just a point.',
       ),
       assert(
         maximumMarkerCount == null || maximumMarkerCount > 0,
         'A marker budget of zero would render an empty map.',
       );

  /// How close two markers must appear on screen, in pixels, before they are
  /// merged.
  ///
  /// Expressed in pixels rather than metres because that is the question
  /// clustering actually answers: two points five kilometres apart are far
  /// apart at zoom 16 and share a pixel at zoom 4. A larger radius produces
  /// fewer, bigger clusters.
  final double clusterRadiusPixels;

  /// How much of the viewport's own size to prepare beyond each edge, so
  /// markers are ready before the user pans onto them.
  ///
  /// The engine raises this to at least one grid cell regardless, because that
  /// floor is what keeps cluster positions exact rather than merely tidy.
  final double viewportPaddingFraction;

  /// The zoom increment the grid is allowed to change at.
  ///
  /// Google Maps reports fractional zoom continuously during a pinch. Sizing
  /// cells from the raw value would rescale the grid every frame and make
  /// clusters churn, so zoom is snapped to this step first. Set to `0` to use
  /// the exact zoom, which is only sensible in tests.
  final double zoomQuantizationStep;

  /// How many points a cell must hold before it becomes a cluster rather than
  /// individual markers.
  final int minimumPointsPerCluster;

  /// The most markers the engine should ever emit, or null for no limit.
  ///
  /// Enforcing this is the job of a `MarkerBudgetPolicy`; the engine only
  /// records the number. Even fast clustering can hand Google Maps thousands of
  /// markers, and drawing them is a separate cost the algorithm cannot help
  /// with.
  final int? maximumMarkerCount;

  /// Where a cluster's marker is placed.
  final ClusterPositionStrategy clusterPositionStrategy;

  /// The zoom from which nothing is clustered, or null to cluster at every
  /// zoom.
  ///
  /// Without it, points sharing a position could never be tapped individually.
  final double? maximumClusterZoom;

  /// A copy of this configuration with the given values replaced.
  ClusteringConfiguration copyWith({
    double? clusterRadiusPixels,
    double? viewportPaddingFraction,
    double? zoomQuantizationStep,
    int? minimumPointsPerCluster,
    int? maximumMarkerCount,
    bool clearMaximumMarkerCount = false,
    ClusterPositionStrategy? clusterPositionStrategy,
    double? maximumClusterZoom,
    bool clearMaximumClusterZoom = false,
  }) => ClusteringConfiguration(
    clusterRadiusPixels: clusterRadiusPixels ?? this.clusterRadiusPixels,
    viewportPaddingFraction:
        viewportPaddingFraction ?? this.viewportPaddingFraction,
    zoomQuantizationStep: zoomQuantizationStep ?? this.zoomQuantizationStep,
    minimumPointsPerCluster:
        minimumPointsPerCluster ?? this.minimumPointsPerCluster,
    maximumMarkerCount: clearMaximumMarkerCount
        ? null
        : maximumMarkerCount ?? this.maximumMarkerCount,
    clusterPositionStrategy:
        clusterPositionStrategy ?? this.clusterPositionStrategy,
    maximumClusterZoom: clearMaximumClusterZoom
        ? null
        : maximumClusterZoom ?? this.maximumClusterZoom,
  );

  /// [zoom] snapped to [zoomQuantizationStep].
  ///
  /// Within one band the grid is identical, so results only change when the
  /// band does. Together with a grid anchored to the map rather than the
  /// viewport, this is what makes clustering deterministic under panning.
  double quantizeZoom(double zoom) => zoomQuantizationStep <= 0
      ? zoom
      : (zoom / zoomQuantizationStep).round() * zoomQuantizationStep;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClusteringConfiguration &&
          other.clusterRadiusPixels == clusterRadiusPixels &&
          other.viewportPaddingFraction == viewportPaddingFraction &&
          other.zoomQuantizationStep == zoomQuantizationStep &&
          other.minimumPointsPerCluster == minimumPointsPerCluster &&
          other.maximumMarkerCount == maximumMarkerCount &&
          other.clusterPositionStrategy == clusterPositionStrategy &&
          other.maximumClusterZoom == maximumClusterZoom;

  @override
  int get hashCode => Object.hash(
    clusterRadiusPixels,
    viewportPaddingFraction,
    zoomQuantizationStep,
    minimumPointsPerCluster,
    maximumMarkerCount,
    clusterPositionStrategy,
    maximumClusterZoom,
  );

  @override
  String toString() =>
      'ClusteringConfiguration('
      'radius ${clusterRadiusPixels}px, '
      'padding $viewportPaddingFraction, '
      'zoomStep $zoomQuantizationStep, '
      'minPoints $minimumPointsPerCluster, '
      'maxMarkers $maximumMarkerCount, '
      '$clusterPositionStrategy, '
      'maxZoom $maximumClusterZoom)';
}
