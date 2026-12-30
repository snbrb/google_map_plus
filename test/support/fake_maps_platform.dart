import 'dart:async';

import 'package:flutter/services.dart' show PlatformViewCreatedCallback;
import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

/// A map with no native side: records what it is asked to draw and lets a test
/// decide what region it is showing.
class FakeMapsPlatform extends GoogleMapsFlutterPlatform {
  /// The region reported to callers. Roughly London at city zoom.
  LatLngBounds region = LatLngBounds(
    southwest: const LatLng(51.4, -0.3),
    northeast: const LatLng(51.6, 0.1),
  );

  /// The markers currently on the map.
  final Map<MarkerId, Marker> markers = <MarkerId, Marker>{};

  /// Every camera animation requested.
  final List<CameraUpdate> animations = <CameraUpdate>[];

  /// The configuration the widget was last built with.
  MapWidgetConfiguration? widgetConfiguration;

  final StreamController<int> _idle = StreamController<int>.broadcast();

  /// Simulates the camera settling.
  void sendCameraIdle() => _idle.add(0);

  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required MapWidgetConfiguration widgetConfiguration,
    MapConfiguration mapConfiguration = const MapConfiguration(),
    MapObjects mapObjects = const MapObjects(),
  }) {
    this.widgetConfiguration = widgetConfiguration;
    markers
      ..clear()
      ..addEntries(mapObjects.markers.map((m) => MapEntry(m.markerId, m)));
    return _FakeView(() => onPlatformViewCreated(creationId));
  }

  @override
  Future<void> init(int mapId) async {}

  @override
  Future<LatLngBounds> getVisibleRegion({required int mapId}) async => region;

  @override
  Future<double> getZoomLevel({required int mapId}) async => 11;

  @override
  Future<void> updateMarkers(
    MarkerUpdates markerUpdates, {
    required int mapId,
  }) async {
    for (final id in markerUpdates.markerIdsToRemove) {
      markers.remove(id);
    }
    for (final marker in <Marker>{
      ...markerUpdates.markersToAdd,
      ...markerUpdates.markersToChange,
    }) {
      markers[marker.markerId] = marker;
    }
  }

  @override
  Future<void> updateMapConfiguration(
    MapConfiguration configuration, {
    required int mapId,
  }) async {}

  @override
  Future<void> updatePolygons(PolygonUpdates u, {required int mapId}) async {}

  @override
  Future<void> updatePolylines(PolylineUpdates u, {required int mapId}) async {}

  @override
  Future<void> updateCircles(CircleUpdates u, {required int mapId}) async {}

  @override
  Future<void> updateHeatmaps(HeatmapUpdates u, {required int mapId}) async {}

  @override
  Future<void> updateTileOverlays({
    required Set<TileOverlay> newTileOverlays,
    required int mapId,
  }) async {}

  @override
  Future<void> updateClusterManagers(
    ClusterManagerUpdates u, {
    required int mapId,
  }) async {}

  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates u, {
    required int mapId,
  }) async {}

  @override
  Future<void> animateCamera(CameraUpdate u, {required int mapId}) async {
    animations.add(u);
  }

  @override
  Future<void> animateCameraWithConfiguration(
    CameraUpdate cameraUpdate,
    CameraUpdateAnimationConfiguration configuration, {
    required int mapId,
  }) async {
    animations.add(cameraUpdate);
  }

  @override
  Stream<CameraMoveStartedEvent> onCameraMoveStarted({required int mapId}) =>
      const Stream<CameraMoveStartedEvent>.empty();

  @override
  Stream<CameraMoveEvent> onCameraMove({required int mapId}) =>
      const Stream<CameraMoveEvent>.empty();

  @override
  Stream<CameraIdleEvent> onCameraIdle({required int mapId}) =>
      _idle.stream.map((_) => CameraIdleEvent(mapId));

  @override
  Stream<MarkerTapEvent> onMarkerTap({required int mapId}) =>
      const Stream<MarkerTapEvent>.empty();

  @override
  Stream<InfoWindowTapEvent> onInfoWindowTap({required int mapId}) =>
      const Stream<InfoWindowTapEvent>.empty();

  @override
  Stream<MarkerDragStartEvent> onMarkerDragStart({required int mapId}) =>
      const Stream<MarkerDragStartEvent>.empty();

  @override
  Stream<MarkerDragEvent> onMarkerDrag({required int mapId}) =>
      const Stream<MarkerDragEvent>.empty();

  @override
  Stream<MarkerDragEndEvent> onMarkerDragEnd({required int mapId}) =>
      const Stream<MarkerDragEndEvent>.empty();

  @override
  Stream<PolylineTapEvent> onPolylineTap({required int mapId}) =>
      const Stream<PolylineTapEvent>.empty();

  @override
  Stream<PolygonTapEvent> onPolygonTap({required int mapId}) =>
      const Stream<PolygonTapEvent>.empty();

  @override
  Stream<CircleTapEvent> onCircleTap({required int mapId}) =>
      const Stream<CircleTapEvent>.empty();

  @override
  Stream<MapTapEvent> onTap({required int mapId}) =>
      const Stream<MapTapEvent>.empty();

  @override
  Stream<MapLongPressEvent> onLongPress({required int mapId}) =>
      const Stream<MapLongPressEvent>.empty();

  @override
  Stream<ClusterTapEvent> onClusterTap({required int mapId}) =>
      const Stream<ClusterTapEvent>.empty();

  @override
  Stream<GroundOverlayTapEvent> onGroundOverlayTap({required int mapId}) =>
      const Stream<GroundOverlayTapEvent>.empty();

  @override
  void dispose({required int mapId}) {}
}

class _FakeView extends StatefulWidget {
  const _FakeView(this.onCreated);

  final VoidCallback onCreated;

  @override
  State<_FakeView> createState() => _FakeViewState();
}

class _FakeViewState extends State<_FakeView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onCreated());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
