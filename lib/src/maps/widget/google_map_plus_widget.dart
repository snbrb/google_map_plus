import 'dart:async';

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart' show OneSequenceGestureRecognizer;
import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../controller/map_cluster_controller.dart';

/// A `GoogleMap` with clustering already wired up.
///
/// The convenient path. It creates the map, connects it to a
/// [MapClusterController], feeds camera events in and markers back out, and
/// keeps the controller's pixel density in step with the screen.
///
/// ## When not to use this
///
/// `GoogleMap` has a great many parameters and this widget deliberately
/// forwards only the commonly used ones. An application that needs the rest —
/// or that already has a heavily customised map — should keep its own
/// `GoogleMap` and drive the controller directly. That is four lines, and it is
/// a first-class path rather than an escape hatch:
///
/// ```dart
/// GoogleMap(
///   initialCameraPosition: camera,
///   markers: controller.markers,
///   onMapCreated: (map) => controller.attachMap(map, initialZoom: camera.zoom),
///   onCameraMove: controller.handleCameraMove,
///   onCameraIdle: controller.handleCameraIdle,
/// )
/// ```
///
/// Forcing a wrapper on an application that has outgrown it is exactly the
/// coupling this package is meant to avoid.
class GoogleMapPlus extends StatefulWidget {
  /// Creates a clustered map driven by [controller].
  const GoogleMapPlus({
    required this.controller,
    required this.initialCameraPosition,
    super.key,
    this.mapType = MapType.normal,
    this.minMaxZoomPreference = MinMaxZoomPreference.unbounded,
    this.myLocationEnabled = false,
    this.myLocationButtonEnabled = true,
    this.zoomControlsEnabled = true,
    this.zoomGesturesEnabled = true,
    this.scrollGesturesEnabled = true,
    this.rotateGesturesEnabled = true,
    this.tiltGesturesEnabled = true,
    this.compassEnabled = true,
    this.mapToolbarEnabled = true,
    this.trafficEnabled = false,
    this.buildingsEnabled = true,
    this.liteModeEnabled = false,
    this.padding = EdgeInsets.zero,
    this.style,
    this.circles = const <Circle>{},
    this.polygons = const <Polygon>{},
    this.polylines = const <Polyline>{},
    this.gestureRecognizers,
    this.onMapCreated,
    this.onTap,
    this.onLongPress,
    this.onCameraMoveStarted,
    this.onCameraMove,
  });

  /// The controller that decides which markers to draw.
  ///
  /// Owned by the caller: this widget does not dispose it, because a controller
  /// commonly outlives the widget that shows it.
  final MapClusterController<Object?> controller;

  /// Where the camera starts.
  final CameraPosition initialCameraPosition;

  /// See `GoogleMap.mapType`.
  final MapType mapType;

  /// See `GoogleMap.minMaxZoomPreference`.
  final MinMaxZoomPreference minMaxZoomPreference;

  /// See `GoogleMap.myLocationEnabled`.
  final bool myLocationEnabled;

  /// See `GoogleMap.myLocationButtonEnabled`.
  final bool myLocationButtonEnabled;

  /// See `GoogleMap.zoomControlsEnabled`.
  final bool zoomControlsEnabled;

  /// See `GoogleMap.zoomGesturesEnabled`.
  final bool zoomGesturesEnabled;

  /// See `GoogleMap.scrollGesturesEnabled`.
  final bool scrollGesturesEnabled;

  /// See `GoogleMap.rotateGesturesEnabled`.
  final bool rotateGesturesEnabled;

  /// See `GoogleMap.tiltGesturesEnabled`.
  final bool tiltGesturesEnabled;

  /// See `GoogleMap.compassEnabled`.
  final bool compassEnabled;

  /// See `GoogleMap.mapToolbarEnabled`.
  final bool mapToolbarEnabled;

  /// See `GoogleMap.trafficEnabled`.
  final bool trafficEnabled;

  /// See `GoogleMap.buildingsEnabled`.
  final bool buildingsEnabled;

