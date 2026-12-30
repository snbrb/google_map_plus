import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'cluster_icon_style.dart';

/// Draws a cluster marker and encodes it for the Maps SDK.
///
/// ## Why this is worth isolating
///
/// The Maps SDK will not take a widget or a painter — it wants an image. So
/// every cluster marker has to go through `PictureRecorder` → `Canvas` →
/// `Picture.toImage()` → PNG encode. That is milliseconds of work, on the UI
/// isolate, per distinct icon.
///
/// Clustering 40,000 points takes a few hundred microseconds. Drawing four
/// hundred icons for the result can take longer than the clustering did, which
/// makes this — not the algorithm — the thing that drops frames. Isolating it
/// behind an interface is what lets [ClusterIconCache] wrap it, and lets tests
/// count how often it actually runs.
abstract interface class ClusterIconPainter {
  /// Draws one marker and returns it as PNG bytes.
  ///
  /// [devicePixelRatio] scales the drawing so the marker is sharp on the
  /// device it will be shown on. It is a separate argument rather than part of
  /// the style because it belongs to the screen, not to the design.
  Future<Uint8List> paintClusterIcon({
    required String label,
    required ClusterIconTier tier,
    required ClusterIconStyle style,
    required double devicePixelRatio,
  });
}

/// Draws a filled circle with a ring, a soft halo, and the count in the middle.
final class BubbleClusterIconPainter implements ClusterIconPainter {
  /// Creates the painter. It holds no state.
  const BubbleClusterIconPainter();

  @override
  Future<Uint8List> paintClusterIcon({
    required String label,
    required ClusterIconTier tier,
    required ClusterIconStyle style,
    required double devicePixelRatio,
  }) async {
    // Everything is measured in logical pixels and multiplied up once, so the
    // design stays resolution-independent and only the output gets denser.
    final sizeInPixels = (tier.diameter * devicePixelRatio).ceil();
    final centre = sizeInPixels / 2;
    final outerRadius = sizeInPixels / 2;
    final haloWidth = style.shadowWidth * devicePixelRatio;
    final borderWidth = style.borderWidth * devicePixelRatio;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final origin = ui.Offset(centre, centre);

    if (haloWidth > 0) {
      canvas.drawCircle(
        origin,
        outerRadius,
        ui.Paint()..color = style.shadowColor,
      );
    }
    if (borderWidth > 0) {
      canvas.drawCircle(
        origin,
        outerRadius - haloWidth,
        ui.Paint()..color = style.borderColor,
      );
    }
    canvas.drawCircle(
      origin,
      outerRadius - haloWidth - borderWidth,
      ui.Paint()..color = tier.fillColor,
    );

    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: tier.labelColor,
          fontSize: tier.effectiveLabelFontSize * devicePixelRatio,
          fontWeight: style.fontWeight,
          fontFamily: style.fontFamily,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();

    textPainter.paint(
      canvas,
      ui.Offset(
        centre - textPainter.width / 2,
        centre - textPainter.height / 2,
      ),
    );

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(sizeInPixels, sizeInPixels);
      try {
        final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
        if (encoded == null) {
          throw StateError('Failed to encode a cluster icon for "$label".');
        }
        return encoded.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      // Pictures and images hold native memory that the garbage collector
      // cannot see, so a leak here would not show up as Dart heap growth.
      picture.dispose();
      textPainter.dispose();
    }
  }
}
