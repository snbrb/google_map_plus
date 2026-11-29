import '../dataset/cluster_dataset.dart';
import '../dataset/spatial_point_index.dart';
import '../models/cluster_entry.dart';
import '../models/clustering_result.dart';
import '../models/geo_viewport.dart';
import 'clustering_configuration.dart';
import 'clustering_engine.dart';

/// Keeps the number of markers handed to the map within a limit.
///
/// ## Why a fast algorithm is not enough
///
/// Clustering 40,000 points takes a few milliseconds. Drawing the result might
/// not: every marker becomes a real object in the native Maps SDK, to be
/// allocated, positioned and drawn. Hand it three thousand and the bottleneck
/// stops being anything this package controls.
///
/// So the marker count is capped separately from the clustering cost. They are
/// different problems and only one of them is ours to solve algorithmically.
///
/// A policy owns the whole clustering call rather than post-processing a
/// result, because the useful way to reduce the marker count is to cluster
/// again more aggressively — which means running the engine, not editing its
/// output.
abstract interface class MarkerBudgetPolicy {
  /// Clusters [dataset] for [viewport], respecting
  /// [ClusteringConfiguration.maximumMarkerCount].
  ClusteringResult<T> apply<T>({
    required ClusteringEngine engine,
    required ClusterDataset<T> dataset,
    required SpatialPointIndex index,
    required GeoViewport viewport,
    ClusteringConfiguration configuration,
  });
}

/// Runs the engine once and returns whatever it produced.
///
/// The right choice when the caller wants the clustering radius respected
/// exactly, and for benchmarking, where a budget would obscure what the engine
/// itself costs.
final class UnlimitedBudgetPolicy implements MarkerBudgetPolicy {
  /// Creates a policy that imposes no limit.
  const UnlimitedBudgetPolicy();

  @override
  ClusteringResult<T> apply<T>({
    required ClusteringEngine engine,
    required ClusterDataset<T> dataset,
    required SpatialPointIndex index,
    required GeoViewport viewport,
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) =>
      engine.cluster<T>(
        dataset: dataset,
        index: index,
        viewport: viewport,
        configuration: configuration,
      );
}

/// Brings the marker count within budget by clustering again with a larger
/// radius.
///
/// ## Why enlarge rather than truncate
///
/// The obvious way to fit a budget is to keep the first N markers and drop the
/// rest. That puts points on the map that are simply missing — a whole city
/// vanishing because it sorted late.
///
/// Growing the radius keeps every point represented and merely represents them
/// more coarsely. The map stays truthful; it just says less.
///
/// ## Why it converges quickly
///
/// The marker count is bounded by how many cells fit on the screen, which falls
/// with the *square* of the radius. Each 1.5× growth therefore cuts the count
/// by roughly half, and the default four attempts allow a 5× radius — around a
/// 25-fold reduction. Overshooting the budget after that takes a deliberately
/// hostile combination of dataset and settings.
///
/// ## The last resort
///
/// If the attempts are exhausted and the count is still over, entries are
/// dropped — largest clusters kept first, so the most data survives — and the
/// result is flagged with [ClusteringResult.wasTruncated]. This exists so the
/// loop is bounded and cannot hang the UI. It is a failure mode, not a feature:
/// treat a truncated result as a sign the budget or the radius wants adjusting.
final class AdaptiveRadiusBudgetPolicy implements MarkerBudgetPolicy {
  /// Creates a policy that grows the radius by [growthFactor] up to
  /// [maximumAttempts] times.
  const AdaptiveRadiusBudgetPolicy({
    this.growthFactor = 1.5,
    this.maximumAttempts = 4,
  })  : assert(growthFactor > 1, 'The radius has to actually grow.'),
        assert(maximumAttempts >= 0, 'Attempts cannot be negative.');

  /// How much larger the clustering radius gets on each retry.
  final double growthFactor;

  /// How many retries are allowed before the result is truncated instead.
  ///
  /// Bounded so a pathological dataset cannot spin. Zero means never retry:
  /// cluster once, then truncate if needed.
  final int maximumAttempts;

  @override
  ClusteringResult<T> apply<T>({
    required ClusteringEngine engine,
    required ClusterDataset<T> dataset,
    required SpatialPointIndex index,
    required GeoViewport viewport,
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) {
    var result = engine.cluster<T>(
      dataset: dataset,
      index: index,
      viewport: viewport,
      configuration: configuration,
    );

    final budget = configuration.maximumMarkerCount;
    if (budget == null || result.markerCount <= budget) {
      return result;
    }

    var attemptedConfiguration = configuration;
    var totalDuration = result.computeDuration;

    for (var attempt = 0; attempt < maximumAttempts; attempt++) {
      attemptedConfiguration = attemptedConfiguration.copyWith(
        clusterRadiusPixels:
            attemptedConfiguration.clusterRadiusPixels * growthFactor,
      );
      result = engine.cluster<T>(
        dataset: dataset,
        index: index,
        viewport: viewport,
        configuration: attemptedConfiguration,
      );
      totalDuration += result.computeDuration;

      if (result.markerCount <= budget) {
        // Reports the whole cost, not just the pass that happened to succeed.
        return result.copyWith(computeDuration: totalDuration);
      }
    }

    return _truncate(result, budget).copyWith(computeDuration: totalDuration);
  }

  /// Keeps the [budget] largest entries, in their original order.
  ///
  /// Selection is by size so the most points survive; the surviving entries are
  /// then put back into the engine's canonical order, because a marker set
  /// sorted by size would reshuffle on every camera change and defeat the
  /// diffing that keeps markers from being rebuilt.
  ClusteringResult<T> _truncate<T>(ClusteringResult<T> result, int budget) {
    final byDescendingSize = List<ClusterEntry<T>>.of(result.entries)
      ..sort((a, b) {
        final sizes = b.pointCount.compareTo(a.pointCount);
        // Ties broken by id so the choice is deterministic rather than
        // dependent on the sort's stability.
        return sizes != 0 ? sizes : a.id.compareTo(b.id);
      });

    final keptIds = byDescendingSize.take(budget).map((e) => e.id).toSet();

    return result.copyWith(
      entries: result.entries.where((e) => keptIds.contains(e.id)).toList(),
      wasTruncated: true,
    );
  }
}
