import 'dart:async';
import 'dart:collection';

import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'cluster_icon_painter.dart';
import 'cluster_icon_style.dart';

/// Remembers drawn cluster icons so they are not drawn twice.
///
/// ## Why this is the important optimisation
///
/// Panning a map does not usually change what the clusters *look like*. The
/// same "42", "7" and "308" bubbles are wanted frame after frame; only their
/// positions move. Redrawing and re-encoding each of them on every camera event
/// is pure waste, and it is waste on the UI isolate.
///
/// A cache turns that into a map lookup. In practice the hit rate while panning
/// is close to total.
///
/// ## Futures are cached, not results
///
/// A frame asks for many icons at once, and drawing is asynchronous. If the
/// finished bytes were cached, ten markers wanting the same "42" would all miss
/// — none of them has completed yet — and ten identical drawings would start.
/// Caching the pending work instead means the first request starts the drawing
/// and the other nine await the same future.
///
/// ## Bounded, least-recently-used
///
/// Zooming through a large dataset can produce a great many distinct counts, so
/// the cache is capped and evicts whatever was used longest ago. Without the
/// cap it would be a memory leak with a friendly name.
final class ClusterIconCache {
  /// Creates a cache holding at most [maximumEntries] icons.
  ClusterIconCache({
    ClusterIconPainter painter = const BubbleClusterIconPainter(),
    this.maximumEntries = 256,
  })  : _painter = painter,
        assert(maximumEntries > 0, 'A cache of nothing is not a cache.');

  final ClusterIconPainter _painter;

  /// The most icons kept before the least recently used one is dropped.
  final int maximumEntries;

  /// Insertion order is maintained by [LinkedHashMap], and a hit is re-inserted
  /// at the end, so the first key is always the least recently used one.
  final LinkedHashMap<String, Future<BitmapDescriptor>> _entries =
      LinkedHashMap<String, Future<BitmapDescriptor>>();

  var _hitCount = 0;
  var _missCount = 0;

  /// How many icons are currently held.
  int get length => _entries.length;

  /// How many requests were served without drawing.
  int get hitCount => _hitCount;

  /// How many requests had to draw.
  int get missCount => _missCount;

  /// The icon for a cluster of [pointCount] points, drawing it if necessary.
  Future<BitmapDescriptor> resolve({
    required int pointCount,
    required ClusterIconStyle style,
    required double devicePixelRatio,
  }) {
    final tier = style.tierFor(pointCount);
    final label = style.labelFormatter(pointCount);

    // Keyed on what the icon actually looks like, not on the point count. Two
    // clusters of 41 and 42 share a key under a rounding label formatter,
    // because they genuinely produce the same image.
    final key = '$label|${tier.hashCode}|${style.hashCode}|$devicePixelRatio';

    final cached = _entries.remove(key);
    if (cached != null) {
      _hitCount++;
      _entries[key] = cached;
      return cached;
    }

    _missCount++;
    final pending = _painter
        .paintClusterIcon(
          label: label,
          tier: tier,
          style: style,
          devicePixelRatio: devicePixelRatio,
        )
        .then(
          (bytes) => BitmapDescriptor.bytes(
            bytes,
            imagePixelRatio: devicePixelRatio,
          ),
        );

    _entries[key] = pending;
    _evictIfNeeded();

    // A failed drawing must not be remembered, or one transient failure would
    // become a permanently broken icon.
    //
    // The cleanup watches a *separate* future and swallows the error, because
    // rethrowing here would create a second failed future that nobody awaits —
    // which surfaces as an unhandled async error. The caller's copy of
    // [pending] still carries the error to them.
    unawaited(
      pending.then<void>(
        (_) {},
        onError: (Object _, StackTrace __) {
          // Only if it is still this attempt: a later request may already have
          // replaced the entry after an eviction.
          if (identical(_entries[key], pending)) {
            _entries.remove(key);
          }
        },
      ),
    );

    return pending;
  }

  /// Drops every cached icon.
  ///
  /// Worth calling when the style changes, though not strictly required: a new
  /// style produces different keys, so old icons simply become unreachable and
  /// age out. Clearing reclaims their memory immediately instead.
  void clear() {
    _entries.clear();
    _hitCount = 0;
    _missCount = 0;
  }

  void _evictIfNeeded() {
    while (_entries.length > maximumEntries) {
      _entries.remove(_entries.keys.first);
    }
  }
}
