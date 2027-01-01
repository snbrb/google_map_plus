import 'dart:async';

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart' show OneSequenceGestureRecognizer;
import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/clustering/clustering_configuration.dart';
import '../../core/models/cluster_point.dart';
import '../controller/map_cluster_controller.dart';
import '../drivers/map_driver_registry.dart';
import '../rendering/cluster_icon_style.dart';
import '../rendering/cluster_transition.dart';
import '../rendering/marker_set_builder.dart';
import '../rendering/marker_spread.dart';

/// Called when a cluster is tapped, with the markers it stands for.
typedef ClusterMarkersTapCallback =
    void Function(LatLng position, List<Marker> markers);

/// A drop-in replacement for [GoogleMap] that clusters its markers.
///
/// Rename `GoogleMap` to `GoogleMapPlus`; every parameter stays the same.
///
/// ```dart
/// GoogleMapPlus(
///   initialCameraPosition: const CameraPosition(target: LatLng(51.5, -0.12)),
///   markers: myMarkers,
/// )
/// ```
///
/// A marker with no close neighbours is drawn exactly as you made it. Nearby
/// markers are replaced by a numbered bubble, and tapping it zooms in. If they
/// are all on the same spot, tapping it spreads them out instead.
///
/// Clusters slide apart and together as the zoom changes; turn that off with
/// [animateClusters].
///
/// Markers that are draggable, invisible, or assigned to a `clusterManagerId`
/// are never clustered.
///
/// Use [GoogleMapPlus.controlled] to drive the map from a
/// [MapClusterController] holding your own data objects instead.
class GoogleMapPlus extends StatefulWidget {
  /// Creates a map that clusters [markers].
  const GoogleMapPlus({
    required this.initialCameraPosition,
    this.style,
    this.onMapCreated,
    this.gestureRecognizers = const <Factory<OneSequenceGestureRecognizer>>{},
    this.webGestureHandling,
    this.webCameraControlPosition,
    this.webCameraControlEnabled = true,
    this.compassEnabled = true,
    this.mapToolbarEnabled = true,
    this.mapTypeControlEnabled = false,
    this.fullscreenControlEnabled = false,
    this.streetViewControlEnabled = false,
    this.cameraTargetBounds = CameraTargetBounds.unbounded,
    this.mapType = MapType.normal,
    this.minMaxZoomPreference = MinMaxZoomPreference.unbounded,
    this.rotateGesturesEnabled = true,
    this.scrollGesturesEnabled = true,
    this.zoomControlsEnabled = true,
    this.zoomGesturesEnabled = true,
    this.liteModeEnabled = false,
    this.tiltGesturesEnabled = true,
    this.fortyFiveDegreeImageryEnabled = false,
    this.myLocationEnabled = false,
    this.myLocationButtonEnabled = true,
    this.layoutDirection,
    this.padding = EdgeInsets.zero,
    this.indoorViewEnabled = false,
    this.trafficEnabled = false,
    this.buildingsEnabled = true,
    this.markers = const <Marker>{},
    this.polygons = const <Polygon>{},
    this.polylines = const <Polyline>{},
    this.circles = const <Circle>{},
    this.clusterManagers = const <ClusterManager>{},
    this.heatmaps = const <Heatmap>{},
    this.onCameraMoveStarted,
    this.tileOverlays = const <TileOverlay>{},
    this.groundOverlays = const <GroundOverlay>{},
    this.onCameraMove,
    this.onCameraIdle,
    this.onTap,
    this.onLongPress,
    this.onPointOfInterestTap,
    this.markerType = GoogleMapMarkerType.marker,
    this.colorScheme,
    this.mapId,
    this.clustering = const ClusteringConfiguration(),
    this.clusterStyle = const ClusterIconStyle(),
    this.onClusterTap,
    this.animateClusters = true,
    super.key,
  }) : controller = null;

