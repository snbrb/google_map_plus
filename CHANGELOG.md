## 0.1.7

* Added experimental macOS support. The map is the Maps JavaScript API in a web
  view: see "macOS" in the README for the entitlement and API key it needs.
* The package now depends on `webview_flutter`, which is also built into
  Android and iOS apps.

## 0.1.6

* Added map drivers: `MapDriver` and `registerMapDriver` choose what draws the
  map on each platform, so that another package can add one. Android, iOS and
  web work as before, with nothing to change.
* Desktop support is not part of this release. A macOS prototype is in the
  repository, under `packages/`.

## 0.1.5

* `GoogleMapPlus` now slides clusters apart and together as the grouping
  changes. Set `animateClusters: false` to turn this off.

## 0.1.4

* Tapping a bubble of markers that share a spot now spreads them out, so each
  one can be tapped. Past the maximum cluster zoom they stay in a bubble instead
  of hiding each other. `onClusterTap`, when given, still replaces this.

## 0.1.3

* Added web support. On web, `IsolateClusteringRunner` clusters on the main
  thread, because web has no isolates.

## 0.1.2

* Added a screenshot to the README and pub.dev page.

## 0.1.1

* `GoogleMapPlus` now forwards `onPointOfInterestTap`.
* Requires `google_maps_flutter` 2.20.1 or newer and Flutter 3.47 or newer.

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

* `GoogleMapPlus` is a drop-in replacement for `GoogleMap`: same parameters (except
  `onPointOfInterestTap`),
  markers clustered automatically, tap a cluster to zoom in.
* `GoogleMapPlus.controlled` takes a `MapClusterController` holding your own
  objects. The controller also works with a plain `GoogleMap`.
* Camera movement is rate-limited; `onCameraIdle` always runs an authoritative
  pass. Out-of-order `getVisibleRegion` results are discarded rather than
  published.
* Requires `google_maps_flutter` 2.18 or newer, Flutter 3.38 or newer.

### Architecture

* `package:google_map_plus/google_map_plus_core.dart` exposes the clustering
  engine with no dependency on Flutter or Google Maps, enforced by a test.
* `IsolateClusteringRunner` moves clustering off the calling isolate. The worker
  answers in indices and never sees your point type, so nothing has to be
  serialisable. Rarely needed.
