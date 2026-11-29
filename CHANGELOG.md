## 0.1.0

Initial release.

### Clustering

* Screen-space grid clustering that runs in `O(n)` over the visible points, with
  no pairwise distance comparisons. 40,000 points cluster in ~276 µs.
* The grid is anchored to the map rather than the viewport, and zoom is quantized
  into bands, so the same dataset at the same zoom produces identical clusters
  wherever the camera has been panned to.
* The engine reads one grid cell further out than it draws, so every emitted
  cluster is positioned from its cell's complete membership and never shifts.
* Configurable radius, padding, zoom step, minimum cluster size, and cluster
  position strategy (`centroid`, `cellCentre`, `firstPoint`).

### Performance

* Points are projected once at load into zoom-independent map space and held in
  parallel typed arrays; no trigonometry runs during a camera change.
* `UniformGridPointIndex` narrows each query to the points actually near the
  screen — 53× faster than a full scan at 40,000 points.
* `ClusterDiffCalculator` and `ClusterMarkerBuilder.applyDiff` reuse the previous
  frame's marker objects. Panning reuses 100% of them.
* Cluster icons are drawn once and cached, keyed on appearance rather than count.
  `roundedClusterLabel` collapses thousands of counts onto fewer than twenty
  labels for frames with many differently-sized clusters.
* `AdaptiveRadiusBudgetPolicy` caps the marker count by widening the radius
  rather than dropping markers.

### Integration

* `GoogleMapPlus` for a drop-in map, or `MapClusterController` to drive your own
  `GoogleMap` — both first-class.
* Camera movement is rate-limited; `onCameraIdle` always runs an authoritative
  pass. Out-of-order `getVisibleRegion` results are discarded rather than
  published.
* Cluster and point taps hand back your own objects, resolved on tap rather than
  during clustering.

### Architecture

* `package:google_map_plus/google_map_plus_core.dart` exposes the clustering
  engine with no dependency on Flutter or Google Maps, enforced by a test.
* `IsolateClusteringRunner` moves clustering off the calling isolate. The worker
  answers in indices and never sees your point type, so nothing has to be
  serialisable. Rarely needed — see `benchmark/isolate_results.md`.