  /// Creates a map whose markers come from [controller].
  ///
  /// The caller owns the controller and disposes it.
  const GoogleMapPlus.controlled({
    required MapClusterController<Object?> this.controller,
    required this.initialCameraPosition,
    this.style,
    this.onMapCreated,
    this.gestureRecognizers = const <Factory<OneSequenceGestureRecognizer>>{},
    this.webGestureHandling,
    this.webCameraControlPosition,
    this.webCameraControlEnabled = true,
    this.compassEnabled = true,
    this.mapToolbarEnabled = true,
    this.mapTypeControlEnabled = false,
    this.fullscreenControlEnabled = false,
    this.streetViewControlEnabled = false,
    this.cameraTargetBounds = CameraTargetBounds.unbounded,
    this.mapType = MapType.normal,
    this.minMaxZoomPreference = MinMaxZoomPreference.unbounded,
    this.rotateGesturesEnabled = true,
    this.scrollGesturesEnabled = true,
    this.zoomControlsEnabled = true,
    this.zoomGesturesEnabled = true,
    this.liteModeEnabled = false,
    this.tiltGesturesEnabled = true,
    this.fortyFiveDegreeImageryEnabled = false,
    this.myLocationEnabled = false,
    this.myLocationButtonEnabled = true,
    this.layoutDirection,
    this.padding = EdgeInsets.zero,
    this.indoorViewEnabled = false,
    this.trafficEnabled = false,
    this.buildingsEnabled = true,
    this.polygons = const <Polygon>{},
    this.polylines = const <Polyline>{},
    this.circles = const <Circle>{},
    this.clusterManagers = const <ClusterManager>{},
    this.heatmaps = const <Heatmap>{},
    this.onCameraMoveStarted,
    this.tileOverlays = const <TileOverlay>{},
    this.groundOverlays = const <GroundOverlay>{},
    this.onCameraMove,
    this.onCameraIdle,
    this.onTap,
    this.onLongPress,
    this.onPointOfInterestTap,
    this.markerType = GoogleMapMarkerType.marker,
    this.colorScheme,
    this.mapId,
    super.key,
  }) : markers = const <Marker>{},
       clustering = const ClusteringConfiguration(),
       clusterStyle = const ClusterIconStyle(),
       onClusterTap = null,
       animateClusters = false;

  /// The controller given to [GoogleMapPlus.controlled], otherwise null.
  final MapClusterController<Object?>? controller;

  /// How markers are grouped.
  final ClusteringConfiguration clustering;

  /// How cluster bubbles look.
  final ClusterIconStyle clusterStyle;

  /// Replaces what happens when a cluster is tapped: zooming in, or spreading
  /// out markers that share a spot.
  final ClusterMarkersTapCallback? onClusterTap;

  /// Whether clusters slide apart and together when the grouping changes.
  ///
  /// Skipped when the platform asks for reduced motion, or when so many markers
  /// are on the map that redrawing them every frame would stutter.
  final bool animateClusters;

  /// See `GoogleMap.initialCameraPosition`.
  final CameraPosition initialCameraPosition;

  /// See `GoogleMap.style`.
  final String? style;

  /// See `GoogleMap.onMapCreated`.
  final MapCreatedCallback? onMapCreated;

  /// See `GoogleMap.gestureRecognizers`.
  final Set<Factory<OneSequenceGestureRecognizer>> gestureRecognizers;

  /// See `GoogleMap.webGestureHandling`.
  final WebGestureHandling? webGestureHandling;

  /// See `GoogleMap.webCameraControlPosition`.
  final WebCameraControlPosition? webCameraControlPosition;

  /// See `GoogleMap.webCameraControlEnabled`.
  final bool webCameraControlEnabled;

  /// See `GoogleMap.compassEnabled`.
  final bool compassEnabled;

  /// See `GoogleMap.mapToolbarEnabled`.
  final bool mapToolbarEnabled;

  /// See `GoogleMap.mapTypeControlEnabled`.
  final bool mapTypeControlEnabled;

  /// See `GoogleMap.fullscreenControlEnabled`.
  final bool fullscreenControlEnabled;

  /// See `GoogleMap.streetViewControlEnabled`.
  final bool streetViewControlEnabled;

  /// See `GoogleMap.cameraTargetBounds`.
  final CameraTargetBounds cameraTargetBounds;

  /// See `GoogleMap.mapType`.
  final MapType mapType;

  /// See `GoogleMap.minMaxZoomPreference`.
  final MinMaxZoomPreference minMaxZoomPreference;

  /// See `GoogleMap.rotateGesturesEnabled`.
  final bool rotateGesturesEnabled;

