# google_map_plus

High-performance clustering for Google Maps in Flutter. Turns tens of thousands
of geographic points into a manageable set of markers, without dropping frames.

```
40,000 points → 539 markers, in 276 µs
```

![Clusters on a city map, and the same markers as single pins after zooming in](doc/screenshot.jpg)

## Why

With a few hundred markers, `google_maps_flutter` is fine on its own. At ten or
forty thousand it is not: too many markers get created, camera movement stutters,
and every pan rebuilds work that did not need rebuilding.

The usual answer is to group nearby markers. The hard part is doing that fast
enough to run on every camera change, and stably enough that clusters do not
visibly jump about while the user pans.

## Quick start

```yaml
dependencies:
  google_map_plus: ^0.1.7
```

Rename `GoogleMap` to `GoogleMapPlus`. Every parameter stays the same.

```dart
import 'package:google_map_plus/google_map_plus.dart';

GoogleMapPlus(
  initialCameraPosition: const CameraPosition(
    target: LatLng(51.5074, -0.1278),
    zoom: 11,
  ),
  markers: myMarkers,
)
```

That is the whole integration. `google_map_plus` re-exports
`google_maps_flutter`, so one import is enough.

* A marker with no close neighbours is drawn exactly as you made it, with its
  icon, info window and `onTap`.
* Nearby markers become a numbered bubble. Tapping it zooms in.
* Clusters slide apart and together as you zoom. Turn this off with
  `animateClusters: false`. It is skipped for reduced motion, and above 300
  markers on the map or 10,000 of yours in view.
* Markers on the same spot, such as shops in one building, spread out around it
  when you tap their bubble. Tap the map or zoom to put them back.
* From zoom 20 nothing else is clustered.
* Draggable, invisible and `clusterManagerId` markers are never clustered.
* A marker far off screen is not on the map, so call `showMarkerInfoWindow`
  only for markers in view.

### Google Maps setup

