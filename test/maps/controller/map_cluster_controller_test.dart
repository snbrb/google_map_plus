import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../support/point_generator.dart';

/// A viewport source under the test's control.
///
/// Standing in for `getVisibleRegion`, which is asynchronous and can therefore
/// resolve out of order — the failure this controller exists to prevent.
final class _FakeViewportSource {
  GeoViewport? viewport;
  var resolveCount = 0;

  /// When true, calls hang until released, so two passes can be in flight at
  /// once and made to finish in the wrong order.
  bool holdRequests = false;
  final List<({Completer<GeoViewport?> completer, GeoViewport? value})>
      pending = <({Completer<GeoViewport?> completer, GeoViewport? value})>[];

  Future<GeoViewport?> resolve() {
    resolveCount++;
    if (!holdRequests) {
      return Future<GeoViewport?>.value(viewport);
    }
    final completer = Completer<GeoViewport?>();
    pending.add((completer: completer, value: viewport));
    return completer.future;
  }

  /// Completes the queued calls in the order given, by index.
  void completeInOrder(List<int> order) {
    for (final index in order) {
      pending[index].completer.complete(pending[index].value);
    }
    pending.clear();
  }
}

/// How many of [current] are the *same objects* as in [previous].
///
/// [Marker] overrides `==` by value, so `Set.contains` cannot tell a reused
/// object from a freshly built identical one — which is precisely the
/// distinction these tests are about. Identity has to be compared explicitly.
int countReusedObjects(Set<Marker> previous, Set<Marker> current) {
  final previousById = <String, Marker>{
    for (final marker in previous) marker.markerId.value: marker,
  };
  return current
      .where((marker) => identical(marker, previousById[marker.markerId.value]))
      .length;
}

GeoViewport viewportAround(
  double latitude,
  double longitude, {
  double span = 0.4,
  double zoom = 12,
}) =>
    GeoViewport(
      southWest: GeoCoordinate(latitude - span, longitude - span),
      northEast: GeoCoordinate(latitude + span, longitude + span),
      zoom: zoom,
    );

