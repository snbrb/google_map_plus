import 'package:flutter/material.dart';
import 'package:google_map_plus/google_map_plus.dart';

import '../demo_dataset.dart';

/// What is inside a tapped cluster.
///
/// The members are resolved here, when the sheet is built — never during
/// clustering. A frame can hold hundreds of clusters covering tens of thousands
/// of points, and building a list of objects for every one of them would be
/// work thrown away for all but the one somebody tapped.
class ClusterContentsSheet extends StatelessWidget {
  const ClusterContentsSheet({
    required this.cluster,
    required this.onZoomIn,
    super.key,
  });

  final PointClusterEntry<Store> cluster;
  final VoidCallback onZoomIn;

  /// How many members to list before saying "and N more".
  static const _listLimit = 60;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = cluster.points;
    final shown = points.take(_listLimit).toList();
    final remaining = points.length - shown.length;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      maxChildSize: 0.9,
      builder: (context, scrollController) => Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${points.length} stores here',
                        style: theme.textTheme.titleLarge,
                      ),
                      Text(
                        cluster.id,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: onZoomIn,
                  icon: const Icon(Icons.zoom_in, size: 18),
                  label: const Text('Zoom in'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: scrollController,
              itemCount: shown.length + (remaining > 0 ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == shown.length) {
                  return ListTile(
                    title: Text(
                      'and $remaining more',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                final store = shown[index].data;
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.storefront_outlined),
                  title: Text(store?.name ?? shown[index].id),
                  subtitle: Text(store?.city ?? ''),
                  trailing: store == null
                      ? null
                      : Text('${store.rating.toStringAsFixed(1)}★'),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
