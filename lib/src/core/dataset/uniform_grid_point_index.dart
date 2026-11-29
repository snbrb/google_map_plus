import 'dart:math' as math;
import 'dart:typed_data';

import '../models/map_bounds.dart';
import 'cluster_dataset.dart';
import 'spatial_point_index.dart';

/// A [SpatialPointIndex] that sorts points into a fixed grid of buckets once,
/// then consults only the buckets a query actually overlaps.
///
/// ## The problem it solves
///
/// Scanning every point costs the same whether the whole dataset is on screen
/// or none of it is. That is the wrong shape: work should scale with what is
/// *visible*, not with what exists. A viewport showing 2,000 of 40,000 points
/// should not be reading the other 38,000.
///
/// ## Why a uniform grid rather than a tree
///
/// A quadtree or k-d tree adapts to how the data clumps, which sounds like the
/// right answer for geographic points — they clump severely. But a uniform grid
/// wins on the things that matter here:
///
/// * Building it is one counting pass with no comparisons and no recursion.
/// * Finding a bucket is arithmetic, not a descent through nodes.
/// * The whole structure is two flat [Int32List]s, so traversing it is
///   sequential rather than chasing pointers around the heap.
///
/// A tree would use less memory on badly skewed data. Empty buckets here cost
/// four bytes each, which is cheap enough that the simplicity wins.
///
/// ## How it is laid out
///
/// Buckets are stored in compressed sparse row form: [_pointIndices] holds
/// every point index grouped by bucket, and [_bucketStart] says where each
/// bucket's group begins. An empty bucket is two equal offsets, so skipping one
/// costs a single comparison and touches no point data at all.
///
/// ## What it does not do
///
/// A bucket on the edge of a query is only partly inside it, so every candidate
/// still gets an exact bounds test. The grid narrows the field; it does not
/// decide the answer. Results are therefore identical to a full scan, which is
/// what makes the two implementations comparable.
final class UniformGridPointIndex implements SpatialPointIndex {
  const UniformGridPointIndex._(
    this.resolution,
    this._bucketStart,
    this._pointIndices,
    this._mapX,
    this._mapY,
  );

  /// Sorts [dataset] into a grid.
  ///
  /// [resolution] is the number of buckets along each axis. Leaving it null
  /// derives one from the dataset size via [resolutionFor].
  factory UniformGridPointIndex.build(
    ClusterDataset<Object?> dataset, {
    int? resolution,
  }) {
    final gridResolution = resolution ?? resolutionFor(dataset.length);
    assert(gridResolution >= 1, 'Grid resolution must be at least 1.');

    final mapX = dataset.mapX;
    final mapY = dataset.mapY;
    final pointCount = mapX.length;
    final bucketCount = gridResolution * gridResolution;

    // Pass one: how many points land in each bucket.
    final bucketStart = Int32List(bucketCount + 1);
    for (var index = 0; index < pointCount; index++) {
      final bucket = _bucketOf(mapX[index], mapY[index], gridResolution);
      // Counted one slot to the right, so the prefix sum below can be done
      // in place without a second array.
      bucketStart[bucket + 1]++;
    }

    // Turn the counts into starting offsets.
    for (var bucket = 0; bucket < bucketCount; bucket++) {
      bucketStart[bucket + 1] += bucketStart[bucket];
    }

    // Pass two: place each point index into its bucket's slot. Walking points
    // in ascending order means each bucket's contents come out ascending too.
    final cursor = Int32List.fromList(bucketStart);
    final pointIndices = Int32List(pointCount);
    for (var index = 0; index < pointCount; index++) {
      final bucket = _bucketOf(mapX[index], mapY[index], gridResolution);
      pointIndices[cursor[bucket]++] = index;
    }

    return UniformGridPointIndex._(
      gridResolution,
      bucketStart,
      pointIndices,
      mapX,
      mapY,
    );
  }

  /// A grid resolution suited to [pointCount].
  ///
  /// Aims for roughly two points per bucket, which keeps buckets small enough
  /// to be worth skipping without making the offset array dominate memory. The
  /// result is clamped to a sane range so tiny datasets do not build a
  /// degenerate grid and huge ones do not allocate an enormous offset array.
  static int resolutionFor(int pointCount) {
    if (pointCount <= 1) {
      return 1;
    }
    return math.sqrt(pointCount / 2).round().clamp(1, 1024);
  }

  /// Buckets along each axis. The grid holds `resolution * resolution` buckets.
  final int resolution;

  final Int32List _bucketStart;
  final Int32List _pointIndices;
  final Float64List _mapX;
  final Float64List _mapY;

  @override
  int get pointCount => _pointIndices.length;

  /// How many buckets the grid holds in total.
  int get bucketCount => resolution * resolution;

