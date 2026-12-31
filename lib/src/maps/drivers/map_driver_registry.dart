import 'dart:async';

import 'package:flutter/foundation.dart';

import 'map_driver.dart';
import 'platform_drivers.dart';

MapDriver<MapDriverConfig>? _registered;

/// The driver for the platform the app is running on: the registered one, or
/// else the built-in one.
MapDriver<MapDriverConfig> get mapDriver =>
    _registered ?? createDefaultMapDriver();

/// Makes [driver] the one in use, replacing any registered before it, and
/// initialises it.
T registerMapDriver<T extends MapDriver<MapDriverConfig>>(T driver) {
  _registered = driver;
  unawaited(driver.init());
  return driver;
}

/// Forgets the registered driver.
@visibleForTesting
void resetMapDriver() => _registered = null;

/// The built-in driver for this platform.
///
/// Desktop has none: `google_map_plus_desktop` registers one.
MapDriver<MapDriverConfig> createDefaultMapDriver() {
  if (kIsWeb) {
    return const WebMapDriver();
  }
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => const AndroidMapDriver(),
    TargetPlatform.iOS => const IOSMapDriver(),
    _ => const UnsupportedMapDriver(),
  };
}
