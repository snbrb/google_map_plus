import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus_core.dart';

void main() {
  group('expand', () {
    test('pads by the configured fraction of the viewport size', () {
      const calculator = ViewportPaddingCalculator(paddingFraction: 0.25);
      const bounds = MapBounds(minX: 0.4, minY: 0.4, maxX: 0.8, maxY: 0.6);

      final padded = calculator.expand(bounds, minimumPadding: 0);

      // width 0.4 * 0.25 = 0.1 ; height 0.2 * 0.25 = 0.05
      expect(padded.minX, closeTo(0.3, 1e-12));
      expect(padded.maxX, closeTo(0.9, 1e-12));
      expect(padded.minY, closeTo(0.35, 1e-12));
      expect(padded.maxY, closeTo(0.65, 1e-12));
    });

    test('takes the minimum when the fraction would be smaller', () {
      const calculator = ViewportPaddingCalculator(paddingFraction: 0.01);
      const bounds = MapBounds(minX: 0.4, minY: 0.4, maxX: 0.6, maxY: 0.6);

      final padded = calculator.expand(bounds, minimumPadding: 0.05);

      expect(padded.minX, closeTo(0.35, 1e-12));
      expect(padded.maxX, closeTo(0.65, 1e-12));
    });

    test('takes the fraction when it is larger than the minimum', () {
      const calculator = ViewportPaddingCalculator(paddingFraction: 0.5);
      const bounds = MapBounds(minX: 0.4, minY: 0.4, maxX: 0.6, maxY: 0.6);

      final padded = calculator.expand(bounds, minimumPadding: 0.01);

      expect(padded.minX, closeTo(0.3, 1e-12));
      expect(padded.maxX, closeTo(0.7, 1e-12));
    });

    test('a zero fraction still honours the minimum', () {
      const calculator = ViewportPaddingCalculator(paddingFraction: 0);
      const bounds = MapBounds(minX: 0.4, minY: 0.4, maxX: 0.6, maxY: 0.6);

      final padded = calculator.expand(bounds, minimumPadding: 0.02);

      expect(padded.minX, closeTo(0.38, 1e-12));
      expect(padded.maxX, closeTo(0.62, 1e-12));
    });

    test('rejects a negative fraction', () {
      expect(
        () => ViewportPaddingCalculator(paddingFraction: -0.1),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  // The decision this whole class exists for: pad by at least one grid cell,
  // and every cell touching the visible region is *wholly* inside the padded
  // region. That is what makes a cluster's centroid exact rather than a
  // partial average that slides as the user pans.
  group('the one-cell padding guarantee', () {
    /// Every cell that overlaps [visible] must lie entirely within [padded].
    void expectWholeCellsCovered({
      required MapBounds visible,
      required MapBounds padded,
      required double cellSize,
    }) {
      final firstCellX = (visible.minX / cellSize).floor();
      final lastCellX = (visible.maxX / cellSize).floor();
      final firstCellY = (visible.minY / cellSize).floor();
      final lastCellY = (visible.maxY / cellSize).floor();

      for (var cellX = firstCellX; cellX <= lastCellX; cellX++) {
        for (var cellY = firstCellY; cellY <= lastCellY; cellY++) {
          final left = cellX * cellSize;
          final right = (cellX + 1) * cellSize;
          final top = cellY * cellSize;
          final bottom = (cellY + 1) * cellSize;

          for (final x in <double>[left, right]) {
            for (final y in <double>[top, bottom]) {
              expect(
                padded.contains(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0)),
                isTrue,
                reason:
                    'cell ($cellX, $cellY) corner ($x, $y) '
                    'escaped the padded bounds',
              );
            }
          }
        }
      }
    }

    test('holds across many viewport sizes and positions', () {
      const calculator = ViewportPaddingCalculator(paddingFraction: 0.2);
      final random = math.Random(20260829);

      for (var attempt = 0; attempt < 300; attempt++) {
        final cellSize = <double>[0.002, 0.01, 0.05, 0.1][attempt % 4];
        final width = 0.02 + random.nextDouble() * 0.5;
        final height = 0.02 + random.nextDouble() * 0.5;
        final minX = random.nextDouble() * (1.0 - width);
        final minY = random.nextDouble() * (1.0 - height);

        final visible = MapBounds(
          minX: minX,
          minY: minY,
          maxX: minX + width,
          maxY: minY + height,
        );
        final padded = calculator.expand(visible, minimumPadding: cellSize);

        expectWholeCellsCovered(
          visible: visible,
          padded: padded,
          cellSize: cellSize,
        );
      }
    });

    test('fails without the minimum, which is why it is required', () {
      // A viewport whose own fraction-based padding is far smaller than a cell.
      const calculator = ViewportPaddingCalculator(paddingFraction: 0.001);
      const cellSize = 0.1;
      const visible = MapBounds(
        minX: 0.301,
        minY: 0.301,
        maxX: 0.399,
        maxY: 0.399,
      );

      final withoutMinimum = calculator.expand(visible, minimumPadding: 0);
      final withMinimum = calculator.expand(visible, minimumPadding: cellSize);

      // The cell spanning 0.3..0.4 is only partly covered without the floor.
      expect(withoutMinimum.contains(0.3, 0.35), isFalse);
      expect(withMinimum.contains(0.3, 0.35), isTrue);
      expect(withMinimum.contains(0.4, 0.35), isTrue);
    });
  });
}
