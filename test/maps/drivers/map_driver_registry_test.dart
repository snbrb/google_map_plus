import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus.dart';

class _RecordingDriver extends MapDriver<MapDriverConfig> {
  _RecordingDriver() : super(config: const MapDriverConfig(apiKey: 'test-key'));

  int inits = 0;

  @override
  Future<void> init() async => inits++;
}

void main() {
  tearDown(() {
    resetMapDriver();
    debugDefaultTargetPlatformOverride = null;
  });

  test('picks the built-in driver for the platform', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(mapDriver, isA<AndroidMapDriver>());
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(mapDriver, isA<IOSMapDriver>());
  }, testOn: 'vm');

  test('has no built-in driver for desktop', () {
    for (final platform in <TargetPlatform>[
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(mapDriver.isSupported, isFalse, reason: '$platform');
    }
  }, testOn: 'vm');

  test('a registered driver is initialised and used', () {
    final driver = registerMapDriver(_RecordingDriver());

    expect(mapDriver, same(driver));
    expect(driver.inits, 1);
  });
}
