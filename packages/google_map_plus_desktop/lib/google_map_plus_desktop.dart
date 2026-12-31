/// Desktop support for `google_map_plus`.
library;

import 'package:google_map_plus/google_map_plus.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

import 'src/web_view_maps_platform.dart';

export 'src/web_view_maps_platform.dart' show WebViewGoogleMapsPlatform;

/// Draws the map on macOS.
class MacOSMapDriver extends MapDriver<MapDriverConfig> {
  /// Creates the driver.
  const MacOSMapDriver({
    super.config = const MapDriverConfig(
      apiKey: String.fromEnvironment('GOOGLE_MAPS_API_KEY'),
    ),
  });

  @override
  Future<void> init() {
    GoogleMapsFlutterPlatform.instance = WebViewGoogleMapsPlatform(
      apiKey: config.apiKey ?? '',
    );
    return Future<void>.value();
  }
}

/// Called by Flutter at startup to register the desktop driver.
abstract final class GoogleMapPlusDesktop {
  /// Registers the driver for this platform.
  static void registerWith() => registerMapDriver(const MacOSMapDriver());
}
