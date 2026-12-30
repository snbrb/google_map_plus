import 'dart:typed_data';

import '../dataset/cluster_dataset.dart';
import '../models/cluster_entry.dart';
import '../models/clustering_result.dart';
import '../models/map_position.dart';
import '../projection/map_projection.dart';

/// A clustering result stripped down to what can cross an isolate boundary.
///
/// ## Why a result cannot itself be sent
///
/// A [PointClusterEntry] holds a reference to the [ClusterDataset] it came
/// from, so that tapping it can resolve its members lazily. Sending one would
/// drag the whole dataset along with it — every point, every application
/// object, copied back on every camera change. That would cost far more than
/// the clustering it was meant to move off the UI isolate.
///
/// So the geometry travels and the data does not. A layout carries positions,
/// sizes and *indices*; the receiving side already holds the dataset those
/// indices refer to, and rebinds them with [bindTo]. The isolate never sees the
/// application's objects at all — which also means it never has to know what
/// type they are.
///
/// Everything here is a typed array or a primitive, so the whole structure
/// serialises cheaply and predictably.
final class ClusterLayout {
  /// Creates a layout. Prefer [ClusterLayout.fromResult].
  const ClusterLayout({
    required this.positions,
    required this.pointCounts,
    required this.cellCoordinates,
    required this.memberOffsets,
    required this.memberIndices,
    required this.zoomBand,
    required this.visiblePointCount,
    required this.totalPointCount,
    required this.appliedRadiusPixels,
    required this.wasTruncated,
    required this.computeDuration,
  });

  /// Flattens a result into transferable form.
  ///
  /// A static method rather than a named constructor because it is generic, and
  /// Dart constructors cannot carry type parameters of their own.
  static ClusterLayout fromResult<T>(ClusteringResult<T> result) {
    final entryCount = result.entries.length;
    final positions = Float64List(entryCount * 2);
    final pointCounts = Int32List(entryCount);
    final cellCoordinates = Int32List(entryCount * 2);
    final memberOffsets = Int32List(entryCount + 1);

    var memberTotal = 0;
    for (final entry in result.entries) {
      memberTotal += entry.pointCount;
    }
    final memberIndices = Int32List(memberTotal);

    var cursor = 0;
    for (var index = 0; index < entryCount; index++) {
      final entry = result.entries[index];
      positions[index * 2] = entry.mapPosition.x;
      positions[index * 2 + 1] = entry.mapPosition.y;
      pointCounts[index] = entry.pointCount;
      memberOffsets[index] = cursor;

      switch (entry) {
        case SinglePointEntry<T>():
          // A single carries exactly one member, and the receiving side needs
          // its index to find the real point.
          cellCoordinates[index * 2] = 0;
          cellCoordinates[index * 2 + 1] = 0;
          memberIndices[cursor++] = entry.datasetIndex;
        case PointClusterEntry<T>():
          cellCoordinates[index * 2] = entry.cellX;
          cellCoordinates[index * 2 + 1] = entry.cellY;
          for (final member in entry.memberIndices) {
            memberIndices[cursor++] = member;
          }
      }
    }
    memberOffsets[entryCount] = cursor;

    return ClusterLayout(
      positions: positions,
      pointCounts: pointCounts,
      cellCoordinates: cellCoordinates,
      memberOffsets: memberOffsets,
      memberIndices: memberIndices,
      zoomBand: result.zoomBand,
      visiblePointCount: result.visiblePointCount,
      totalPointCount: result.totalPointCount,
      appliedRadiusPixels: result.appliedRadiusPixels,
      wasTruncated: result.wasTruncated,
      computeDuration: result.computeDuration,
    );
  }

  /// Two values per entry: the x and y of its position on the flat map.
  final Float64List positions;

  /// How many points each entry stands for. A count of one is a single point;
  /// a cluster always holds at least two.
  final Int32List pointCounts;

  /// Two values per entry: its grid column and row. Meaningless for singles.
  final Int32List cellCoordinates;

  /// Where each entry's members begin in [memberIndices], with one extra
  /// trailing offset so every entry's span is `offsets[i]` to `offsets[i + 1]`.
  final Int32List memberOffsets;

  /// Every entry's member indices, laid end to end.
  final Int32List memberIndices;

  /// The quantized zoom these entries were computed for.
  final double zoomBand;

  /// How many points were inside the processed region.
  final int visiblePointCount;

  /// How many points the dataset holds in total.
  final int totalPointCount;

  /// The clustering radius that actually produced this layout.
  final double appliedRadiusPixels;

  /// Whether entries were dropped to fit a marker budget.
  final bool wasTruncated;

  /// How long the clustering pass took.
  final Duration computeDuration;

  /// How many entries this layout describes.
  int get entryCount => pointCounts.length;

  /// Rebuilds a full result by binding these entries to [dataset].
  ///
  /// The indices carried here refer to positions in [dataset], so it must be
  /// the same dataset the layout was computed from — the caller's copy of it,
  /// holding the application objects the isolate never saw.
  ClusteringResult<T> bindTo<T>(
    ClusterDataset<T> dataset,
    MapProjection projection,
  ) {
    final entries = <ClusterEntry<T>>[];

    for (var index = 0; index < entryCount; index++) {
      final position = MapPosition(
        positions[index * 2],
        positions[index * 2 + 1],
      );
      final start = memberOffsets[index];
      final end = memberOffsets[index + 1];

      if (pointCounts[index] == 1) {
        // Only a single can hold one point, because a cluster requires at least
        // `minimumPointsPerCluster` members and that is never below two.
        final pointIndex = memberIndices[start];
        entries.add(
          SinglePointEntry<T>(
            point: dataset.pointAt(pointIndex),
            datasetIndex: pointIndex,
            position: projection.toGeoCoordinate(position),
            mapPosition: position,
          ),
        );
      } else {
        final cellX = cellCoordinates[index * 2];
        final cellY = cellCoordinates[index * 2 + 1];
        entries.add(
          PointClusterEntry<T>(
            id: 'c:${zoomBand.toStringAsFixed(3)}:$cellX:$cellY',
            position: projection.toGeoCoordinate(position),
            mapPosition: position,
            pointCount: pointCounts[index],
            cellX: cellX,
            cellY: cellY,
            dataset: dataset,
            memberIndices: memberIndices.sublist(start, end),
          ),
        );
      }
    }

    return ClusteringResult<T>(
      entries: entries,
      zoomBand: zoomBand,
      visiblePointCount: visiblePointCount,
      totalPointCount: totalPointCount,
      computeDuration: computeDuration,
      appliedRadiusPixels: appliedRadiusPixels,
      wasTruncated: wasTruncated,
    );
  }
}
