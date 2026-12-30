import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/clustering/clustering_configuration.dart';
import '../../core/clustering/clustering_engine.dart';
import '../../core/clustering/grid_clustering_engine.dart';
import '../../core/clustering/marker_budget_policy.dart';
import '../../core/dataset/cluster_dataset.dart';
import '../../core/dataset/spatial_index_selector.dart';
import '../../core/dataset/spatial_point_index.dart';
import '../../core/diffing/cluster_diff_calculator.dart';
import '../../core/models/cluster_point.dart';
import '../../core/models/clustering_result.dart';
import '../../core/models/geo_coordinate.dart';
import '../../core/models/geo_viewport.dart';
import '../rendering/cluster_marker_builder.dart';
import 'camera_change_throttle.dart';

/// Supplies the map's current viewport, asynchronously.
///
/// Returning null means the viewport is not knowable yet — the map has not
/// finished laying out, or the controller has been detached.
typedef ViewportResolver = Future<GeoViewport?> Function();

/// Drives clustering from camera movement and publishes the markers to draw.
///
/// This is the orchestrator: it owns the dataset, the spatial index, the
/// engine, the budget policy, the diff and the marker builder, and it decides
/// *when* any of them run.
///
/// It is a [ChangeNotifier], so a widget can listen and rebuild. It does not
/// require the bundled widget: attach it to your own `GoogleMap` with
/// [attachMap], [handleCameraMove] and [handleCameraIdle], and read [markers].
///
/// ## The two problems it exists to solve
///
/// **Camera events are a firehose.** `onCameraMove` fires every frame of a
/// gesture. Movement is rate-limited to one recompute per throttle interval,
/// and `onCameraIdle` then triggers one final, authoritative pass. A camera
/// that has not actually moved does no work at all.
///
/// **Resolving the viewport is asynchronous.** `getVisibleRegion` returns a
/// future, so two camera events can be in flight at once and the *older* one
/// can resolve last — publishing stale markers over fresh ones. Every pass
/// carries a sequence number and abandons itself if a newer pass has started
/// since.
final class MapClusterController<T> extends ChangeNotifier {
  /// Creates a controller.
  ///
  /// Everything is injectable so the pipeline can be substituted piece by
  /// piece, but the defaults are the intended configuration.
  MapClusterController({
    List<ClusterPoint<T>> points = const [],
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
    ClusteringEngine engine = const GridClusteringEngine(),
    MarkerBudgetPolicy budgetPolicy = const AdaptiveRadiusBudgetPolicy(),
    SpatialIndexSelector indexSelector = const SpatialIndexSelector(),
    ClusterDiffCalculator diffCalculator = const ClusterDiffCalculator(),
    ClusterMarkerBuilder<T>? markerBuilder,
    CameraChangeThrottle? throttle,
    double devicePixelRatio = 1,
  }) : _configuration = configuration,
       _engine = engine,
       _budgetPolicy = budgetPolicy,
       _indexSelector = indexSelector,
       _diffCalculator = diffCalculator,
       _markerBuilder = markerBuilder ?? DefaultClusterMarkerBuilder<T>(),
       _throttle = throttle ?? CameraChangeThrottle(),
       _devicePixelRatio = devicePixelRatio {
    _adoptPoints(points);
  }

  final ClusteringEngine _engine;
  final MarkerBudgetPolicy _budgetPolicy;
  final SpatialIndexSelector _indexSelector;
  final ClusterDiffCalculator _diffCalculator;
  final ClusterMarkerBuilder<T> _markerBuilder;
  final CameraChangeThrottle _throttle;

  ClusteringConfiguration _configuration;
  double _devicePixelRatio;

  late ClusterDataset<T> _dataset;
  late SpatialPointIndex _index;

  ViewportResolver? _viewportResolver;
  GoogleMapController? _mapController;

  Set<Marker> _markers = const <Marker>{};
  ClusteringResult<T>? _latestResult;
  GeoViewport? _lastViewport;

  /// Bumped on every pass, so a pass that resolves late can tell it is stale.
  int _sequence = 0;
  bool _isDisposed = false;

  /// Set when the dataset or configuration changed, so the next pass rebuilds
  /// every marker rather than reusing markers describing the old data.
  bool _mustRebuildEverything = true;

  /// The markers to give to `GoogleMap`.
  Set<Marker> get markers => _markers;

  /// The most recent clustering result, or null before the first pass.
  ClusteringResult<T>? get latestResult => _latestResult;

  /// The configuration in force.
  ClusteringConfiguration get configuration => _configuration;

  /// How many points the dataset holds.
  int get pointCount => _dataset.length;

  /// The device pixel ratio icons are drawn at.
  double get devicePixelRatio => _devicePixelRatio;

  /// Replaces the dataset.
  ///
  /// Projects and indexes the points, which is the one operation in the
  /// pipeline that scales with the *total* dataset size. Call it when the data
  /// changes, not when the camera does.
  void setPoints(List<ClusterPoint<T>> points) {
    _adoptPoints(points);
    unawaited(refresh());
  }

  /// Replaces the clustering configuration and recomputes.
  void updateConfiguration(ClusteringConfiguration configuration) {
    if (configuration == _configuration) {
      return;
    }
    _configuration = configuration;
    _mustRebuildEverything = true;
    unawaited(refresh());
  }

  /// Redraws every marker, for when the marker builder's appearance changed.
  Future<void> rebuildMarkers() {
    _mustRebuildEverything = true;
    return refresh();
  }