CameraPosition cameraAt(double zoom) => CameraPosition(
      target: const LatLng(51.5074, -0.1278),
      zoom: zoom,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeViewportSource source;
  late DateTime now;

  MapClusterController<int> makeController({
    int pointCount = 4000,
    Duration throttleInterval = const Duration(milliseconds: 120),
    ClusteringConfiguration configuration = const ClusteringConfiguration(),
  }) {
    final controller = MapClusterController<int>(
      points: generatePoints(count: pointCount),
      configuration: configuration,
      throttle: CameraChangeThrottle(
        minimumInterval: throttleInterval,
        clock: () => now,
      ),
      devicePixelRatio: 2,
    )..attachViewportSource(source.resolve);
    return controller;
  }

  setUp(() {
    now = DateTime(2026);
    source = _FakeViewportSource()..viewport = viewportAround(51.5074, -0.1278);
  });

  group('first pass', () {
    test('produces markers and a result', () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      expect(controller.markers, isEmpty);
      expect(controller.latestResult, isNull);

      await controller.handleCameraIdle();

      expect(controller.markers, isNotEmpty);
      expect(controller.latestResult, isNotNull);
      expect(controller.latestResult!.markerCount, controller.markers.length);
    });

    test('notifies listeners once', () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);

      await controller.handleCameraIdle();

      expect(notifications, 1);
    });

    test('does nothing without a viewport source', () async {
      final controller = MapClusterController<int>(
        points: generatePoints(count: 100),
      );
      addTearDown(controller.dispose);

      await controller.handleCameraIdle();

      expect(controller.markers, isEmpty);
      expect(controller.latestResult, isNull);
    });

    test('tolerates a source that cannot yet say where the map is', () async {
      source.viewport = null;
      final controller = makeController();
      addTearDown(controller.dispose);

      await controller.handleCameraIdle();

      expect(controller.markers, isEmpty);
      expect(controller.latestResult, isNull);
    });
  });

  group('a settled camera does no work', () {
    test('an unchanged viewport is ignored', () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      await controller.handleCameraIdle();
      final firstMarkers = controller.markers;
      var notifications = 0;
      controller.addListener(() => notifications++);

      await controller.handleCameraIdle();
      await controller.handleCameraIdle();

      expect(notifications, 0,
          reason: 'nothing changed, so nothing to publish');
      expect(identical(controller.markers, firstMarkers), isTrue);
    });

    test('a moved camera is not ignored', () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      await controller.handleCameraIdle();
      var notifications = 0;
      controller.addListener(() => notifications++);

      source.viewport = viewportAround(51.5074, -0.1278, zoom: 14);
      await controller.handleCameraIdle();

      expect(notifications, 1);
    });
  });

  group('throttling camera movement', () {
    test('a burst of movement recomputes a handful of times, not sixty',
        () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      for (var frame = 0; frame < 60; frame++) {
        // Each frame is a genuinely different viewport, so nothing is skipped
        // for being unchanged — only the throttle limits the work.
        source.viewport = viewportAround(51.5074 + frame * 0.001, -0.1278);
        controller.handleCameraMove(cameraAt(12));
        now = now.add(const Duration(milliseconds: 16));
      }
      await controller.handleCameraIdle();

      // One second of movement at 120ms, plus the idle pass.
      expect(source.resolveCount, lessThanOrEqualTo(10));
      expect(source.resolveCount, greaterThanOrEqualTo(6));
    });

    test('idle always recomputes, whatever the throttle skipped', () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      controller.handleCameraMove(cameraAt(12));
      final afterFirstMove = source.resolveCount;

      // Immediately after, so the throttle would block a movement.
      source.viewport = viewportAround(51.9, -0.5);
      await controller.handleCameraIdle();

      expect(source.resolveCount, afterFirstMove + 1);
      expect(controller.latestResult, isNotNull);
    });
  });

  // getVisibleRegion is asynchronous, so two camera events can be in flight and
  // the older one can finish last. Publishing it would put stale markers on the
  // map and leave them there until the next event.
  group('out-of-order viewport resolution', () {
    test('a pass that resolves late is discarded', () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      source.holdRequests = true;

      source.viewport = viewportAround(51.5074, -0.1278, zoom: 10);
      final firstPass = controller.handleCameraIdle();

      source.viewport = viewportAround(35.6762, 139.6503, zoom: 15);
      final secondPass = controller.handleCameraIdle();

      expect(source.pending, hasLength(2));

      // The newer pass finishes first, then the older one — the exact ordering
      // that a naive implementation gets wrong.
      source.completeInOrder(<int>[1, 0]);
      await Future.wait(<Future<void>>[firstPass, secondPass]);

      expect(
        controller.latestResult!.zoomBand,
        15,
        reason: 'the stale pass overwrote the newer one',
      );
    });

    test('only the newest pass notifies', () async {
      final controller = makeController();
      addTearDown(controller.dispose);
      await controller.handleCameraIdle();

      var notifications = 0;
      controller.addListener(() => notifications++);

      source.holdRequests = true;
      source.viewport = viewportAround(51.6, -0.2, zoom: 11);
      final first = controller.handleCameraIdle();
      source.viewport = viewportAround(51.7, -0.3, zoom: 13);
      final second = controller.handleCameraIdle();

      source.completeInOrder(<int>[1, 0]);
      await Future.wait(<Future<void>>[first, second]);

      expect(notifications, 1);
    });
  });

  group('data and configuration changes', () {
    test('setPoints reclusters against the new data', () async {
      final controller = makeController(pointCount: 2000);
      addTearDown(controller.dispose);
      await controller.handleCameraIdle();
      final before = controller.latestResult!.totalPointCount;

      controller.setPoints(generatePoints(count: 9000, seed: 7));
      await controller.handleCameraIdle();

      expect(before, 2000);
      expect(controller.latestResult!.totalPointCount, 9000);
      expect(controller.pointCount, 9000);
    });

    // Reused markers carry tap callbacks closing over the previous dataset. If
    // the data changed underneath them, that is a stale reference.
    test('no marker survives a dataset change', () async {
      final controller = makeController(pointCount: 4000);
      addTearDown(controller.dispose);
      await controller.handleCameraIdle();
      final before = controller.markers;

      // A different seed, so the data genuinely differs. Reusing the same one
      // would produce value-identical markers and prove nothing.
      controller.setPoints(generatePoints(count: 4000, seed: 99));
      await controller.handleCameraIdle();

      expect(
        countReusedObjects(before, controller.markers),
        0,
        reason: 'markers built against the old dataset were reused, and their '
            'tap callbacks still close over points that no longer exist',
      );
    });

    test('updateConfiguration reclusters', () async {
      final controller = makeController();
      addTearDown(controller.dispose);
      await controller.handleCameraIdle();
      final before = controller.latestResult!.markerCount;

      controller.updateConfiguration(
        const ClusteringConfiguration(clusterRadiusPixels: 400),
      );
      await controller.handleCameraIdle();

      expect(controller.latestResult!.markerCount, lessThan(before));
    });

    test('an identical configuration changes nothing', () async {
      final controller = makeController();
      addTearDown(controller.dispose);
      await controller.handleCameraIdle();

      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.updateConfiguration(const ClusteringConfiguration());
      await controller.handleCameraIdle();

      expect(notifications, 0);
    });

    test('a marker budget is honoured end to end', () async {
      final controller = makeController(
        pointCount: 20000,
        configuration: const ClusteringConfiguration(maximumMarkerCount: 40),
      );
      addTearDown(controller.dispose);

      source.viewport = viewportAround(51.5074, -0.1278, span: 1, zoom: 13);
      await controller.handleCameraIdle();

      expect(controller.markers.length, lessThanOrEqualTo(40));
    });
  });

  group('marker reuse across camera changes', () {
    test('panning hands back the very same marker objects', () async {
      final controller = makeController();
      addTearDown(controller.dispose);

      await controller.handleCameraIdle();
      final before = controller.markers;

      source.viewport = viewportAround(51.5104, -0.1248);
      await controller.handleCameraIdle();

      expect(
        countReusedObjects(before, controller.markers),
        controller.markers.length,
        reason: 'panning rebuilt markers it could have handed straight back',
      );
    });
  });

  group('disposal', () {
    test('a pass resolving after dispose does not notify', () async {
      final controller = makeController();
      var notifications = 0;
      controller.addListener(() => notifications++);

      source.holdRequests = true;
      final pass = controller.handleCameraIdle();

      controller.dispose();
      source.completeInOrder(<int>[0]);
      await pass;

      expect(notifications, 0);
    });

    test('camera events after dispose are harmless', () async {
      final controller = makeController();
      controller.dispose();

      controller.handleCameraMove(cameraAt(12));
      await controller.handleCameraIdle();

      expect(controller.markers, isEmpty);
    });
  });
}
