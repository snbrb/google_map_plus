import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

import '../desktop/web_view_maps_platform.dart';
import 'map_driver.dart';

/// macOS, drawn by the Maps JavaScript API in a web view.
///
/// The app needs the `com.apple.security.network.client` entitlement, and an
/// API key with the Maps JavaScript API enabled. Pass the key with
/// `--dart-define=GOOGLE_MAPS_API_KEY=...`, or register the driver yourself
/// with a [MapDriverConfig] before the first map is built.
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