  /// See `GoogleMap.scrollGesturesEnabled`.
  final bool scrollGesturesEnabled;

  /// See `GoogleMap.zoomControlsEnabled`.
  final bool zoomControlsEnabled;

  /// See `GoogleMap.zoomGesturesEnabled`.
  final bool zoomGesturesEnabled;

  /// See `GoogleMap.liteModeEnabled`.
  final bool liteModeEnabled;

  /// See `GoogleMap.tiltGesturesEnabled`.
  final bool tiltGesturesEnabled;

  /// See `GoogleMap.fortyFiveDegreeImageryEnabled`.
  final bool fortyFiveDegreeImageryEnabled;

  /// See `GoogleMap.myLocationEnabled`.
  final bool myLocationEnabled;

  /// See `GoogleMap.myLocationButtonEnabled`.
  final bool myLocationButtonEnabled;

  /// See `GoogleMap.layoutDirection`.
  final TextDirection? layoutDirection;

  /// See `GoogleMap.padding`.
  final EdgeInsets padding;

  /// See `GoogleMap.indoorViewEnabled`.
  final bool indoorViewEnabled;

  /// See `GoogleMap.trafficEnabled`.
  final bool trafficEnabled;

  /// See `GoogleMap.buildingsEnabled`.
  final bool buildingsEnabled;

  /// See `GoogleMap.markers`.
  final Set<Marker> markers;

  /// See `GoogleMap.polygons`.
  final Set<Polygon> polygons;

  /// See `GoogleMap.polylines`.
  final Set<Polyline> polylines;

  /// See `GoogleMap.circles`.
  final Set<Circle> circles;

  /// See `GoogleMap.clusterManagers`.
  final Set<ClusterManager> clusterManagers;

  /// See `GoogleMap.heatmaps`.
  final Set<Heatmap> heatmaps;

  /// See `GoogleMap.onCameraMoveStarted`.
  final VoidCallback? onCameraMoveStarted;

  /// See `GoogleMap.tileOverlays`.
  final Set<TileOverlay> tileOverlays;

  /// See `GoogleMap.groundOverlays`.
  final Set<GroundOverlay> groundOverlays;

  /// See `GoogleMap.onCameraMove`.
  final CameraPositionCallback? onCameraMove;

  /// See `GoogleMap.onCameraIdle`.
  final VoidCallback? onCameraIdle;

  /// See `GoogleMap.onTap`.
  final ArgumentCallback<LatLng>? onTap;

  /// See `GoogleMap.onLongPress`.
  final ArgumentCallback<LatLng>? onLongPress;

  /// See `GoogleMap.onPointOfInterestTap`.
  final ArgumentCallback<PointOfInterestId>? onPointOfInterestTap;

  /// See `GoogleMap.markerType`.
  final GoogleMapMarkerType markerType;

  /// See `GoogleMap.colorScheme`.
  final MapColorScheme? colorScheme;

  /// See `GoogleMap.mapId`.
  final String? mapId;

  @override
  State<GoogleMapPlus> createState() => _GoogleMapPlusState();
}

