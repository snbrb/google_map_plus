import 'package:flutter/material.dart';
import 'package:google_map_plus/google_map_plus.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'demo_dataset.dart';
import 'frame_time_monitor.dart';
import 'widgets/cluster_contents_sheet.dart';
import 'widgets/clustering_controls.dart';
import 'widgets/metrics_overlay.dart';

/// The dataset sizes the bench can switch between.
const _datasetSizes = <int>[1000, 10000, 20000, 40000, 100000];

/// A map, a set of knobs, and a readout of what the knobs are doing.
class ClusterDemoScreen extends StatefulWidget {
  const ClusterDemoScreen({super.key});

  @override
  State<ClusterDemoScreen> createState() => _ClusterDemoScreenState();
}

class _ClusterDemoScreenState extends State<ClusterDemoScreen> {
  static const _initialCamera = CameraPosition(
    target: LatLng(30, 10),
    zoom: 2,
  );

  late final MapClusterController<Store> _controller;
  late final FrameTimeMonitor _frameTimes;

  GoogleMapController? _mapController;
  int _datasetSize = 10000;
  bool _isLoadingDataset = false;
  bool _areControlsExpanded = false;
  double _currentZoom = _initialCamera.zoom;

  @override
  void initState() {
    super.initState();
    _frameTimes = FrameTimeMonitor();
    _controller = MapClusterController<Store>(
      points: generateStores(count: _datasetSize),
      markerBuilder: DefaultClusterMarkerBuilder<Store>(
        onClusterTap: _showClusterContents,
        onPointTap: _showStore,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _frameTimes.dispose();
    super.dispose();
  }

  Future<void> _changeDatasetSize(int size) async {
    if (size == _datasetSize || _isLoadingDataset) {
      return;
    }
    setState(() {
      _datasetSize = size;
      _isLoadingDataset = true;
    });

    // Yielding first lets the spinner actually appear: generating and
    // projecting 100,000 points is a few milliseconds of solid work, and
    // without this the frame it belongs to never gets painted.
    await Future<void>.delayed(Duration.zero);
    _controller.setPoints(generateStores(count: size));
    _frameTimes.reset();

    if (mounted) {
      setState(() => _isLoadingDataset = false);
    }
  }

  void _showClusterContents(PointClusterEntry<Store> cluster) {
    // The engine hands back the caller's own objects, so the sheet can show
    // real names rather than coordinates. Members are resolved here, on tap —
    // never during clustering.
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => ClusterContentsSheet(
        cluster: cluster,
        onZoomIn: () {
          Navigator.of(context).pop();
          _zoomToCluster(cluster);
        },
      ),
    );
  }

  void _showStore(SinglePointEntry<Store> entry) {
    final store = entry.point.data;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            store == null
                ? entry.point.id
                : '${store.name}, ${store.city} · '
                    '${store.rating.toStringAsFixed(1)}★',
          ),
        ),
      );
  }

  Future<void> _zoomToCluster(PointClusterEntry<Store> cluster) async {
    final mapController = _mapController;
    if (mapController == null) {
      return;
    }
    await mapController.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(cluster.position.latitude, cluster.position.longitude),
        (_currentZoom + 3).clamp(2, 20),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Stack(
          children: <Widget>[
            GoogleMapPlus(
              controller: _controller,
              initialCameraPosition: _initialCamera,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              onMapCreated: (mapController) => _mapController = mapController,
              onCameraMove: (position) {
                // Cheap on purpose: this fires on every frame of a gesture.
                if (position.zoom != _currentZoom) {
                  setState(() => _currentZoom = position.zoom);
                }
              },
            ),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ListenableBuilder(
                    listenable: Listenable.merge(
                      <Listenable>[_controller, _frameTimes],
                    ),
                    builder: (context, _) => MetricsOverlay(
                      result: _controller.latestResult,
                      datasetSize: _datasetSize,
                      markerCount: _controller.markers.length,
                      zoom: _currentZoom,
                      frameTimes: _frameTimes,
                    ),
                  ),
                  const Spacer(),
                  ClusteringControls(
                    isExpanded: _areControlsExpanded,
                    onExpandedChanged: (expanded) =>
                        setState(() => _areControlsExpanded = expanded),
                    datasetSizes: _datasetSizes,
                    selectedDatasetSize: _datasetSize,
                    isLoadingDataset: _isLoadingDataset,
                    onDatasetSizeChanged: _changeDatasetSize,
                    configuration: _controller.configuration,
                    onConfigurationChanged: _controller.updateConfiguration,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
