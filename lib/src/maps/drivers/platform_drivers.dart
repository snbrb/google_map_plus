import 'map_driver.dart';

/// Android, drawn by `google_maps_flutter`.
class AndroidMapDriver extends MapDriver<MapDriverConfig> {
  /// Creates the driver.
  const AndroidMapDriver({super.config = const MapDriverConfig()});
}

/// iOS, drawn by `google_maps_flutter`.
class IOSMapDriver extends MapDriver<MapDriverConfig> {
  /// Creates the driver.
  const IOSMapDriver({super.config = const MapDriverConfig()});
}

/// Web, drawn by `google_maps_flutter_web`.
class WebMapDriver extends MapDriver<MapDriverConfig> {
  /// Creates the driver.
  const WebMapDriver({super.config = const MapDriverConfig()});
}

/// A platform nothing here can draw a map on.
class UnsupportedMapDriver extends MapDriver<MapDriverConfig> {
  /// Creates the driver.
  const UnsupportedMapDriver({super.config = const MapDriverConfig()});

  @override
  bool get isSupported => false;
}
