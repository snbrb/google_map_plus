import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Watches how long Flutter actually takes to produce frames.
///
/// Clustering timings say how long the algorithm took. They do not say whether
/// the map felt smooth — that depends on everything else in the frame too, and
/// on the native Maps SDK drawing however many markers it was handed.
///
/// This reads the numbers the engine already reports, so the overlay can show
/// what the user is really getting rather than what the package hopes they are.
final class FrameTimeMonitor extends ChangeNotifier {
  FrameTimeMonitor() {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static const _sampleCount = 60;
  final List<double> _recentMilliseconds = <double>[];

  /// The worst frame in the recent window, which is what a user notices.
  double get worstMilliseconds => _recentMilliseconds.isEmpty
      ? 0
      : _recentMilliseconds.reduce((a, b) => a > b ? a : b);

  /// The median frame in the recent window.
  double get medianMilliseconds {
    if (_recentMilliseconds.isEmpty) {
      return 0;
    }
    final sorted = List<double>.of(_recentMilliseconds)..sort();
    return sorted[sorted.length ~/ 2];
  }

  /// How many of the recent frames missed a 60fps budget.
  int get droppedFrameCount =>
      _recentMilliseconds.where((value) => value > 16.7).length;

  /// How many frames the window holds.
  int get sampleCount => _recentMilliseconds.length;

  void _onTimings(List<ui.FrameTiming> timings) {
    for (final timing in timings) {
      _recentMilliseconds.add(
        timing.totalSpan.inMicroseconds / 1000.0,
      );
    }
    while (_recentMilliseconds.length > _sampleCount) {
      _recentMilliseconds.removeAt(0);
    }
    notifyListeners();
  }

  /// Empties the window, so a measurement is not polluted by what came before.
  void reset() {
    _recentMilliseconds.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }
}