class _GoogleMapPlusState extends State<GoogleMapPlus>
    with SingleTickerProviderStateMixin {
  /// Above this many markers, redrawing them every frame costs too much.
  static const int _maximumAnimatedMarkers = 300;

  /// Above this many of the caller's markers, working out where each one went
  /// takes long enough to drop a frame.
  static const int _maximumAnimatedMembers = 10000;

  late final AnimationController _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  )..addListener(() => setState(() {}));

  MarkerSetBuilder? _builder;

  /// What was last drawn, to animate the next change from.
  Map<MarkerId, DrawnMarker> _drawn = const <MarkerId, DrawnMarker>{};
  List<MarkerMove> _moves = const <MarkerMove>[];

  /// Set only when this widget made the controller, and so must dispose it.
  MapClusterController<Marker>? _ownController;
  GoogleMapController? _mapController;
  double? _zoom;

  /// The latest version of every clusterable marker, by id.
  Map<MarkerId, Marker> _clusterable = <MarkerId, Marker>{};

  /// Markers handed to the map as they are.
  Set<Marker> _passThrough = const <Marker>{};

  /// The markers on one spot that are currently spread out, if any.
  List<MarkerId> _spread = const <MarkerId>[];
  double _spreadZoom = 0;

  MapClusterController<Object?> get _controller =>
      widget.controller ?? _ownController!;

  @override
  void initState() {
    super.initState();
    ensureMapDriver();
    if (widget.controller == null) {
      _createOwnController();
    }
    _controller.addListener(_onControllerChanged);
  }

  void _createOwnController() {
    _partitionMarkers();
    final builder = MarkerSetBuilder(
      style: () => widget.clusterStyle,
      markerType: () => widget.markerType,
      onClusterTap: _handleClusterTap,
    );
    _builder = builder;
    _ownController = MapClusterController<Marker>(
      points: _toPoints(),
      configuration: widget.clustering,
      markerBuilder: builder,
    );
  }

  void _partitionMarkers() {
    final clusterable = <MarkerId, Marker>{};
    final passThrough = <Marker>{};
    for (final marker in widget.markers) {
      if (marker.draggable ||
          !marker.visible ||
          marker.clusterManagerId != null) {
        passThrough.add(marker);
      } else {
        clusterable[marker.markerId] = marker;
      }
    }
    _clusterable = clusterable;
    _passThrough = passThrough;
  }

  List<ClusterPoint<Marker>> _toPoints() => <ClusterPoint<Marker>>[
    for (final marker in _clusterable.values)
      ClusterPoint<Marker>(
        id: marker.markerId.value,
        latitude: marker.position.latitude,
        longitude: marker.position.longitude,
        data: marker,
      ),
  ];

  @override
  void didUpdateWidget(GoogleMapPlus oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldController = oldWidget.controller ?? _ownController;
    if (!identical(oldWidget.controller, widget.controller)) {
      oldController!
        ..removeListener(_onControllerChanged)
        ..detachMap();
      _ownController?.dispose();
      _ownController = null;
      _spread = const <MarkerId>[];
      _stopTransition();
      _drawn = const <MarkerId, DrawnMarker>{};
      if (widget.controller == null) {
        _createOwnController();
      }
      _controller
        ..addListener(_onControllerChanged)
        ..updateDevicePixelRatio(MediaQuery.devicePixelRatioOf(context));
      _attach();
      return;
    }
    if (_ownController != null) {
      _updateOwnController(oldWidget);
    }
  }

  void _updateOwnController(GoogleMapPlus oldWidget) {
    final previous = _clusterable;
    _partitionMarkers();
    // Only a change of membership or position can change the grouping. New
    // icons, info windows and callbacks are picked up in [build].
    final moved =
        previous.length != _clusterable.length ||
        _clusterable.entries.any(
          (entry) => previous[entry.key]?.position != entry.value.position,
        );
    final controller = _ownController!;
    if (moved) {
      _spread = const <MarkerId>[];
      controller.setPoints(_toPoints());
    }
    controller.updateConfiguration(widget.clustering);
    if (oldWidget.clusterStyle != widget.clusterStyle ||
        oldWidget.markerType != widget.markerType) {
      unawaited(controller.rebuildMarkers());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Icons are drawn for a specific pixel density, so the controller has to
    // know about a move between screens or a density change.
    _controller.updateDevicePixelRatio(MediaQuery.devicePixelRatioOf(context));
  }

  @override
  void dispose() {
    _transition.dispose();
    _controller
      ..removeListener(_onControllerChanged)
      ..detachMap();
    _ownController?.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      _animateChange();
      setState(() {});
    }
  }

  void _stopTransition() {
    _transition.stop();
    _moves = const <MarkerMove>[];
  }

  /// Starts sliding from what is on the map now to what is about to be.
  void _animateChange() {
    if (_ownController == null || !widget.animateClusters) {
      _stopTransition();
      _drawn = const <MarkerId, DrawnMarker>{};
      return;
    }
    final next = <MarkerId, DrawnMarker>{
      for (final marker in _visibleMarkers)
        if (_builder!.membersOf(marker) case (final count, final members))
          marker.markerId: DrawnMarker(marker, count, members)
        else
          marker.markerId: DrawnMarker(marker, 1, () => [marker.markerId]),
    };
    // A change that arrives mid-slide starts from where things have got to.
    final previous = <MarkerId, DrawnMarker>{..._drawn};
    for (final move in _moves) {
      final id = move.marker.markerId;
      final known = previous[id];
      if (known != null) {
        previous[id] = DrawnMarker(
          known.marker.copyWith(positionParam: move.at(_progress)),
          known.count,
          known.members,
        );
      }
    }
    _drawn = next;

    if (MediaQuery.disableAnimationsOf(context) ||
        next.length > _maximumAnimatedMarkers ||
        _membersIn(next) > _maximumAnimatedMembers) {
      _stopTransition();
      return;
    }
    final moves = planTransition(previous, next);
    // Nothing to move, as after a pan: leave any slide in progress to finish.
    if (moves.isEmpty && _moves.every((move) => _stillValid(move, next))) {
      return;
    }
    _moves = moves;
    unawaited(_transition.forward(from: 0));
  }

  int _membersIn(Map<MarkerId, DrawnMarker> frame) =>
      frame.values.fold(0, (total, drawn) => total + drawn.count);

  bool _stillValid(MarkerMove move, Map<MarkerId, DrawnMarker> next) =>
      next.containsKey(move.marker.markerId) != move.isLeaving;

  double get _progress => Curves.easeOut.transform(_transition.value);

  /// [markers] as they look part of the way through the slide.
  Set<Marker> _inMotion(Set<Marker> markers) {
    final moving = <MarkerId, MarkerMove>{
      for (final move in _moves) move.marker.markerId: move,
    };
    return <Marker>{
      for (final marker in markers)
        if (moving[marker.markerId] case final move?)
          marker.copyWith(positionParam: move.at(_progress))
        else
          marker,
      for (final move in _moves)
        if (move.isLeaving)
          move.marker.copyWith(positionParam: move.at(_progress)),
    };
  }

  void _attach() {
    final mapController = _mapController;
    if (mapController == null) {
      return;
    }
    _controller.attachMap(
      mapController,
      initialZoom: _zoom ?? widget.initialCameraPosition.zoom,
    );
    // One pass immediately, so the map is not blank until the user touches it.
    unawaited(_controller.refresh());
  }

  void _handleMapCreated(GoogleMapController mapController) {
    _mapController = mapController;
    _attach();
    widget.onMapCreated?.call(mapController);
  }

  void _handleCameraMove(CameraPosition position) {
    _zoom = position.zoom;
    // The spread is laid out in screen pixels, so it does not survive a zoom.
    if ((position.zoom - _spreadZoom).abs() > 0.5) {
      _collapse();
    }
    _controller.handleCameraMove(position);
    widget.onCameraMove?.call(position);
  }

  void _collapse() {
    if (_spread.isNotEmpty) {
      setState(() => _spread = const <MarkerId>[]);
    }
  }

  void _handleTap(LatLng position) {
    _collapse();
    widget.onTap?.call(position);
  }

  void _handleCameraIdle() {
    unawaited(_controller.handleCameraIdle());
    widget.onCameraIdle?.call();
  }

  void _handleClusterTap(LatLng position, List<Marker> markers) {
    final latest = <Marker>[
      for (final marker in markers) _clusterable[marker.markerId] ?? marker,
    ];
    final onClusterTap = widget.onClusterTap;
    if (onClusterTap != null) {
      onClusterTap(position, latest);
      return;
    }
    final zoom = _zoom ?? widget.initialCameraPosition.zoom;
    if (shareASpot(latest)) {
      setState(() {
        _spread = [for (final marker in latest) marker.markerId];
        _spreadZoom = zoom;
      });
      return;
    }
    _collapse();
    unawaited(
      _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(position, zoom + 2),
      ),
    );
  }

  Set<Marker> get _visibleMarkers {
    final own = _ownController;
    if (own == null) {
      return widget.controller!.markers;
    }
    final markers = <Marker>{..._passThrough};
    for (final marker in own.markers) {
      if (marker.markerId.value.startsWith(clusterMarkerIdPrefix)) {
        markers.add(marker);
        continue;
      }
      // Draw the caller's latest version, and drop one they have since removed.
      final latest = _clusterable[marker.markerId];
      if (latest != null) {
        markers.add(latest);
      }
    }
    return markers;
  }

  /// The spread markers, in the order they were spread.
  List<Marker> get _spreadMarkers => <Marker>[
    for (final id in _spread) ?_clusterable[id],
  ];

  /// Swaps the bubble on the spread spot for its markers, fanned out around it.
  Set<Marker> _spreadOut(Set<Marker> markers, List<Marker> spread) {
    final centre = spread.first.position;
    final positions = spreadAround(centre, spread.length, _spreadZoom);
    return <Marker>{
      for (final marker in markers)
        if (!_spread.contains(marker.markerId) &&
            !(marker.markerId.value.startsWith(clusterMarkerIdPrefix) &&
                spotOf(marker.position) == spotOf(centre)))
          marker,
      for (var i = 0; i < spread.length; i++)
        spread[i].copyWith(positionParam: positions[i]),
    };
  }

  /// A line from each spread marker back to where it really is.
  Set<Polyline> _spreadLegs(List<Marker> spread) {
    final centre = spread.first.position;
    final positions = spreadAround(centre, spread.length, _spreadZoom);
    return <Polyline>{
      for (var i = 0; i < spread.length; i++)
        Polyline(
          polylineId: PolylineId('gmap_plus_leg:$i'),
          points: <LatLng>[centre, positions[i]],
          color: const Color(0xFF607D8B),
          width: 2,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    var markers = _visibleMarkers;
    if (_transition.isAnimating) {
      markers = _inMotion(markers);
    }
    var polylines = widget.polylines;
    final spread = _spreadMarkers;
    if (spread.isNotEmpty) {
      markers = _spreadOut(markers, spread);
      polylines = <Polyline>{...polylines, ..._spreadLegs(spread)};
    }
    return GoogleMap(
      initialCameraPosition: widget.initialCameraPosition,
      style: widget.style,
      onMapCreated: _handleMapCreated,
      gestureRecognizers: widget.gestureRecognizers,
      webGestureHandling: widget.webGestureHandling,
      webCameraControlPosition: widget.webCameraControlPosition,
      webCameraControlEnabled: widget.webCameraControlEnabled,
      compassEnabled: widget.compassEnabled,
      mapToolbarEnabled: widget.mapToolbarEnabled,
      mapTypeControlEnabled: widget.mapTypeControlEnabled,
      fullscreenControlEnabled: widget.fullscreenControlEnabled,
      streetViewControlEnabled: widget.streetViewControlEnabled,
      cameraTargetBounds: widget.cameraTargetBounds,
      mapType: widget.mapType,
      minMaxZoomPreference: widget.minMaxZoomPreference,
      rotateGesturesEnabled: widget.rotateGesturesEnabled,
      scrollGesturesEnabled: widget.scrollGesturesEnabled,
      zoomControlsEnabled: widget.zoomControlsEnabled,
      zoomGesturesEnabled: widget.zoomGesturesEnabled,
      liteModeEnabled: widget.liteModeEnabled,
      tiltGesturesEnabled: widget.tiltGesturesEnabled,
      fortyFiveDegreeImageryEnabled: widget.fortyFiveDegreeImageryEnabled,
      myLocationEnabled: widget.myLocationEnabled,
      myLocationButtonEnabled: widget.myLocationButtonEnabled,
      layoutDirection: widget.layoutDirection,
      padding: widget.padding,
      indoorViewEnabled: widget.indoorViewEnabled,
      trafficEnabled: widget.trafficEnabled,
      buildingsEnabled: widget.buildingsEnabled,
      markers: markers,
      polygons: widget.polygons,
      polylines: polylines,
      circles: widget.circles,
      clusterManagers: widget.clusterManagers,
      heatmaps: widget.heatmaps,
      onCameraMoveStarted: widget.onCameraMoveStarted,
      tileOverlays: widget.tileOverlays,
      groundOverlays: widget.groundOverlays,
      onCameraMove: _handleCameraMove,
      onCameraIdle: _handleCameraIdle,
      onTap: _handleTap,
      onLongPress: widget.onLongPress,
      onPointOfInterestTap: widget.onPointOfInterestTap,
      markerType: widget.markerType,
      colorScheme: widget.colorScheme,
      mapId: widget.mapId,
    );
  }
}
