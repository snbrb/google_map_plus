/// Decides whether a camera movement is worth reacting to yet.
///
/// ## Why this is needed
///
/// `onCameraMove` fires on every frame of a pan or a pinch — sixty times a
/// second or more. Clustering on each one is wasted effort: the user cannot
/// perceive the intermediate states, and the work competes with the very
/// gesture that triggered it.
///
/// ## Why there is no timer here
///
/// The obvious implementation debounces with a `Timer` and fires on the
/// trailing edge. That is unnecessary, because Google Maps already provides the
/// trailing edge: `onCameraIdle` always fires once movement stops. The only job
/// left is rate-limiting the frames in between.
///
/// So this is a rate limiter, not a debouncer — a comparison against a clock
/// with no scheduling of its own. That makes it trivially testable with a fake
/// clock, and means a controller cannot leak a pending timer when it is
/// disposed mid-gesture.
final class CameraChangeThrottle {
  /// Creates a throttle allowing one recompute per [minimumInterval].
  ///
  /// [clock] exists so tests can advance time without waiting for it.
  CameraChangeThrottle({
    this.minimumInterval = const Duration(milliseconds: 120),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The shortest gap between two recomputes driven by camera movement.
  ///
  /// Around 120ms keeps panning visibly live — roughly eight updates a second —
  /// without clustering on every frame.
  final Duration minimumInterval;

  final DateTime Function() _clock;
  DateTime? _lastRecompute;

  /// Whether enough time has passed to recompute again.
  bool get isReady {
    final last = _lastRecompute;
    return last == null || _clock().difference(last) >= minimumInterval;
  }

  /// Records that a recompute just happened, starting the interval again.
  void recordRecompute() => _lastRecompute = _clock();

  /// Forgets the last recompute, so the next movement is acted on immediately.
  ///
  /// Called when the camera settles, so a fresh gesture is never held back by
  /// the tail of the previous one.
  void reset() => _lastRecompute = null;
}
