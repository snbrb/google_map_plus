import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../clustering/clustering_configuration.dart';
import '../clustering/grid_clustering_engine.dart';
import '../clustering/marker_budget_policy.dart';
import '../dataset/cluster_dataset.dart';
import '../dataset/spatial_index_selector.dart';
import '../models/clustering_result.dart';
import '../models/geo_coordinate.dart';
import '../models/geo_viewport.dart';
import '../projection/map_projection.dart';
import '../projection/web_mercator_projection.dart';
import 'cluster_layout.dart';
import 'clustering_runner.dart';

/// Clusters on a background isolate, keeping the UI isolate free.
///
/// ## What actually crosses the boundary
///
/// The naive version sends the dataset with every request and sends results
/// back whole. Both are far more expensive than the clustering they replace.
///
/// Instead:
///
/// * **Coordinates go over once**, as two `Float64List`s wrapped in
///   [TransferableTypedData] — moved rather than copied, so a dataset of any
///   size costs the same to hand over.
/// * **Each request is a viewport and a configuration.** A few dozen bytes.
/// * **Each response is a [ClusterLayout]:** positions, sizes and *indices*.
///   The caller already holds the dataset those indices point into, so the
///   application's own objects never travel at all.
///
/// That last point has a consequence worth stating plainly: **the worker never
/// sees the type `T`**. It works entirely in coordinates and indices, so no
/// constraint is placed on what applications put in their points — no
/// serialisability requirement, no registration, nothing.
///
/// ## When this is worth using
///
/// Usually it is not. At 40,000 points a synchronous pass takes a few hundred
/// microseconds, and the round trip to another isolate costs more than that.
/// See `benchmark/isolate_results.md` for where the crossover actually falls;
/// [SynchronousClusteringRunner] remains the default for good reason.
final class IsolateClusteringRunner<T> implements ClusteringRunner<T> {
  /// Creates a runner. The isolate is not spawned until the first call.
  IsolateClusteringRunner({
    this.projection = const WebMercatorProjection(),
  });

  /// The projection used to rebind results. Must match the worker's, which is
  /// why the worker is told which one to use rather than choosing its own.
  final MapProjection projection;

  Isolate? _isolate;
  SendPort? _requestPort;
  ReceivePort? _responsePort;
  Completer<void>? _startup;

  ClusterDataset<T>? _sharedDataset;
  var _nextRequestId = 0;
  final Map<int, Completer<ClusterLayout>> _pending =
      <int, Completer<ClusterLayout>>{};
  var _isDisposed = false;

  /// Whether the worker isolate is running.
  bool get isRunning => _isolate != null;

  /// Starts the worker isolate without waiting for a first request.
  ///
  /// Worth calling ahead of time: spawning costs a few milliseconds, and paying
  /// it during the first camera movement is exactly when it is most visible.
  Future<void> warmUp() => _ensureStarted();

  @override
  Future<ClusteringResult<T>> run({
    required ClusterDataset<T> dataset,
    required GeoViewport viewport,
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) async {
    if (_isDisposed) {
      throw StateError('This runner has been disposed.');
    }

    await _ensureStarted();
    if (_isDisposed) {
      throw StateError('This runner was disposed while starting.');
    }

    if (!identical(dataset, _sharedDataset)) {
      _shareDataset(dataset);
    }

    final requestId = _nextRequestId++;
    final completer = Completer<ClusterLayout>();
    _pending[requestId] = completer;

    _requestPort!.send(<Object?>[
      _messageCluster,
      requestId,
      viewport.southWest.latitude,
      viewport.southWest.longitude,
      viewport.northEast.latitude,
      viewport.northEast.longitude,
      viewport.zoom,
      ..._encodeConfiguration(configuration),
    ]);

    final layout = await completer.future;
    // Rebound here, on the caller's isolate, against the caller's own dataset.
    return layout.bindTo<T>(dataset, projection);
  }

  void _shareDataset(ClusterDataset<T> dataset) {
    _sharedDataset = dataset;

    // Already-projected map coordinates, not degrees: the dataset has done the
    // trigonometry once and the worker must not repeat it. Copied first because
    // the transfer below moves what it is given, and the dataset's own arrays
    // have to stay usable on this side.
    final mapX = Float64List.fromList(dataset.mapX);
    final mapY = Float64List.fromList(dataset.mapY);

    _requestPort!.send(<Object?>[
      _messageDataset,
      dataset.length,
      TransferableTypedData.fromList(<TypedData>[mapX]),
      TransferableTypedData.fromList(<TypedData>[mapY]),
    ]);
  }

  Future<void> _ensureStarted() {
    final existing = _startup;
    if (existing != null) {
      return existing.future;
    }

    final startup = Completer<void>();
    _startup = startup;

    unawaited(() async {
      final responsePort = ReceivePort();
      _responsePort = responsePort;

      responsePort.listen(_handleMessage);

      _isolate = await Isolate.spawn(
        _clusteringWorkerMain,
        responsePort.sendPort,
        debugName: 'google_map_plus clustering',
        errorsAreFatal: true,
      );
    }());

    return startup.future;
  }

  void _handleMessage(Object? message) {
    if (message is SendPort) {
      // The worker's first message is the port to send requests on.
      _requestPort = message;
      _startup?.complete();
      return;
    }

    if (message is List<Object?> && message.isNotEmpty) {
      final requestId = message[0]! as int;
      final completer = _pending.remove(requestId);
      if (completer == null) {
        // A response to a request abandoned by dispose.
        return;
      }
      if (message[1] == _responseError) {
        completer.completeError(
          StateError('Clustering failed on the worker: ${message[2]}'),
        );
        return;
      }
      completer.complete(_decodeLayout(message));
    }
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;

    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('Runner disposed.'));
      }
    }
    _pending.clear();

    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _responsePort?.close();
    _responsePort = null;
    _requestPort = null;
    _sharedDataset = null;
    _startup = null;
  }
}

