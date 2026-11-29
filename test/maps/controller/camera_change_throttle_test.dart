import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus.dart';

void main() {
  group('CameraChangeThrottle', () {
    late DateTime now;
    late CameraChangeThrottle throttle;

    setUp(() {
      now = DateTime(2026);
      throttle = CameraChangeThrottle(
        minimumInterval: const Duration(milliseconds: 120),
        clock: () => now,
      );
    });

    void advance(Duration by) => now = now.add(by);

    test('allows the first movement immediately', () {
      expect(throttle.isReady, isTrue);
    });

    test('blocks until the interval has elapsed', () {
      throttle.recordRecompute();

      expect(throttle.isReady, isFalse);
      advance(const Duration(milliseconds: 119));
      expect(throttle.isReady, isFalse);
      advance(const Duration(milliseconds: 1));
      expect(throttle.isReady, isTrue);
    });

    // The scenario this exists for: a gesture firing sixty times a second.
    test('a burst of movement yields a handful of recomputes, not sixty', () {
      var recomputes = 0;
      for (var frame = 0; frame < 60; frame++) {
        if (throttle.isReady) {
          throttle.recordRecompute();
          recomputes++;
        }
        advance(const Duration(milliseconds: 16));
      }

      // One second of 60fps movement at a 120ms interval.
      expect(recomputes, lessThanOrEqualTo(9));
      expect(recomputes, greaterThanOrEqualTo(7));
    });

    test('reset lets the next movement through at once', () {
      throttle.recordRecompute();
      expect(throttle.isReady, isFalse);

      throttle.reset();

      expect(
        throttle.isReady,
        isTrue,
        reason: 'a new gesture should not be held back by the previous one',
      );
    });

    test('a zero interval never blocks', () {
      final unthrottled = CameraChangeThrottle(
        minimumInterval: Duration.zero,
        clock: () => now,
      );
      for (var frame = 0; frame < 10; frame++) {
        expect(unthrottled.isReady, isTrue);
        unthrottled.recordRecompute();
      }
    });
  });
}
