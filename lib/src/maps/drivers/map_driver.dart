/// Configuration for a [MapDriver].
class MapDriverConfig {
  /// Creates a configuration.
  const MapDriverConfig({this.apiKey});

  /// The Google Maps API key, for drivers that cannot read it from the
  /// platform project. Android, iOS and web ignore it: they read the key from
  /// the manifest, the app delegate and `index.html`.
  final String? apiKey;
}

/// What draws the Google map on one platform.
///
/// The right driver is chosen automatically, so most apps never see this. A
/// package adds a platform by extending it and calling `registerMapDriver`.
abstract class MapDriver<T extends MapDriverConfig> {
  /// Creates a driver.
  const MapDriver({required this.config});

  /// How this driver was configured.
  final T config;

  /// Whether a map can be drawn with this driver.
  bool get isSupported => true;

  /// Prepares the driver. Called once, when it is registered.
  Future<void> init() => Future<void>.value();

  /// Releases whatever [init] took.
  Future<void> dispose() => Future<void>.value();
}
