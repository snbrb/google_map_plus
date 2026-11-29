# google_map_plus

High-performance clustering for Google Maps in Flutter. Turns tens of thousands
of geographic points into a manageable set of markers, without dropping frames.

```
40,000 points → 539 markers, in 276 µs
```

## Why

With a few hundred markers, `google_maps_flutter` is fine on its own. At ten or
forty thousand it is not: too many markers get created, camera movement stutters,
and every pan rebuilds work that did not need rebuilding.

The usual answer is to group nearby markers. The hard part is doing that fast
enough to run on every camera change, and stably enough that clusters do not
visibly jump about while the user pans.

## Quick start

```dart
final controller = MapClusterController<Store>(
  points: stores.map((store) => ClusterPoint<Store>(
    id: store.id,
    latitude: store.latitude,
    longitude: store.longitude,
    data: store,
  )).toList(),
);

// ...

GoogleMapPlus(
  controller: controller,
  initialCameraPosition: const CameraPosition(
    target: LatLng(51.5074, -0.1278),
    zoom: 11,
  ),
)
```

Dispose the controller when you are done with it. That is the whole integration.

### Keeping your own `GoogleMap`

`GoogleMapPlus` forwards the commonly used `GoogleMap` parameters, not all of
them. If you have outgrown it, drive the controller from your own map instead —
this is a first-class path, not an escape hatch:

```dart
GoogleMap(
  initialCameraPosition: camera,
  markers: controller.markers,
  onMapCreated: (map) => controller.attachMap(map, initialZoom: camera.zoom),
  onCameraMove: controller.handleCameraMove,
  onCameraIdle: controller.handleCameraIdle,
)
```

`MapClusterController` is a `ChangeNotifier`; rebuild when it notifies.

## Responding to taps

The engine hands back *your* objects, so a tap can show real data rather than
coordinates:

```dart
MapClusterController<Store>(
  points: points,
  markerBuilder: DefaultClusterMarkerBuilder<Store>(
    onClusterTap: (cluster) {
      // Members are resolved here, on tap — never during clustering.
      showStoreList(cluster.points.map((point) => point.data!).toList());
    },
    onPointTap: (entry) => showStore(entry.point.data!),
  ),
)
```

## Performance

Measured on an Apple M-series laptop, AOT-compiled. Full figures and the
harnesses that produce them are in [`benchmark/`](benchmark/).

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

See [`benchmark/isolate_results.md`](benchmark/isolate_results.md) for where the
crossover actually falls.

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

[`example/`](example/) is a live test bench: datasets from 1,000 to 100,000
points, every knob adjustable while the map runs, and an overlay showing marker
counts, clustering time and real frame timings.

## Licence

MIT. See [LICENSE](LICENSE).
