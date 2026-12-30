import 'dart:math' as math;

import '../models/map_bounds.dart';

/// Decides how much to grow the visible bounds before clustering, and grows
/// them.
///
/// ## Why pad at all
///
/// The obvious reason is cosmetic. Filter to exactly the visible rectangle and
/// a marker appears the instant its point crosses the screen edge; markers pop
/// in and out as the user pans. Preparing a margin of points just off-screen
/// removes that.
///
/// ## The reason that actually matters
///
/// A cluster's position is the average of its members. If the padded region
/// stopped at the screen edge, a cluster sitting on that edge would average
/// only the members that happen to be on-screen — so panning slightly would
/// pull more members in, move the average, and make the marker visibly slide
/// around.
///
/// Making the padding at least one full grid cell wide fixes this outright. If
/// every side is grown by a cell, then any cell touching the visible region is
/// *entirely* inside the padded region, so every visible cluster sees all of
/// its members and its position is exact. Combined with a grid anchored to the
/// map rather than to the viewport, this is what makes clustering results
/// identical no matter where the user has panned to.
///
/// That is why [expand] takes [minimumPadding] as a required argument rather
/// than defaulting it: the caller is expected to pass the grid's cell size, and
/// forgetting to would reintroduce the drift.
final class ViewportPaddingCalculator {
  /// Creates a calculator that pads by [paddingFraction] of the viewport's own
  /// size, subject to the minimum passed to [expand].
  const ViewportPaddingCalculator({this.paddingFraction = 0.2})
    : assert(
        paddingFraction >= 0,
        'paddingFraction cannot be negative; that would shrink the viewport.',
      );

  /// How much of the viewport's own width and height to add on every side.
  ///
  /// Expressed as a fraction, so `0.2` grows a viewport by a fifth of its size
  /// in each direction. Scaling with the viewport keeps the margin visually
  /// consistent at every zoom.
  final double paddingFraction;

  /// Grows [bounds] on every side, never by less than [minimumPadding].
  ///
  /// [minimumPadding] is in normalised map units and is expected to be the
  /// clustering grid's cell size. See the class documentation for why that
  /// floor is load-bearing rather than a nicety.
  MapBounds expand(MapBounds bounds, {required double minimumPadding}) {
    final horizontalPadding = math.max(
      bounds.width * paddingFraction,
      minimumPadding,
    );
    final verticalPadding = math.max(
      bounds.height * paddingFraction,
      minimumPadding,
    );
    return bounds.expanded(byX: horizontalPadding, byY: verticalPadding);
  }
}
