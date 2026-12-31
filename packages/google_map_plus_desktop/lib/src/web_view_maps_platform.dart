import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show PlatformViewCreatedCallback;
import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'map_messages.dart';
import 'map_page.dart';

const String _origin = 'http://localhost/';

/// `google_maps_flutter`, drawn by the Maps JavaScript API in a web view.
class WebViewGoogleMapsPlatform extends GoogleMapsFlutterPlatform {
  /// Creates the platform. [apiKey] needs the Maps JavaScript API enabled.
  WebViewGoogleMapsPlatform({required this.apiKey});

  /// The key the page loads the Maps script with.
  final String apiKey;

  final Map<int, _WebMap> _maps = <int, _WebMap>{};
  final StreamController<MapEvent<Object?>> _events =
      StreamController<MapEvent<Object?>>.broadcast();

  _WebMap _map(int mapId) => _maps.putIfAbsent(mapId, _WebMap.new);

  @override
  Future<void> init(int mapId) => Future<void>.value();

  @override
  void dispose({required int mapId}) => _maps.remove(mapId);

  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required MapWidgetConfiguration widgetConfiguration,
    MapConfiguration mapConfiguration = const MapConfiguration(),
    MapObjects mapObjects = const MapObjects(),
  }) {
    return _WebMapView(
      key: ValueKey<int>(creationId),
      create: () {
        final camera = widgetConfiguration.initialCameraPosition;
        final options = <String, Object?>{
          'center': encodeLatLng(camera.target),
          'zoom': camera.zoom,
          'disableDefaultUI': true,
          'zoomControl': true,
          ..._options(mapConfiguration),
        };
        final map = _map(creationId);
        final controller = WebViewController();
        map.controller = controller;
        unawaited(
          _load(controller, creationId, jsonEncode(options)).then((_) async {
            await map.ready.future;
            await updateMarkers(
              MarkerUpdates.from(const <Marker>{}, mapObjects.markers),
              mapId: creationId,
            );
            await updatePolylines(
              PolylineUpdates.from(const <Polyline>{}, mapObjects.polylines),
              mapId: creationId,
            );
            await updatePolygons(
              PolygonUpdates.from(const <Polygon>{}, mapObjects.polygons),
              mapId: creationId,
            );
            await updateCircles(
              CircleUpdates.from(const <Circle>{}, mapObjects.circles),
              mapId: creationId,
            );
            onPlatformViewCreated(creationId);
          }),
        );
        return controller;
      },
    );
  }

  Future<void> _load(
    WebViewController controller,
    int mapId,
    String options,
  ) async {
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      // Keep the map's own links from replacing the map.
      NavigationDelegate(
        onNavigationRequest: (request) =>
            !request.isMainFrame ||
                request.url.startsWith(_origin) ||
                request.url.startsWith('about:')
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
      ),
    );
    await controller.addJavaScriptChannel(
      'GoogleMapPlus',
      onMessageReceived: (message) => _receive(mapId, message.message),
    );
    await controller.loadHtmlString(
      mapPage(apiKey: apiKey, options: options),
      baseUrl: _origin,
    );
  }

  void _receive(int mapId, String message) {
    final data = jsonDecode(message) as Map<String, dynamic>;
    LatLng position() => LatLng(
      (data['lat'] as num).toDouble(),
      (data['lng'] as num).toDouble(),
    );
    final id = data['id'] as String? ?? '';
    final MapEvent<Object?>? event = switch (data['type']) {
      'moveStarted' => CameraMoveStartedEvent(mapId),
      'move' => CameraMoveEvent(
        mapId,
        CameraPosition(
          target: position(),
          zoom: (data['zoom'] as num).toDouble(),
        ),
      ),
      'idle' => CameraIdleEvent(mapId),
      'tap' => MapTapEvent(mapId, position()),
      'longPress' => MapLongPressEvent(mapId, position()),
      'markerTap' => MarkerTapEvent(mapId, MarkerId(id)),
      'dragStart' => MarkerDragStartEvent(mapId, position(), MarkerId(id)),
      'drag' => MarkerDragEvent(mapId, position(), MarkerId(id)),
      'dragEnd' => MarkerDragEndEvent(mapId, position(), MarkerId(id)),
      'polylineTap' => PolylineTapEvent(mapId, PolylineId(id)),
      'polygonTap' => PolygonTapEvent(mapId, PolygonId(id)),
      'circleTap' => CircleTapEvent(mapId, CircleId(id)),
      'infoTap' => InfoWindowTapEvent(mapId, MarkerId(id)),
      'poiTap' => PointOfInterestTapEvent(mapId, PointOfInterestId(id)),
      _ => null,
    };
    if (event != null) {
      _events.add(event);
    } else if (data['type'] == 'ready') {
      final ready = _map(mapId).ready;
      if (!ready.isCompleted) {
        ready.complete();
      }
    } else if (data['type'] == 'error') {
      debugPrint('google_map_plus_desktop: ${data['message']}');
    }
  }

  Stream<E> _on<E extends MapEvent<Object?>>(int mapId) =>
      _events.stream.where((e) => e.mapId == mapId && e is E).cast<E>();

  @override
  Stream<CameraMoveStartedEvent> onCameraMoveStarted({required int mapId}) =>
      _on(mapId);
  @override
  Stream<CameraMoveEvent> onCameraMove({required int mapId}) => _on(mapId);
  @override
  Stream<CameraIdleEvent> onCameraIdle({required int mapId}) => _on(mapId);
  @override
  Stream<MarkerTapEvent> onMarkerTap({required int mapId}) => _on(mapId);
  @override
  Stream<InfoWindowTapEvent> onInfoWindowTap({required int mapId}) =>
      _on(mapId);
  @override
  Stream<MapTapEvent> onTap({required int mapId}) => _on(mapId);
  @override
  Stream<PointOfInterestTapEvent> onPointOfInterestTap({required int mapId}) =>
      _on(mapId);
  @override
  Stream<MarkerDragStartEvent> onMarkerDragStart({required int mapId}) =>
      _on(mapId);
  @override
  Stream<MarkerDragEvent> onMarkerDrag({required int mapId}) => _on(mapId);
  @override
  Stream<MarkerDragEndEvent> onMarkerDragEnd({required int mapId}) =>
      _on(mapId);
  @override
  Stream<PolylineTapEvent> onPolylineTap({required int mapId}) => _on(mapId);
  @override
  Stream<PolygonTapEvent> onPolygonTap({required int mapId}) => _on(mapId);
  @override
  Stream<CircleTapEvent> onCircleTap({required int mapId}) => _on(mapId);
  @override
  Stream<MapLongPressEvent> onLongPress({required int mapId}) => _on(mapId);
  @override
  Stream<ClusterTapEvent> onClusterTap({required int mapId}) => _on(mapId);
  @override
  Stream<GroundOverlayTapEvent> onGroundOverlayTap({required int mapId}) =>
      _on(mapId);

  @override
  Future<void> updateMarkers(
    MarkerUpdates markerUpdates, {
    required int mapId,
  }) {
    final map = _map(mapId);
    final update = map.markers.encode(markerUpdates);
    return map.run('gm.markers(${jsonEncode(update)})');
  }

  @override
  Future<void> updatePolylines(
    PolylineUpdates polylineUpdates, {
    required int mapId,
  }) => _shapes(
    mapId,
    'polyline',
    <Map<String, Object?>>[
      for (final shape in <Polyline>{
        ...polylineUpdates.polylinesToAdd,
        ...polylineUpdates.polylinesToChange,
      })
        encodePolyline(shape),
    ],
    [for (final id in polylineUpdates.polylineIdsToRemove) id.value],
  );

  @override
  Future<void> updatePolygons(
    PolygonUpdates polygonUpdates, {
    required int mapId,
  }) => _shapes(
    mapId,
    'polygon',
    <Map<String, Object?>>[
      for (final shape in <Polygon>{
        ...polygonUpdates.polygonsToAdd,
        ...polygonUpdates.polygonsToChange,
      })
        encodePolygon(shape),
    ],
    [for (final id in polygonUpdates.polygonIdsToRemove) id.value],
  );

  @override
  Future<void> updateCircles(
    CircleUpdates circleUpdates, {
    required int mapId,
  }) => _shapes(
    mapId,
    'circle',
    <Map<String, Object?>>[
      for (final shape in <Circle>{
        ...circleUpdates.circlesToAdd,
        ...circleUpdates.circlesToChange,
      })
        encodeCircle(shape),
    ],
    [for (final id in circleUpdates.circleIdsToRemove) id.value],
  );

  Future<void> _shapes(
    int mapId,
    String kind,
    List<Map<String, Object?>> set,
    List<String> remove,
  ) {
    final update = <String, Object?>{'set': set, 'remove': remove};
    return _map(mapId).run('gm.shapes("$kind", ${jsonEncode(update)})');
  }

  @override
  Future<void> updateMapConfiguration(
    MapConfiguration configuration, {
    required int mapId,
  }) => _map(mapId).run('gm.options(${jsonEncode(_options(configuration))})');

  @override
  Future<void> setMapStyle(String? mapStyle, {required int mapId}) =>
      updateMapConfiguration(
        MapConfiguration(style: mapStyle ?? ''),
        mapId: mapId,
      );

  @override
  Future<String?> getStyleError({required int mapId}) async => null;

  @override
  Future<void> updateHeatmaps(
    HeatmapUpdates heatmapUpdates, {
    required int mapId,
  }) async {}
  @override
  Future<void> updateTileOverlays({
    required Set<TileOverlay> newTileOverlays,
    required int mapId,
  }) async {}
  @override
  Future<void> updateClusterManagers(
    ClusterManagerUpdates clusterManagerUpdates, {
    required int mapId,
  }) async {}
  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates groundOverlayUpdates, {
    required int mapId,
  }) async {}

  @override
  Future<void> moveCamera(CameraUpdate cameraUpdate, {required int mapId}) =>
      _map(mapId).run('gm.move(${jsonEncode(cameraUpdate.toJson())})');

  @override
  Future<void> animateCamera(CameraUpdate cameraUpdate, {required int mapId}) =>
      moveCamera(cameraUpdate, mapId: mapId);

  @override
  Future<double> getZoomLevel({required int mapId}) async {
    final zoom = await _map(mapId).ask('map.getZoom()');
    return (zoom as num).toDouble();
  }

  @override
  Future<LatLngBounds> getVisibleRegion({required int mapId}) async {
    final answer = await _map(mapId).ask('gm.bounds()');
    final bounds = jsonDecode(answer as String) as Map<String, dynamic>;
    LatLng corner(String name) {
      final point = bounds[name] as Map<String, dynamic>;
      return LatLng(
        (point['lat'] as num).toDouble(),
        (point['lng'] as num).toDouble(),
      );
    }

    return LatLngBounds(southwest: corner('sw'), northeast: corner('ne'));
  }

  @override
  Future<void> showMarkerInfoWindow(MarkerId markerId, {required int mapId}) =>
      _map(mapId).run('gm.showInfo(${jsonEncode(markerId.value)})');

  @override
  Future<void> hideMarkerInfoWindow(MarkerId markerId, {required int mapId}) =>
      _map(mapId).run('gm.hideInfo(${jsonEncode(markerId.value)})');

  @override
  Future<bool> isMarkerInfoWindowShown(
    MarkerId markerId, {
    required int mapId,
  }) async {
    final shown = await _map(
      mapId,
    ).ask('gm.isInfoShown(${jsonEncode(markerId.value)})');
    return shown == true || shown == 1;
  }

  static Map<String, Object?> _options(MapConfiguration configuration) {
    final style = configuration.style;
    final zoom = configuration.minMaxZoomPreference;
    final type = configuration.mapType;
    return <String, Object?>{
      if (type != null)
        'mapTypeId': type == MapType.normal || type == MapType.none
            ? 'roadmap'
            : type.name,
      if (zoom != null) 'minZoom': zoom.minZoom,
      if (zoom != null) 'maxZoom': zoom.maxZoom,
      if (configuration.zoomControlsEnabled != null)
        'zoomControl': configuration.zoomControlsEnabled,
      if (configuration.scrollGesturesEnabled != null)
        'draggable': configuration.scrollGesturesEnabled,
      if (configuration.zoomGesturesEnabled != null)
        'scrollwheel': configuration.zoomGesturesEnabled,
      if (style != null) 'styles': style.isEmpty ? null : jsonDecode(style),
    };
  }
}

class _WebMap {
  final Completer<void> ready = Completer<void>();
  final MarkerEncoder markers = MarkerEncoder();
  WebViewController? controller;

  Future<void> run(String script) async {
    await ready.future;
    await controller!.runJavaScript(script);
  }

  Future<Object> ask(String script) async {
    await ready.future;
    return controller!.runJavaScriptReturningResult(script);
  }
}

class _WebMapView extends StatefulWidget {
  const _WebMapView({super.key, required this.create});

  final WebViewController Function() create;

  @override
  State<_WebMapView> createState() => _WebMapViewState();
}

class _WebMapViewState extends State<_WebMapView> {
  late final WebViewController _controller = widget.create();

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);
}
