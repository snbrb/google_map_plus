import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus_desktop/src/map_messages.dart';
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
}
