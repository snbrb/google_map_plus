import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const painter = BubbleClusterIconPainter();
  const style = ClusterIconStyle();

  Future<ui.Image> decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  group('BubbleClusterIconPainter', () {
    test('produces a decodable PNG', () async {
      final bytes = await painter.paintClusterIcon(
        label: '42',
        tier: style.tierFor(42),
        style: style,
        devicePixelRatio: 1,
      );

      expect(bytes, isNotEmpty);
      // PNG magic number, so a silently-wrong encoding cannot pass.
      expect(bytes.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);

      final image = await decode(bytes);
      expect(image.width, style.tierFor(42).diameter.toInt());
      expect(image.height, image.width);
      image.dispose();
    });

    test('scales with the device pixel ratio', () async {
      final tier = style.tierFor(5);
      for (final ratio in <double>[1, 2, 3]) {
        final image = await decode(
          await painter.paintClusterIcon(
            label: '5',
            tier: tier,
            style: style,
            devicePixelRatio: ratio,
          ),
        );
        expect(image.width, (tier.diameter * ratio).ceil());
        image.dispose();
      }
    });

    test('bigger clusters get bigger icons', () async {
      var previousWidth = 0;
      for (final count in <int>[1, 9, 99, 999, 5000]) {
        final image = await decode(
          await painter.paintClusterIcon(
            label: '$count',
            tier: style.tierFor(count),
            style: style,
            devicePixelRatio: 1,
          ),
        );
        expect(
          image.width,
          greaterThanOrEqualTo(previousWidth),
          reason: 'a cluster of $count drew smaller than a smaller one',
        );
        previousWidth = image.width;
        image.dispose();
      }
      expect(previousWidth, greaterThan(style.tiers.first.diameter));
    });

    // Note the label chosen here. Comparing an icon of "1" against one of "2"
    // would be the obvious test and it does not work: flutter_test draws text
    // with a placeholder font whose glyphs are all identical boxes, so the two
    // encode to byte-identical PNGs. Comparing against an *empty* label still
    // proves the text is being drawn, without depending on glyph shapes.
    test('the label is actually drawn', () async {
      final labelled = await painter.paintClusterIcon(
        label: '42',
        tier: style.tierFor(42),
        style: style,
        devicePixelRatio: 1,
      );
      final blank = await painter.paintClusterIcon(
        label: '',
        tier: style.tierFor(42),
        style: style,
        devicePixelRatio: 1,
      );
      expect(labelled, isNot(blank));
    });

    test('handles a long label without failing', () async {
      final bytes = await painter.paintClusterIcon(
        label: '123456',
        tier: style.tierFor(123456),
        style: style,
        devicePixelRatio: 2,
      );
      expect(bytes, isNotEmpty);
    });

    test('draws with borders and shadow turned off', () async {
      const flat = ClusterIconStyle(borderWidth: 0, shadowWidth: 0);
      final bytes = await painter.paintClusterIcon(
        label: '8',
        tier: flat.tierFor(8),
        style: flat,
        devicePixelRatio: 1,
      );
      expect(bytes, isNotEmpty);
    });
  });

  group('tierFor', () {
    test('picks the highest tier the count reaches', () {
      expect(style.tierFor(0).minimumPointCount, 0);
      expect(style.tierFor(9).minimumPointCount, 0);
      expect(style.tierFor(10).minimumPointCount, 10);
      expect(style.tierFor(99).minimumPointCount, 10);
      expect(style.tierFor(100).minimumPointCount, 100);
      expect(style.tierFor(999).minimumPointCount, 100);
      expect(style.tierFor(1000).minimumPointCount, 1000);
      expect(style.tierFor(999999).minimumPointCount, 1000);
    });

    test('does not depend on the order tiers were listed in', () {
      final reversed = ClusterIconStyle(
        tiers: ClusterIconStyle.defaultTiers.reversed.toList(),
      );
      for (final count in <int>[0, 9, 10, 99, 100, 999, 1000, 99999]) {
        expect(reversed.tierFor(count), style.tierFor(count));
      }
    });

    test('explains itself when no tiers were given', () {
      expect(
        () => const ClusterIconStyle(tiers: <ClusterIconTier>[]).tierFor(5),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('label formatters', () {
    test('exact writes the number', () {
      expect(exactClusterLabel(1), '1');
      expect(exactClusterLabel(4321), '4321');
    });

    test('rounded collapses many counts onto few labels', () {
      expect(roundedClusterLabel(1), '1');
      expect(roundedClusterLabel(9), '9');
      expect(roundedClusterLabel(10), '10+');
      expect(roundedClusterLabel(19), '10+');
      expect(roundedClusterLabel(20), '20+');
      expect(roundedClusterLabel(99), '50+');
      expect(roundedClusterLabel(150), '100+');
      expect(roundedClusterLabel(999), '500+');
      expect(roundedClusterLabel(2500), '1K+');
      expect(roundedClusterLabel(7000), '5K+');
      expect(roundedClusterLabel(40000), '10K+');
    });

    test('rounding is what makes a busy frame cacheable', () {
      // Every cluster size from 1 to 5,000 collapses onto a handful of labels,
      // so a frame full of differently-sized clusters needs only that many
      // distinct icons drawn.
      final distinct = <String>{
        for (var count = 1; count <= 5000; count++) roundedClusterLabel(count),
      };
      expect(distinct.length, lessThan(20));

      final exact = <String>{
        for (var count = 1; count <= 5000; count++) exactClusterLabel(count),
      };
      expect(exact.length, 5000);
    });
  });

  group('value semantics', () {
    test('identical styles compare equal, so they share cache keys', () {
      expect(const ClusterIconStyle(), const ClusterIconStyle());
      expect(
        const ClusterIconStyle().hashCode,
        const ClusterIconStyle().hashCode,
      );
    });

    test('a changed style is a different style', () {
      expect(
        const ClusterIconStyle(),
        isNot(const ClusterIconStyle(borderWidth: 6)),
      );
      expect(
        const ClusterIconStyle(),
        isNot(const ClusterIconStyle(labelFormatter: roundedClusterLabel)),
      );
    });
  });
}