This package needs no setup of its own. If `GoogleMap` already works in your
app, you are done. If not, add your API key as described in the
[`google_maps_flutter` instructions](https://pub.dev/packages/google_maps_flutter).

Android, iOS, macOS and web are supported. On web, add the Maps JavaScript API
to `web/index.html`, as
[`google_maps_flutter_web`](https://pub.dev/packages/google_maps_flutter_web)
describes.

### macOS (experimental)

`google_maps_flutter` has no macOS map, so this package draws one with the Maps
JavaScript API in a web view. The map is set up when the first `GoogleMapPlus`
is built.

1. Add `com.apple.security.network.client` to
   `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`.
2. Pass an API key with the Maps JavaScript API enabled:

   ```
   flutter run -d macos --dart-define=GOOGLE_MAPS_API_KEY=your-key
   ```

Markers, clustering, dragging, info windows, polylines, polygons, circles, taps,
long press (hold or right click), camera control, map type, zoom limits and map
styles work. Heatmaps, tile and ground overlays, asset icons and snapshots do
not.

## Customising

```dart
GoogleMapPlus(
  initialCameraPosition: camera,
  markers: myMarkers,
  onClusterTap: (position, markers) => showList(markers),
  clustering: const ClusteringConfiguration(clusterRadiusPixels: 80),
  clusterStyle: const ClusterIconStyle(labelFormatter: roundedClusterLabel),
)
```

## Large datasets with your own objects

For tens of thousands of points, give a `MapClusterController` your data instead
of building a `Marker` for each. Taps hand your objects back.

```dart
final controller = MapClusterController<Store>(
  points: <ClusterPoint<Store>>[
    for (final store in stores)
      ClusterPoint<Store>(
        id: store.id,
        latitude: store.latitude,
        longitude: store.longitude,
        data: store,
      ),
  ],
  markerBuilder: DefaultClusterMarkerBuilder<Store>(
    onClusterTap: (cluster) =>
        showStores(cluster.points.map((p) => p.data!).toList()),
    onPointTap: (entry) => showStore(entry.point.data!),
  ),
);

GoogleMapPlus.controlled(
  controller: controller,
  initialCameraPosition: camera,
)
```

Dispose the controller when you are done with it.

## Performance

Measured on an Apple M-series laptop, AOT-compiled.

**Clustering, per camera change:**

| points | viewport | visible | markers | time |
|---:|:--|---:|---:|---:|
| 40,000 | city | 1,269 | 539 | **276 µs** |
| 40,000 | region | 2,434 | 18 | 95 µs |
| 40,000 | whole map | 40,000 | 20 | 1.22 ms |
| 500,000 | region | — | 170 | 566 µs |

**Marker reuse while panning** — the number that decides whether panning costs
anything at all:

| camera change | markers | reused |
|:--|---:|---:|
| pan 1% of viewport | 168 | **100%** |
| pan 50% of viewport | 152 | **100%** |
| zoom across a band | 326 | 0.3% |

Not one marker is rebuilt while panning. Crossing a zoom band replaces the
frame, and should — a new band is a new grid.

## Configuration

```dart
// Or pass it to GoogleMapPlus as `clustering:`.
controller.updateConfiguration(const ClusteringConfiguration(
  clusterRadiusPixels: 120,
  viewportPaddingFraction: 0.2,
  zoomQuantizationStep: 0.5,
  minimumPointsPerCluster: 2,
  maximumMarkerCount: 300,
));
```

| option | default | what it does |
|---|---|---|
| `clusterRadiusPixels` | `120` | How close two markers must look **on screen** before merging. Larger means fewer, bigger clusters. |
| `viewportPaddingFraction` | `0.2` | How far beyond the screen to prepare markers, as a fraction of the viewport. Raised to at least one grid cell regardless. |
| `zoomQuantizationStep` | `0.5` | The zoom increment the grid may change at. Stops clusters churning during a pinch. |
| `minimumPointsPerCluster` | `2` | Below this, a cell draws its points individually. |
| `maximumMarkerCount` | `null` | Caps markers handed to the map. Over budget, the radius widens rather than markers being dropped. |
| `clusterPositionStrategy` | `centroid` | `centroid`, `cellCentre`, or `firstPoint`. |
| `maximumClusterZoom` | `20` | From this zoom nothing is clustered. `null` always clusters. |

## Appearance

Cluster bubbles are sized and coloured in bands:

```dart
DefaultClusterMarkerBuilder<Store>(
  style: const ClusterIconStyle(
    tiers: <ClusterIconTier>[
      ClusterIconTier(
        minimumPointCount: 0,
        diameter: 44,
        fillColor: Color(0xFF3366CC),
        labelColor: Color(0xFFFFFFFF),
      ),
      // ...
    ],
  ),
)
```

Icons are drawn once and cached, so panning repaints nothing. If a frame holds
many differently-sized clusters and icon painting shows up in a profile, switch
to rounded labels — every count from 1 to 5,000 collapses onto fewer than twenty
labels, and therefore onto that many drawings:

```dart
const ClusterIconStyle(labelFormatter: roundedClusterLabel)
```

For complete control, implement `ClusterMarkerBuilder` yourself.

## Using it without Google Maps

The clustering engine has no dependency on Flutter or on Google Maps. Import the
core library to use it in tests, benchmarks, a background isolate, or behind a
different renderer:

```dart
import 'package:google_map_plus/google_map_plus_core.dart';
```

A test in the suite fails the build if anything under `lib/src/core/` ever
imports Flutter, so this stays true.

## Background isolate

Available, and usually unnecessary — clustering half a million points takes
566 µs on the calling isolate. Worth reaching for on low-end hardware, where
that figure can be five to ten times larger:

```dart
final runner = IsolateClusteringRunner<Store>();
await runner.warmUp();
```

Web has no isolates, so there this runner clusters on the main thread.

## How it works

```
points
  → projected once into flat map space          (no trigonometry per frame)
  → camera changes
  → viewport padded by at least one grid cell
  → spatial index returns only nearby points
  → grouped by a grid anchored to the map       (O(n), no distance maths)
  → marker budget widens the radius if needed
  → diffed against the previous frame
  → cached icons become markers
```

Three decisions do most of the work, and they compound:

* **Projection happens once, at load.** Converting latitude to map space costs a
  `sin` and a `log`. Doing that for 40,000 points on every camera change is pure
  waste, so it is done once and converting to pixels is then a multiplication.
* **The grid is anchored to the map, not the viewport.** Which points share a
  cell depends on zoom alone, so panning cannot change the grouping — which is
  why 100% of markers survive a pan.
* **Zoom is quantized into bands.** Google Maps reports fractional zoom
  continuously during a pinch; sizing cells from it would rescale the grid every
  frame.

[`doc/architecture.md`](doc/architecture.md) explains the whole pipeline, and
why each part exists.

## Example

[`example/`](example/) opens on a minimal map. The speed icon opens a live test bench: datasets from 1,000 to 100,000
points, every knob adjustable while the map runs, and an overlay showing marker
counts, clustering time and real frame timings.

## Licence

MIT. See [LICENSE](LICENSE).