  /// See `GoogleMap.liteModeEnabled`.
  final bool liteModeEnabled;

  /// See `GoogleMap.padding`.
  final EdgeInsets padding;

  /// See `GoogleMap.style`.
  final String? style;

  /// Circles drawn alongside the clustered markers.
  final Set<Circle> circles;

  /// Polygons drawn alongside the clustered markers.
  final Set<Polygon> polygons;

  /// Polylines drawn alongside the clustered markers.
  final Set<Polyline> polylines;

  /// See `GoogleMap.gestureRecognizers`.
  final Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers;

  /// Called once the underlying map exists, after the controller is attached.
  final void Function(GoogleMapController controller)? onMapCreated;

  /// See `GoogleMap.onTap`.
  final ArgumentCallback<LatLng>? onTap;

  /// See `GoogleMap.onLongPress`.
  final ArgumentCallback<LatLng>? onLongPress;

  /// See `GoogleMap.onCameraMoveStarted`.
  final VoidCallback? onCameraMoveStarted;

  /// Called on every camera movement, after the controller has seen it.
  ///
  /// The controller consumes camera movement itself, so this exists for
  /// applications that also want to observe it — to show the live zoom, say.
  /// It is *not* throttled: it fires on every frame of a gesture, exactly as
  /// `GoogleMap.onCameraMove` does. Do only cheap work in it.
  final CameraPositionCallback? onCameraMove;

  @override
  State<GoogleMapPlus> createState() => _GoogleMapPlusState();
}

class _GoogleMapPlusState extends State<GoogleMapPlus> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(GoogleMapPlus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Icons are drawn for a specific pixel density, so the controller has to
    // know about a move between screens or a density change.
    widget.controller.updateDevicePixelRatio(
      MediaQuery.devicePixelRatioOf(context),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    // Detached but not disposed: the controller belongs to whoever made it.
    widget.controller.detachMap();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _handleCameraMove(CameraPosition position) {
    widget.controller.handleCameraMove(position);
    widget.onCameraMove?.call(position);
  }

  void _handleMapCreated(GoogleMapController mapController) {
    widget.controller.attachMap(
      mapController,
      initialZoom: widget.initialCameraPosition.zoom,
    );
    // One pass immediately, so the map is not blank until the user touches it.
    unawaited(widget.controller.handleCameraIdle());
    widget.onMapCreated?.call(mapController);
  }

  @override
  Widget build(BuildContext context) => GoogleMap(
        initialCameraPosition: widget.initialCameraPosition,
        markers: widget.controller.markers,
        circles: widget.circles,
        polygons: widget.polygons,
        polylines: widget.polylines,
        onMapCreated: _handleMapCreated,
        onCameraMove: _handleCameraMove,
        onCameraIdle: widget.controller.handleCameraIdle,
        onCameraMoveStarted: widget.onCameraMoveStarted,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        mapType: widget.mapType,
        minMaxZoomPreference: widget.minMaxZoomPreference,
        myLocationEnabled: widget.myLocationEnabled,
        myLocationButtonEnabled: widget.myLocationButtonEnabled,
        zoomControlsEnabled: widget.zoomControlsEnabled,
        zoomGesturesEnabled: widget.zoomGesturesEnabled,
        scrollGesturesEnabled: widget.scrollGesturesEnabled,
        rotateGesturesEnabled: widget.rotateGesturesEnabled,
        tiltGesturesEnabled: widget.tiltGesturesEnabled,
        compassEnabled: widget.compassEnabled,
        mapToolbarEnabled: widget.mapToolbarEnabled,
        trafficEnabled: widget.trafficEnabled,
        buildingsEnabled: widget.buildingsEnabled,
        liteModeEnabled: widget.liteModeEnabled,
        padding: widget.padding,
        style: widget.style,
        gestureRecognizers: widget.gestureRecognizers ??
            const <Factory<OneSequenceGestureRecognizer>>{},
      );
}
