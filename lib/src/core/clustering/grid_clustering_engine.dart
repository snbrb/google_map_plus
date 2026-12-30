import '../dataset/cluster_dataset.dart';
import '../dataset/spatial_point_index.dart';
import '../models/cluster_entry.dart';
import '../models/clustering_result.dart';
import '../models/geo_viewport.dart';
import '../models/map_bounds.dart';
import '../models/map_position.dart';
import '../projection/map_projection.dart';
import '../projection/web_mercator_projection.dart';
import '../viewport/viewport_padding_calculator.dart';
import 'clustering_configuration.dart';
import 'clustering_engine.dart';

/// Groups points by dropping them into a grid of screen-sized cells.
///
/// ## Why not compare every pair of points
///
/// The obvious way to cluster is to measure the distance between every pair and
/// merge the close ones. That is `O(n²)`. At 2,000 visible points it means four
/// million distance calculations *per camera frame*; at 40,000 it is 1.6
/// billion. This is the reason naive clustering makes maps stutter.
///
/// ## The grid trick
///
/// Distances never get measured. The map is divided into cells the size of the
/// clustering radius, and each point is assigned to one by integer division:
///
/// ```
/// cellX = (pixelX / cellSize).floor()
/// ```
///
/// Points landing in the same cell are one group. That is one division and one
/// map lookup per point — `O(n)`, with no comparisons at all.
///
/// The trade is precision: two points either side of a cell boundary stay
/// apart even though they are close. At realistic marker sizes that is not
/// visible, and the complexity saving is enormous.
///
/// ## Why cells are sized in pixels
///
/// Two points five kilometres apart are far apart at zoom 16 and share a pixel
/// at zoom 4. "Should these be one marker?" is a question about the screen, so
/// the cell size is a screen measurement converted into map units for the
/// current zoom. Zoom therefore changes clustering for free: the same points
/// spread apart as the map scales up.
///
/// ## What makes it stable
///
/// Two decisions, working together:
///
/// * **Cells are anchored to the map, not the viewport.** Cell boundaries come
///   from absolute map coordinates, so which points share a cell depends only
///   on zoom. Panning cannot change the grouping.
/// * **Zoom is quantized first.** Within a zoom band the grid is identical, so
///   a pinch does not rescale the grid on every frame.
///
/// Together: the same dataset at the same zoom band produces the same clusters,
/// with the same identities, wherever the camera has been panned to.
final class GridClusteringEngine implements ClusteringEngine {
  /// Creates an engine using [projection] to convert between the globe and the
  /// flat map.
  const GridClusteringEngine({this.projection = const WebMercatorProjection()});

  /// The projection used for coordinate conversion.
  final MapProjection projection;

