import 'package:flutter/material.dart';
import 'package:google_map_plus/google_map_plus.dart';

/// The knobs, adjustable while the map is running.
///
/// Every one of these is documented in the package, but reading that a larger
/// radius means fewer markers is not the same as dragging it and watching the
/// count fall.
class ClusteringControls extends StatelessWidget {
  const ClusteringControls({
    required this.isExpanded,
    required this.onExpandedChanged,
    required this.datasetSizes,
    required this.selectedDatasetSize,
    required this.isLoadingDataset,
    required this.onDatasetSizeChanged,
    required this.configuration,
    required this.onConfigurationChanged,
    super.key,
  });

  final bool isExpanded;
  final ValueChanged<bool> onExpandedChanged;
  final List<int> datasetSizes;
  final int selectedDatasetSize;
  final bool isLoadingDataset;
  final ValueChanged<int> onDatasetSizeChanged;
  final ClusteringConfiguration configuration;
  final ValueChanged<ClusteringConfiguration> onConfigurationChanged;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildHeader(context),
              _buildDatasetChips(context),
              if (isExpanded) ...<Widget>[
                const Divider(height: 20),
                _buildRadiusSlider(context),
                _buildBudgetSlider(context),
                _buildZoomStepSelector(context),
                _buildLabelStyleSwitch(context),
              ],
            ],
          ),
        ),
      );

  Widget _buildHeader(BuildContext context) => Row(
        children: <Widget>[
          Text('Dataset', style: Theme.of(context).textTheme.labelLarge),
          const Spacer(),
          if (isLoadingDataset)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          TextButton.icon(
            onPressed: () => onExpandedChanged(!isExpanded),
            icon: Icon(isExpanded ? Icons.expand_more : Icons.tune, size: 18),
            label: Text(isExpanded ? 'Hide' : 'Tune'),
          ),
        ],
      );

  Widget _buildDatasetChips(BuildContext context) => Wrap(
        spacing: 8,
        children: <Widget>[
          for (final size in datasetSizes)
            ChoiceChip(
              label: Text(size >= 1000 ? '${size ~/ 1000}k' : '$size'),
              selected: size == selectedDatasetSize,
              onSelected: isLoadingDataset
                  ? null
                  : (selected) {
                      if (selected) {
                        onDatasetSizeChanged(size);
                      }
                    },
            ),
        ],
      );

  Widget _buildRadiusSlider(BuildContext context) => _LabelledSlider(
        label: 'Cluster radius',
        value: configuration.clusterRadiusPixels,
        min: 30,
        max: 320,
        divisions: 29,
        display: '${configuration.clusterRadiusPixels.toStringAsFixed(0)}px',
        explanation: 'How close two markers must look on screen before they '
            'merge. Bigger means fewer, larger clusters.',
        onChanged: (value) => onConfigurationChanged(
          configuration.copyWith(clusterRadiusPixels: value),
        ),
      );

  Widget _buildBudgetSlider(BuildContext context) {
    final budget = configuration.maximumMarkerCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              'Marker budget',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const Spacer(),
            Text(budget == null ? 'off' : '$budget'),
            Switch(
              value: budget != null,
              onChanged: (enabled) => onConfigurationChanged(
                enabled
                    ? configuration.copyWith(maximumMarkerCount: 200)
                    : configuration.copyWith(clearMaximumMarkerCount: true),
              ),
            ),
          ],
        ),
        if (budget != null)
          Slider(
            value: budget.toDouble().clamp(20, 1000),
            min: 20,
            max: 1000,
            divisions: 49,
            onChanged: (value) => onConfigurationChanged(
              configuration.copyWith(maximumMarkerCount: value.round()),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            'Caps how many markers the map is ever handed. Over budget, the '
            'radius widens until it fits rather than dropping markers.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Widget _buildZoomStepSelector(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Zoom quantization',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 6),
          SegmentedButton<double>(
            showSelectedIcon: false,
            segments: const <ButtonSegment<double>>[
              ButtonSegment<double>(value: 0, label: Text('off')),
              ButtonSegment<double>(value: 0.25, label: Text('0.25')),
              ButtonSegment<double>(value: 0.5, label: Text('0.5')),
              ButtonSegment<double>(value: 1, label: Text('1.0')),
            ],
            selected: <double>{configuration.zoomQuantizationStep},
            onSelectionChanged: (selection) => onConfigurationChanged(
              configuration.copyWith(zoomQuantizationStep: selection.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Turn it off and pinch slowly: the grid rescales continuously '
              'and clusters churn on every frame. That is what the banding '
              'prevents.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      );

  Widget _buildLabelStyleSwitch(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Minimum points per cluster',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          Slider(
            value: configuration.minimumPointsPerCluster.toDouble(),
            min: 2,
            max: 20,
            divisions: 18,
            label: '${configuration.minimumPointsPerCluster}',
            onChanged: (value) => onConfigurationChanged(
              configuration.copyWith(
                minimumPointsPerCluster: value.round(),
              ),
            ),
          ),
          Text(
            'Below this, a cell draws its points individually instead of as a '
            'cluster.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
}

class _LabelledSlider extends StatelessWidget {
  const _LabelledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.display,
    required this.explanation,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String display;
  final String explanation;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              const Spacer(),
              Text(display),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              explanation,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      );
}
