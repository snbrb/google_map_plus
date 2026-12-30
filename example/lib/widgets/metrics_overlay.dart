import 'package:flutter/material.dart';
import 'package:google_map_plus/google_map_plus.dart';

import '../demo_dataset.dart';
import '../frame_time_monitor.dart';

/// What the clustering pipeline is actually doing, right now.
///
/// The interesting number is the gap between the dataset size and the marker
/// count: that ratio is the entire point of the package.
class MetricsOverlay extends StatelessWidget {
  const MetricsOverlay({
    required this.result,
    required this.datasetSize,
    required this.markerCount,
    required this.zoom,
    required this.frameTimes,
    super.key,
  });

  final ClusteringResult<Store>? result;
  final int datasetSize;
  final int markerCount;
  final double zoom;
  final FrameTimeMonitor frameTimes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = result;

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: _Metric(
                    label: 'points',
                    value: _formatCount(datasetSize),
                    emphasis: true,
                  ),
                ),
                const Icon(Icons.arrow_right_alt, size: 20),
                Expanded(
                  child: _Metric(
                    label: 'markers drawn',
                    value: _formatCount(markerCount),
                    emphasis: true,
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            Row(
              children: <Widget>[
                Expanded(
                  child: _Metric(
                    label: 'in range',
                    value: current == null
                        ? '—'
                        : _formatCount(current.visiblePointCount),
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'clustered in',
                    value: current == null
                        ? '—'
                        : _formatDuration(current.computeDuration),
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'zoom / band',
                    value: current == null
                        ? zoom.toStringAsFixed(1)
                        : '${zoom.toStringAsFixed(1)} / '
                              '${current.zoomBand.toStringAsFixed(1)}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: _Metric(
                    label: 'radius used',
                    value: current == null
                        ? '—'
                        : '${current.appliedRadiusPixels.toStringAsFixed(0)}px',
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'frame median',
                    value: frameTimes.sampleCount == 0
                        ? '—'
                        : '${frameTimes.medianMilliseconds.toStringAsFixed(1)}ms',
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: 'frame worst',
                    value: frameTimes.sampleCount == 0
                        ? '—'
                        : '${frameTimes.worstMilliseconds.toStringAsFixed(1)}ms',
                    isWarning: frameTimes.worstMilliseconds > 33,
                  ),
                ),
              ],
            ),
            if (current?.wasTruncated ?? false) ...<Widget>[
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Marker budget could not be met by widening the radius, '
                      'so some markers were dropped.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatDuration(Duration duration) {
    final microseconds = duration.inMicroseconds;
    return microseconds >= 1000
        ? '${(microseconds / 1000).toStringAsFixed(2)}ms'
        : '$microseconds µs';
  }

  static String _formatCount(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(digits[index]);
    }
    return buffer.toString();
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.emphasis = false,
    this.isWarning = false,
  });

  final String label;
  final String value;
  final bool emphasis;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            letterSpacing: 0.8,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style:
              (emphasis
                      ? theme.textTheme.titleLarge
                      : theme.textTheme.titleSmall)
                  ?.copyWith(
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                    color: isWarning ? theme.colorScheme.error : null,
                  ),
        ),
      ],
    );
  }
}