  /// Updates the pixel density icons are drawn at.
  void updateDevicePixelRatio(double devicePixelRatio) {
    if (devicePixelRatio == _devicePixelRatio) {
      return;
    }
    _devicePixelRatio = devicePixelRatio;
    _mustRebuildEverything = true;
    unawaited(refresh());
  }

  /// Supplies the viewport directly, instead of reading it from a map.
  ///
  /// This is the primitive [attachMap] is built on. Tests and non-Google
  /// renderers use it to drive the controller without a map at all.
  void attachViewportSource(ViewportResolver resolver) {
    _viewportResolver = resolver;
  }

  /// Connects the controller to a live map.
  ///
  /// [initialZoom] seeds the zoom until the first camera movement reports one,
  /// avoiding an extra platform call on the very first pass.
  void attachMap(GoogleMapController mapController, {double? initialZoom}) {
    _mapController = mapController;
    if (initialZoom != null) {
      _lastKnownZoom = initialZoom;
    }
    attachViewportSource(_resolveViewportFromMap);
  }

  /// Disconnects from the map, so no further passes read from it.
  void detachMap() {
    _layoutRetry?.cancel();
    _sequence++;
    _mapController = null;
    _viewportResolver = null;
  }

  double? _lastKnownZoom;

  /// The map reports an empty region until it has been laid out, and may send
  /// no camera event afterwards, so the pass is retried a few times.
  Timer? _layoutRetry;
  int _layoutRetries = 0;
  static const int _maximumLayoutRetries = 20;

  /// Handles a camera movement, subject to the throttle.
  ///
  /// Safe to wire straight to `GoogleMap.onCameraMove`; the rate limiting is
  /// this method's responsibility, not the caller's.
  void handleCameraMove(CameraPosition position) {
    _lastKnownZoom = position.zoom;
    if (!_throttle.isReady) {
      return;
    }
    _throttle.recordRecompute();
    unawaited(_recompute());
  }

  /// Handles the camera settling, and always recomputes.
  ///
  /// This is the authoritative pass: whatever the throttle skipped during the
  /// gesture, the final state is guaranteed to be clustered correctly.
  Future<void> handleCameraIdle() {
    _throttle.reset();
    return _recompute();
  }

  /// Recomputes now, ignoring both the throttle and the unchanged-camera check.
  Future<void> refresh() {
    _lastViewport = null;
    return _recompute();
  }

  void _adoptPoints(List<ClusterPoint<T>> points) {
    _dataset = ClusterDataset<T>.fromPoints(points);
    _index = _indexSelector.select(_dataset);
    // Markers describing the old dataset must not be reused: their tap
    // callbacks close over points that no longer exist.
    _mustRebuildEverything = true;
    _lastViewport = null;
  }

  Future<GeoViewport?> _resolveViewportFromMap() async {
    final mapController = _mapController;
    if (mapController == null) {
      return null;
    }
    final region = await mapController.getVisibleRegion();
    if (region.southwest == region.northeast) {
      _scheduleLayoutRetry();
      return null;
    }
    _layoutRetries = 0;
    final zoom = _lastKnownZoom ?? await mapController.getZoomLevel();
    return GeoViewport(
      southWest: GeoCoordinate(
        region.southwest.latitude,
        region.southwest.longitude,
      ),
      northEast: GeoCoordinate(
        region.northeast.latitude,
        region.northeast.longitude,
      ),
      zoom: zoom,
    );
  }

  void _scheduleLayoutRetry() {
    if (_isDisposed || _layoutRetries >= _maximumLayoutRetries) {
      return;
    }
    _layoutRetries++;
    _layoutRetry?.cancel();
    _layoutRetry = Timer(const Duration(milliseconds: 100), () {
      unawaited(_recompute());
    });
  }

  Future<void> _recompute() async {
    final resolver = _viewportResolver;
    if (resolver == null || _isDisposed) {
      return;
    }

    final sequence = ++_sequence;

    final GeoViewport? viewport;
    try {
      viewport = await resolver();
    } on Object catch (error, stack) {
      // A map torn down mid-request is expected; anything else is reported.
      if (!_isDisposed && sequence == _sequence) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'google_map_plus',
            context: ErrorDescription('while reading the visible region'),
          ),
        );
      }
      return;
    }
    // Two guards, not one. The controller may have been disposed while the
    // viewport was resolving, and a newer pass may have started — publishing
    // either way would put stale markers on the map.
    if (_isDisposed || sequence != _sequence || viewport == null) {
      return;
    }

    if (!_mustRebuildEverything && viewport == _lastViewport) {
      // A camera event that did not actually move the camera. Ignoring it here
      // is what makes a settled map cost nothing at all.
      return;
    }

    final result = _budgetPolicy.apply<T>(
      engine: _engine,
      dataset: _dataset,
      index: _index,
      viewport: viewport,
      configuration: _configuration,
    );

    final diff = _diffCalculator.calculateDifference<T>(
      current: result,
      previous: _mustRebuildEverything ? null : _latestResult,
    );

    final markers = await _markerBuilder.applyDiff(
      diff,
      previousMarkers: _mustRebuildEverything ? const <Marker>{} : _markers,
      devicePixelRatio: _devicePixelRatio,
    );

    if (_isDisposed || sequence != _sequence) {
      return;
    }

    _markers = markers;
    _latestResult = result;
    _lastViewport = viewport;
    _mustRebuildEverything = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    // Invalidates every pass currently in flight, so none of them notifies
    // after this point.
    _sequence++;
    _layoutRetry?.cancel();
    _viewportResolver = null;
    _mapController = null;
    super.dispose();
  }
}
