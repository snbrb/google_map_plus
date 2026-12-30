import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus.dart';

/// A painter that draws nothing and counts how often it was asked to.
///
/// The cache exists to avoid drawing, so the only way to test it honestly is to
/// count the drawings. A real painter would hide that behind timings.
final class _CountingPainter implements ClusterIconPainter {
  final List<String> requestedLabels = <String>[];
  final List<Completer<Uint8List>> pending = <Completer<Uint8List>>[];

  /// When true, calls hang until [completeAll], so concurrent requests for the
  /// same icon can be observed while the first is still in flight.
  bool holdRequests = false;

  int get paintCount => requestedLabels.length;

  @override
  Future<Uint8List> paintClusterIcon({
    required String label,
    required ClusterIconTier tier,
    required ClusterIconStyle style,
    required double devicePixelRatio,
  }) {
    requestedLabels.add(label);
    // A one-pixel PNG: BitmapDescriptor.bytes rejects empty byte lists.
    final bytes = Uint8List.fromList(<int>[137, 80, 78, 71, 13, 10, 26, 10]);
    if (!holdRequests) {
      return Future<Uint8List>.value(bytes);
    }
    final completer = Completer<Uint8List>();
    pending.add(completer);
    return completer.future;
  }

  void completeAll() {
    final bytes = Uint8List.fromList(<int>[137, 80, 78, 71, 13, 10, 26, 10]);
    for (final completer in pending) {
      completer.complete(bytes);
    }
    pending.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const style = ClusterIconStyle();
  late _CountingPainter painter;
  late ClusterIconCache cache;

  setUp(() {
    painter = _CountingPainter();
    cache = ClusterIconCache(painter: painter);
  });

  group('caching', () {
    test('draws once, however many times the same icon is asked for', () async {
      for (var request = 0; request < 100; request++) {
        await cache.resolve(pointCount: 42, style: style, devicePixelRatio: 2);
      }

      expect(painter.paintCount, 1);
      expect(cache.hitCount, 99);
      expect(cache.missCount, 1);
    });

    test('draws once per distinct icon', () async {
      for (final count in <int>[1, 5, 42, 42, 5, 900, 1]) {
        await cache.resolve(
          pointCount: count,
          style: style,
          devicePixelRatio: 2,
        );
      }

      expect(painter.paintCount, 4);
      expect(cache.length, 4);
    });

    test('device pixel ratio is part of the identity', () async {
      await cache.resolve(pointCount: 7, style: style, devicePixelRatio: 1);
      await cache.resolve(pointCount: 7, style: style, devicePixelRatio: 3);

      expect(painter.paintCount, 2);
    });

    test('a different style is a different icon', () async {
      await cache.resolve(pointCount: 7, style: style, devicePixelRatio: 2);
      await cache.resolve(
        pointCount: 7,
        style: const ClusterIconStyle(borderWidth: 9),
        devicePixelRatio: 2,
      );

      expect(painter.paintCount, 2);
    });

    // The reason the rounding formatter exists: counts that look the same share
    // an icon, so a frame of wildly varying clusters still draws almost nothing.
    test(
      'a rounding label formatter collapses many counts onto one icon',
      () async {
        const rounded = ClusterIconStyle(labelFormatter: roundedClusterLabel);
        for (var count = 10; count < 20; count++) {
          await cache.resolve(
            pointCount: count,
            style: rounded,
            devicePixelRatio: 2,
          );
        }

        expect(painter.requestedLabels, <String>['10+']);
        expect(painter.paintCount, 1);
        expect(cache.hitCount, 9);
      },
    );
  });

  group('concurrent requests', () {
    // A frame asks for every icon at once. Caching the finished bytes would let
    // ten markers wanting the same icon all miss, because none has completed
    // yet, and start ten identical drawings.
    test('several requests in flight for one icon draw it only once', () async {
      painter.holdRequests = true;

      final requests = <Future<Object?>>[
        for (var index = 0; index < 10; index++)
          cache.resolve(pointCount: 42, style: style, devicePixelRatio: 2),
      ];

      expect(painter.paintCount, 1);
      painter.completeAll();
      await Future.wait(requests);
      expect(painter.paintCount, 1);
    });
  });

  group('eviction', () {
    test('never exceeds its bound', () async {
      final bounded = ClusterIconCache(painter: painter, maximumEntries: 8);
      for (var count = 1; count <= 50; count++) {
        await bounded.resolve(
          pointCount: count,
          style: style,
          devicePixelRatio: 2,
        );
      }

      expect(bounded.length, 8);
      expect(painter.paintCount, 50);
    });

    test('drops the least recently used, not the oldest inserted', () async {
      final bounded = ClusterIconCache(painter: painter, maximumEntries: 3);

      await bounded.resolve(pointCount: 1, style: style, devicePixelRatio: 1);
      await bounded.resolve(pointCount: 2, style: style, devicePixelRatio: 1);
      await bounded.resolve(pointCount: 3, style: style, devicePixelRatio: 1);

      // Touch 1, so 2 becomes the least recently used.
      await bounded.resolve(pointCount: 1, style: style, devicePixelRatio: 1);
      // Insert 4, which should evict 2.
      await bounded.resolve(pointCount: 4, style: style, devicePixelRatio: 1);

      final paintsBefore = painter.paintCount;
      await bounded.resolve(pointCount: 1, style: style, devicePixelRatio: 1);
      expect(
        painter.paintCount,
        paintsBefore,
        reason: '1 should still be held',
      );

      await bounded.resolve(pointCount: 2, style: style, devicePixelRatio: 1);
      expect(
        painter.paintCount,
        paintsBefore + 1,
        reason: '2 should have been evicted and redrawn',
      );
    });
  });

  group('clear', () {
    test('drops everything and resets the counters', () async {
      await cache.resolve(pointCount: 42, style: style, devicePixelRatio: 2);
      await cache.resolve(pointCount: 42, style: style, devicePixelRatio: 2);
      expect(cache.length, 1);
      expect(cache.hitCount, 1);

      cache.clear();

      expect(cache.length, 0);
      expect(cache.hitCount, 0);
      expect(cache.missCount, 0);

      await cache.resolve(pointCount: 42, style: style, devicePixelRatio: 2);
      expect(painter.paintCount, 2);
    });
  });

  group('failure handling', () {
    test('a failed drawing is not remembered as a result', () async {
      final failing = ClusterIconCache(painter: _FailingPainter());

      await expectLater(
        failing.resolve(pointCount: 1, style: style, devicePixelRatio: 1),
        throwsA(isA<StateError>()),
      );
      // A cached failure would make the failure permanent.
      expect(failing.length, 0);
    });
  });
}

final class _FailingPainter implements ClusterIconPainter {
  @override
  Future<Uint8List> paintClusterIcon({
    required String label,
    required ClusterIconTier tier,
    required ClusterIconStyle style,
    required double devicePixelRatio,
  }) async => throw StateError('drawing failed');
}