  @override
  Int32List queryBounds(MapBounds bounds) {
    if (pointCount == 0) {
      return Int32List(0);
    }

    final firstBucketY = _axisBucket(bounds.minY, resolution);
    final lastBucketY = _axisBucket(bounds.maxY, resolution);

    // A query covers one range of bucket columns, or two when the rectangle
    // wraps across the antimeridian. The second range stays empty otherwise.
    int firstColumn;
    int lastColumn;
    var secondFirstColumn = 0;
    var secondLastColumn = -1;

    if (bounds.isWrappedAcrossAntimeridian) {
      final westernStart = _axisBucket(bounds.minX, resolution);
      final easternEnd = _axisBucket(bounds.maxX, resolution);

      if (easternEnd >= westernStart) {
        // The two halves land in the same bucket column, or in overlapping
        // ones — guaranteed at coarse resolutions, and true at any resolution
        // once a wrapped rectangle is wide enough. Visiting the ranges
        // separately would scan the shared columns twice and return those
        // points twice over. Every candidate is bounds-tested anyway, so
        // sweeping the columns once is both correct and cheaper than
        // de-duplicating afterwards.
        firstColumn = 0;
        lastColumn = resolution - 1;
      } else {
        firstColumn = westernStart;
        lastColumn = resolution - 1;
        secondFirstColumn = 0;
        secondLastColumn = easternEnd;
      }
    } else {
      firstColumn = _axisBucket(bounds.minX, resolution);
      lastColumn = _axisBucket(bounds.maxX, resolution);
    }

    // Counting before collecting lets the result be allocated once, at exactly
    // the right size. Because a row of buckets is contiguous in the offset
    // array, counting a whole row costs one subtraction rather than one per
    // bucket — so a query spanning 1,250 buckets does 50 subtractions, not
    // 1,250.
    final candidateCount =
        _countCandidates(firstColumn, lastColumn, firstBucketY, lastBucketY) +
            _countCandidates(
              secondFirstColumn,
              secondLastColumn,
              firstBucketY,
              lastBucketY,
            );
    if (candidateCount == 0) {
      return Int32List(0);
    }

    final selected = Int32List(candidateCount);
    var writeIndex = _collectInto(
      selected,
      0,
      bounds,
      firstColumn,
      lastColumn,
      firstBucketY,
      lastBucketY,
    );
    writeIndex = _collectInto(
      selected,
      writeIndex,
      bounds,
      secondFirstColumn,
      secondLastColumn,
      firstBucketY,
      lastBucketY,
    );

    if (writeIndex == candidateCount) {
      return selected;
    }
    // A view rather than a sublist: the buffer was allocated here and is not
    // shared, so trimming it costs nothing instead of copying the result.
    return Int32List.view(selected.buffer, 0, writeIndex);
  }

  /// How many points sit in the given block of buckets.
  int _countCandidates(
    int firstColumn,
    int lastColumn,
    int firstRow,
    int lastRow,
  ) {
    if (lastColumn < firstColumn) {
      return 0;
    }
    var total = 0;
    for (var bucketY = firstRow; bucketY <= lastRow; bucketY++) {
      final rowOffset = bucketY * resolution;
      total += _bucketStart[rowOffset + lastColumn + 1] -
          _bucketStart[rowOffset + firstColumn];
    }
    return total;
  }

  /// Bounds-tests every point in the given block of buckets and writes the
  /// survivors into [into], returning the new write position.
  ///
  /// Buckets within one row are adjacent in the offset array, so an entire row
  /// is a single contiguous run of [_pointIndices] — the inner loop is a flat
  /// scan rather than a per-bucket descent.
  int _collectInto(
    Int32List into,
    int writeIndex,
    MapBounds bounds,
    int firstColumn,
    int lastColumn,
    int firstRow,
    int lastRow,
  ) {
    if (lastColumn < firstColumn) {
      return writeIndex;
    }
    var cursor = writeIndex;
    for (var bucketY = firstRow; bucketY <= lastRow; bucketY++) {
      final rowOffset = bucketY * resolution;
      final rowEnd = _bucketStart[rowOffset + lastColumn + 1];
      for (var slot = _bucketStart[rowOffset + firstColumn];
          slot < rowEnd;
          slot++) {
        final pointIndex = _pointIndices[slot];
        if (bounds.contains(_mapX[pointIndex], _mapY[pointIndex])) {
          into[cursor++] = pointIndex;
        }
      }
    }
    return cursor;
  }

  static int _bucketOf(double x, double y, int resolution) =>
      _axisBucket(y, resolution) * resolution + _axisBucket(x, resolution);

  /// The bucket a normalised coordinate falls into.
  ///
  /// Clamped because a coordinate of exactly 1.0 is legitimate — it is the far
  /// edge of the map — but would otherwise index one bucket past the end.
  static int _axisBucket(double coordinate, int resolution) {
    final bucket = (coordinate * resolution).floor();
    if (bucket < 0) {
      return 0;
    }
    if (bucket >= resolution) {
      return resolution - 1;
    }
    return bucket;
  }
}
