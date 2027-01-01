import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/src/maps/desktop/map_messages.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

/// The first 24 bytes of a PNG 80 pixels wide and 40 high.
final Uint8List _png = Uint8List(24)
  ..buffer.asByteData().setUint32(16, 80)
  ..buffer.asByteData().setUint32(20, 40);

void main() {
  test('sends a shared icon once, at its logical size', () {
    final encoder = MarkerEncoder();
    final icon = BitmapDescriptor.bytes(_png, imagePixelRatio: 2);
    final a = Marker(markerId: const MarkerId('a'), icon: icon);
    final b = Marker(markerId: const MarkerId('b'), icon: icon);

    final first = encoder.encode(MarkerUpdates.from(<Marker>{}, {a}));
    final second = encoder.encode(MarkerUpdates.from({a}, {a, b}));

    final icons = first['icons']! as Map<String, Object?>;
    final sent = icons.values.single! as Map<String, Object?>;
    expect(sent['width'], 40);
    expect(sent['height'], 20);
    expect(second['icons'], isEmpty);
    final added = (second['add']! as List<Object?>).single!;
    expect((added as Map<String, Object?>)['icon'], icons.keys.single);
  });

  test('names removed markers and leaves the default icon to the page', () {
    const a = Marker(markerId: MarkerId('a'));
    final encoder = MarkerEncoder();

    final added = encoder.encode(MarkerUpdates.from(<Marker>{}, {a}));
    final removed = encoder.encode(MarkerUpdates.from({a}, <Marker>{}));

    final marker = (added['add']! as List<Object?>).single!;
    expect((marker as Map<String, Object?>)['icon'], isNull);
    expect(removed['remove'], <String>['a']);
  });

  test('winds a hole against the outline, whichever way both were given', () {
    const outline = <LatLng>[LatLng(0, 0), LatLng(0, 9), LatLng(9, 9)];
    const hole = <LatLng>[LatLng(1, 2), LatLng(1, 8), LatLng(7, 8)];
    List<Object?> holeOf(List<LatLng> ring) {
      final polygon = Polygon(
        polygonId: const PolygonId('p'),
        points: outline,
        holes: [ring],
      );
      final options = encodePolygon(polygon)['options']!;
      return ((options as Map<String, Object?>)['paths']! as List)[1] as List;
    }

    expect(holeOf(hole), holeOf(hole.reversed.toList()));
    expect(holeOf(hole).first, encodeLatLng(hole.last));
  });

  test('leaves a shape unclickable unless it consumes taps', () {
    const circle = Circle(circleId: CircleId('c'), radius: 10);
    final options = encodeCircle(circle)['options']! as Map<String, Object?>;

    expect(options['clickable'], isFalse);
    expect(options['radius'], 10);
  });
}
