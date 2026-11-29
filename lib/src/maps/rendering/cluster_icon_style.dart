import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Turns a cluster's size into the text drawn on its marker.
typedef ClusterLabelFormatter = String Function(int pointCount);

/// Writes the exact number of points.
///
/// Accurate, and the right default. Be aware that it also defeats caching when
/// a frame holds many clusters of differing sizes: every distinct number is a
/// distinct icon to draw. See [roundedClusterLabel] if that becomes the
/// bottleneck.
String exactClusterLabel(int pointCount) => '$pointCount';

/// Writes an approximate, rounded-down count such as `20+` or `1K+`.
///
/// Less precise, and dramatically cheaper. Because hundreds of different
/// cluster sizes collapse onto a handful of labels, a frame full of clusters
/// needs only a handful of distinct icons — so nearly every marker is a cache
/// hit and no drawing happens at all.
String roundedClusterLabel(int pointCount) {
  if (pointCount < 10) {
    return '$pointCount';
  }
  for (final threshold in const <int>[10, 20, 50, 100, 200, 500]) {
    if (pointCount < threshold * 2) {
      return '$threshold+';
    }
  }
  if (pointCount < 5000) {
    return '1K+';
  }
  if (pointCount < 10000) {
    return '5K+';
  }
  return '10K+';
}

/// One size and colour band, applied to clusters at or above a given size.
///
/// Bands rather than a continuous scale, because a marker whose size crept up
/// by a pixel per point would be redrawn constantly and read as noise. A
/// handful of distinct sizes tells the user "small, medium, large, huge" at a
/// glance, and keeps the icon cache small.
final class ClusterIconTier {
  /// Creates a tier.
  const ClusterIconTier({
    required this.minimumPointCount,
    required this.diameter,
    required this.fillColor,
    required this.labelColor,
    this.labelFontSize,
  })  : assert(minimumPointCount >= 0, 'A tier cannot start below zero.'),
        assert(diameter > 0, 'A marker needs a size.');

  /// The smallest cluster this tier applies to.
  final int minimumPointCount;

  /// The marker's diameter in logical pixels.
  final double diameter;

  /// The colour of the filled circle.
  final ui.Color fillColor;

  /// The colour of the number.
  final ui.Color labelColor;

  /// Font size in logical pixels, or null to derive one from [diameter].
  final double? labelFontSize;

  /// The font size to draw at.
  double get effectiveLabelFontSize => labelFontSize ?? diameter * 0.34;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClusterIconTier &&
          other.minimumPointCount == minimumPointCount &&
          other.diameter == diameter &&
          other.fillColor == fillColor &&
          other.labelColor == labelColor &&
          other.labelFontSize == labelFontSize;

  @override
  int get hashCode => Object.hash(
        minimumPointCount,
        diameter,
        fillColor,
        labelColor,
        labelFontSize,
      );

  @override
  String toString() => 'ClusterIconTier($minimumPointCount+, ${diameter}px)';
}

/// How cluster markers look.
///
/// Everything here is a plain value, so a style compares by equality and can be
/// used as part of a cache key. Change the style and the cached icons drawn
/// under the old one stop being reachable, which is exactly what should happen.
final class ClusterIconStyle {
  /// Creates a style. The defaults are a usable, neutral appearance.
  const ClusterIconStyle({
    this.tiers = defaultTiers,
    this.borderColor = const ui.Color(0xFFFFFFFF),
    this.borderWidth = 3,
    this.shadowColor = const ui.Color(0x33000000),
    this.shadowWidth = 4,
    this.fontFamily,
    this.fontWeight = FontWeight.w600,
    this.labelFormatter = exactClusterLabel,
  })  : assert(borderWidth >= 0, 'A border cannot be negative.'),
        assert(shadowWidth >= 0, 'A shadow cannot be negative.');

  /// A neutral four-band scale, smallest first.
  static const List<ClusterIconTier> defaultTiers = <ClusterIconTier>[
    ClusterIconTier(
      minimumPointCount: 0,
      diameter: 40,
      fillColor: ui.Color(0xFF0E6C89),
      labelColor: ui.Color(0xFFFFFFFF),
    ),
    ClusterIconTier(
      minimumPointCount: 10,
      diameter: 50,
      fillColor: ui.Color(0xFF127EA0),
      labelColor: ui.Color(0xFFFFFFFF),
    ),
    ClusterIconTier(
      minimumPointCount: 100,
      diameter: 62,
      fillColor: ui.Color(0xFFB8641C),
      labelColor: ui.Color(0xFFFFFFFF),
    ),
    ClusterIconTier(
      minimumPointCount: 1000,
      diameter: 76,
      fillColor: ui.Color(0xFF9C3D14),
      labelColor: ui.Color(0xFFFFFFFF),
    ),
  ];

  /// The size and colour bands, which need not be sorted.
  final List<ClusterIconTier> tiers;

  /// The ring drawn around the filled circle.
  final ui.Color borderColor;

  /// The ring's thickness in logical pixels. Zero draws no ring.
  final double borderWidth;

  /// A soft halo drawn outside the border, to lift the marker off the map.
  final ui.Color shadowColor;

  /// The halo's thickness in logical pixels. Zero draws no halo.
  final double shadowWidth;

  /// The font family for the number, or null for the platform default.
  final String? fontFamily;

  /// The font weight for the number.
  final FontWeight fontWeight;

  /// Turns a cluster's size into the text drawn on it.
  final ClusterLabelFormatter labelFormatter;

  /// The tier that applies to a cluster of [pointCount] points.
  ///
  /// The highest tier whose threshold has been reached; falls back to the
  /// lowest tier when none has.
  ClusterIconTier tierFor(int pointCount) {
    // Not an assert in the constructor: `tiers.length` is a property access,
    // which a const constructor cannot evaluate.
    if (tiers.isEmpty) {
      throw StateError('A ClusterIconStyle needs at least one tier.');
    }
    ClusterIconTier? best;
    ClusterIconTier? lowest;
    for (final tier in tiers) {
      if (lowest == null || tier.minimumPointCount < lowest.minimumPointCount) {
        lowest = tier;
      }
      if (pointCount >= tier.minimumPointCount &&
          (best == null || tier.minimumPointCount > best.minimumPointCount)) {
        best = tier;
      }
    }
    // Falling back to the *lowest* tier rather than the first one listed is
    // what keeps this independent of the order tiers were declared in.
    return best ?? lowest!;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClusterIconStyle &&
          _tiersEqual(other.tiers, tiers) &&
          other.borderColor == borderColor &&
          other.borderWidth == borderWidth &&
          other.shadowColor == shadowColor &&
          other.shadowWidth == shadowWidth &&
          other.fontFamily == fontFamily &&
          other.fontWeight == fontWeight &&
          other.labelFormatter == labelFormatter;

  @override
  int get hashCode => Object.hash(
        Object.hashAll(tiers),
        borderColor,
        borderWidth,
        shadowColor,
        shadowWidth,
        fontFamily,
        fontWeight,
        labelFormatter,
      );

  static bool _tiersEqual(List<ClusterIconTier> a, List<ClusterIconTier> b) {
    if (identical(a, b)) {
      return true;
    }
    if (a.length != b.length) {
      return false;
    }
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) {
        return false;
      }
    }
    return true;
  }
}