// ---------------------------------------------------------------------------
// Wire format
//
// Plain lists of primitives and typed data. Deliberately not a class hierarchy:
// everything crossing the boundary has to be cheap to copy, and a flat list
// makes what is actually being sent obvious at a glance.
// ---------------------------------------------------------------------------

const _messageDataset = 0;
const _messageCluster = 1;
const _responseOk = 0;
const _responseError = 1;

List<Object?> _encodeConfiguration(ClusteringConfiguration configuration) =>
    <Object?>[
      configuration.clusterRadiusPixels,
      configuration.viewportPaddingFraction,
      configuration.zoomQuantizationStep,
      configuration.minimumPointsPerCluster,
      configuration.maximumMarkerCount,
      configuration.clusterPositionStrategy.index,
    ];

ClusteringConfiguration _decodeConfiguration(List<Object?> message, int at) =>
    ClusteringConfiguration(
      clusterRadiusPixels: message[at]! as double,
      viewportPaddingFraction: message[at + 1]! as double,
      zoomQuantizationStep: message[at + 2]! as double,
      minimumPointsPerCluster: message[at + 3]! as int,
      maximumMarkerCount: message[at + 4] as int?,
      clusterPositionStrategy:
          ClusterPositionStrategy.values[message[at + 5]! as int],
    );

ClusterLayout _decodeLayout(List<Object?> message) => ClusterLayout(
      positions: message[2]! as Float64List,
      pointCounts: message[3]! as Int32List,
      cellCoordinates: message[4]! as Int32List,
      memberOffsets: message[5]! as Int32List,
      memberIndices: message[6]! as Int32List,
      zoomBand: message[7]! as double,
      visiblePointCount: message[8]! as int,
      totalPointCount: message[9]! as int,
      appliedRadiusPixels: message[10]! as double,
      wasTruncated: message[11]! as bool,
      computeDuration: Duration(microseconds: message[12]! as int),
    );

/// The worker's entry point.
///
/// Top-level because `Isolate.spawn` cannot start a closure.
void _clusteringWorkerMain(SendPort responsePort) {
  final requestPort = ReceivePort();
  responsePort.send(requestPort.sendPort);

  const engine = GridClusteringEngine();
  const budgetPolicy = AdaptiveRadiusBudgetPolicy();
  const indexSelector = SpatialIndexSelector();

  // The worker's own view of the data. Points carry no payload — it never needs
  // one, because it answers in indices and the caller owns the objects.
  ClusterDataset<void>? dataset;
  var index = indexSelector.select(ClusterDataset<void>.fromPoints(const []));

  requestPort.listen((Object? message) {
    if (message is! List<Object?> || message.isEmpty) {
      return;
    }

    if (message[0] == _messageDataset) {
      // Coordinates only. The worker answers in indices, so it never needs a
      // point object, an id, or a payload — and building hundreds of thousands
      // of them was most of what handing over a dataset used to cost.
      dataset = ClusterDataset.forGeometry<void>(
        mapX: (message[2]! as TransferableTypedData)
            .materialize()
            .asFloat64List(),
        mapY: (message[3]! as TransferableTypedData)
            .materialize()
            .asFloat64List(),
      );
      index = indexSelector.select(dataset!);
      return;
    }

    if (message[0] != _messageCluster) {
      return;
    }

    final requestId = message[1]! as int;
    final currentDataset = dataset;
    if (currentDataset == null) {
      responsePort.send(<Object?>[requestId, _responseError, 'no dataset']);
      return;
    }

    try {
      final viewport = GeoViewport(
        southWest: GeoCoordinate(message[2]! as double, message[3]! as double),
        northEast: GeoCoordinate(message[4]! as double, message[5]! as double),
        zoom: message[6]! as double,
      );

      final result = budgetPolicy.apply<void>(
        engine: engine,
        dataset: currentDataset,
        index: index,
        viewport: viewport,
        configuration: _decodeConfiguration(message, 7),
      );
      final layout = ClusterLayout.fromResult<void>(result);

      responsePort.send(<Object?>[
        requestId,
        _responseOk,
        layout.positions,
        layout.pointCounts,
        layout.cellCoordinates,
        layout.memberOffsets,
        layout.memberIndices,
        layout.zoomBand,
        layout.visiblePointCount,
        layout.totalPointCount,
        layout.appliedRadiusPixels,
        layout.wasTruncated,
        layout.computeDuration.inMicroseconds,
      ]);
    } on Object catch (error) {
      responsePort.send(<Object?>[requestId, _responseError, '$error']);
    }
  });
}
