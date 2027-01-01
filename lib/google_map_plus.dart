/// High-performance clustering for Google Maps in Flutter.
///
/// This is the full public API: the clustering engine plus the Google Maps
/// rendering layer that turns its results into markers.
///
/// If you only need the engine — for tests, benchmarks, background isolates,
/// or a different map renderer — import
/// `package:google_map_plus/google_map_plus_core.dart` instead, which pulls in
/// neither Flutter nor Google Maps.
library;

export 'package:google_maps_flutter/google_maps_flutter.dart';

export 'google_map_plus_core.dart';
export 'src/maps/controller/camera_change_throttle.dart';
export 'src/maps/controller/map_cluster_controller.dart';
export 'src/maps/drivers/desktop_drivers.dart';
export 'src/maps/drivers/map_driver.dart';
export 'src/maps/drivers/map_driver_registry.dart';
export 'src/maps/drivers/platform_drivers.dart';
export 'src/maps/rendering/cluster_icon_cache.dart';
export 'src/maps/rendering/cluster_icon_painter.dart';
export 'src/maps/rendering/cluster_icon_style.dart';
export 'src/maps/rendering/cluster_marker_builder.dart';
export 'src/maps/widget/google_map_plus_widget.dart';