  @override
  ClusteringResult<T> cluster<T>({
    required ClusterDataset<T> dataset,
    required SpatialPointIndex index,
    required GeoViewport viewport,
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) {
    final stopwatch = Stopwatch()..start();

    final zoomBand = configuration.quantizeZoom(viewport.zoom);
    final mapSizeInPixels = projection.mapSizeInPixels(zoomBand);
    final cellSizeOnMap = configuration.clusterRadiusPixels / mapSizeInPixels;

    if (dataset.isEmpty || cellSizeOnMap <= 0) {
      return ClusteringResult.empty<T>(
        zoomBand: zoomBand,
        totalPointCount: dataset.length,
        appliedRadiusPixels: configuration.clusterRadiusPixels,
      );
    }

    // Two regions, not one, and the distinction matters.
    //
    // `emitBounds` is what gets drawn: the visible area plus a margin, so
    // markers are ready before the user pans onto them.
    //
    // `filterBounds` is what gets *read*, and it is one cell wider again. A
    // cell straddling the edge of the emit region would otherwise have some of
    // its members outside the region entirely, so its average would be taken
    // over only part of its membership — and would shift as the camera moved.
    // Reading one cell further out means every cell that produces a marker is
    // guaranteed complete, so its position is exact and stays put.
    //
    // Padding the emit region by a whole cell is not enough on its own: it
    // makes cells touching the *visible* area complete, but the engine also
    // emits the cells out in the margin, and those would still be partial. At
    // zoom 11 that was measured as a ten-pixel jump when a marker near the
    // screen edge was recomputed.
    final emitBounds =
        ViewportPaddingCalculator(
          paddingFraction: configuration.viewportPaddingFraction,
        ).expand(
          MapBounds.fromViewport(viewport, projection),
          minimumPadding: cellSizeOnMap,
        );
    final filterBounds = emitBounds.expanded(
      byX: cellSizeOnMap,
      byY: cellSizeOnMap,
    );

    final candidates = index.queryBounds(filterBounds);
    if (candidates.isEmpty) {
      return ClusteringResult.empty<T>(
        zoomBand: zoomBand,
        totalPointCount: dataset.length,
        appliedRadiusPixels: configuration.clusterRadiusPixels,
      );
    }

    final cells = _accumulateCells(
      dataset: dataset,
      candidates: candidates,
      cellSizeOnMap: cellSizeOnMap,
      filterBounds: filterBounds,
      emitBounds: emitBounds,
    );

    // Map iteration order carries no meaning, so the cells are sorted into a
    // fixed order before anything is emitted. Without this the same inputs
    // could produce the same markers in a different sequence, and every
    // downstream comparison would see spurious changes.
    cells.sort(_byCellPosition);

    final entries = <ClusterEntry<T>>[];
    var representedPointCount = 0;
    for (final cell in cells) {
      // Cells lying entirely in the extra ring exist only to complete the
      // cells beside them; they are not themselves drawn.
      if (!cell.hasMemberInEmitRegion) {
        continue;
      }
      representedPointCount += cell.pointCount;
      _emitCell(
        cell: cell,
        dataset: dataset,
        configuration: configuration,
        clusteringEnabled:
            configuration.maximumClusterZoom == null ||
            viewport.zoom < configuration.maximumClusterZoom!,
        cellSizeOnMap: cellSizeOnMap,
        zoomBand: zoomBand,
        into: entries,
      );
    }

    stopwatch.stop();
    return ClusteringResult<T>(
      entries: entries,
      zoomBand: zoomBand,
      visiblePointCount: representedPointCount,
      totalPointCount: dataset.length,
      computeDuration: stopwatch.elapsed,
      appliedRadiusPixels: configuration.clusterRadiusPixels,
    );
  }

  /// Drops every candidate into its cell, accumulating position sums as it goes.
  List<_CellAccumulator> _accumulateCells<T>({
    required ClusterDataset<T> dataset,
    required List<int> candidates,
    required double cellSizeOnMap,
    required MapBounds filterBounds,
    required MapBounds emitBounds,
  }) {
    final mapX = dataset.mapX;
    final mapY = dataset.mapY;

    // Cell keys are packed from coordinates *relative* to the processed
    // region's first cell. Absolute cell coordinates reach into the millions at
    // high zoom, and packing two of those into one integer overflows the range
    // JavaScript can represent exactly. Relative coordinates are bounded by the
    // size of the region, which is small. Grouping stays absolute — only the
    // key encoding is relative — so panning still cannot change it.
    final firstCellX = (filterBounds.minX / cellSizeOnMap).floor();
    final firstCellY = (filterBounds.minY / cellSizeOnMap).floor();
    final cellsAcrossMap = (1.0 / cellSizeOnMap).ceil();
    final columnSpan = (filterBounds.width / cellSizeOnMap).ceil() + 2;

    final cellsByKey = <int, _CellAccumulator>{};
    final cells = <_CellAccumulator>[];

    for (final pointIndex in candidates) {
      final x = mapX[pointIndex];
      final y = mapY[pointIndex];

      final cellX = (x / cellSizeOnMap).floor();
      final cellY = (y / cellSizeOnMap).floor();

      var relativeX = cellX - firstCellX;
      if (relativeX < 0) {
        // The region wraps across the antimeridian, so this cell is round the
        // back of the map from where the region starts.
        relativeX += cellsAcrossMap;
      }
      final relativeY = cellY - firstCellY;

      assert(
        relativeX >= 0 && relativeX < columnSpan,
        'Cell column $relativeX escaped the packing range of $columnSpan.',
      );

      final key = relativeY * columnSpan + relativeX;
      final withinEmitRegion = emitBounds.contains(x, y);

      final cell = cellsByKey[key];
      if (cell == null) {
        final created = _CellAccumulator(cellX: cellX, cellY: cellY)
          ..add(pointIndex, x, y, withinEmitRegion);
        cellsByKey[key] = created;
        cells.add(created);
      } else {
        cell.add(pointIndex, x, y, withinEmitRegion);
      }
    }

    return cells;
  }

  void _emitCell<T>({
    required _CellAccumulator cell,
    required ClusterDataset<T> dataset,
    required ClusteringConfiguration configuration,
    required bool clusteringEnabled,
    required double cellSizeOnMap,
    required double zoomBand,
    required List<ClusterEntry<T>> into,
  }) {
    if (!clusteringEnabled ||
        cell.pointCount < configuration.minimumPointsPerCluster) {
      // Too few to be worth a cluster, so each one gets its own marker.
      for (final pointIndex in cell.memberIndices) {
        into.add(
          SinglePointEntry<T>(
            point: dataset.pointAt(pointIndex),
            datasetIndex: pointIndex,
            position: projection.toGeoCoordinate(
              dataset.positionAt(pointIndex),
            ),
            mapPosition: dataset.positionAt(pointIndex),
          ),
        );
      }
      return;
    }

    final mapPosition = switch (configuration.clusterPositionStrategy) {
      ClusterPositionStrategy.centroid => MapPosition(
        cell.sumX / cell.pointCount,
        cell.sumY / cell.pointCount,
      ),
      ClusterPositionStrategy.cellCentre => MapPosition(
        (cell.cellX + 0.5) * cellSizeOnMap,
        (cell.cellY + 0.5) * cellSizeOnMap,
      ),
      ClusterPositionStrategy.firstPoint => MapPosition(
        cell.firstX,
        cell.firstY,
      ),
    };

    into.add(
      PointClusterEntry<T>(
        // Built from absolute cell coordinates and the zoom band, so the same
        // cluster keeps the same identity however the user pans.
        id: 'c:${zoomBand.toStringAsFixed(3)}:${cell.cellX}:${cell.cellY}',
        position: projection.toGeoCoordinate(mapPosition),
        mapPosition: mapPosition,
        pointCount: cell.pointCount,
        cellX: cell.cellX,
        cellY: cell.cellY,
        dataset: dataset,
        memberIndices: cell.memberIndices,
      ),
    );
  }

  static int _byCellPosition(_CellAccumulator a, _CellAccumulator b) {
    final rows = a.cellY.compareTo(b.cellY);
    return rows != 0 ? rows : a.cellX.compareTo(b.cellX);
  }
}

/// Running totals for one grid cell during a clustering pass.
final class _CellAccumulator {
  _CellAccumulator({required this.cellX, required this.cellY});

  final int cellX;
  final int cellY;

  final List<int> memberIndices = <int>[];
  double sumX = 0;
  double sumY = 0;
  double firstX = 0;
  double firstY = 0;

  /// Whether any member falls in the region that actually gets drawn.
  ///
  /// Cells lying wholly in the extra ring read beyond it are accumulated only
  /// so the cells beside them come out complete; they produce no markers.
  bool hasMemberInEmitRegion = false;

  int get pointCount => memberIndices.length;

  void add(int pointIndex, double x, double y, bool withinEmitRegion) {
    if (memberIndices.isEmpty) {
      firstX = x;
      firstY = y;
    }
    memberIndices.add(pointIndex);
    sumX += x;
    sumY += y;
    hasMemberInEmitRegion |= withinEmitRegion;
  }
}
