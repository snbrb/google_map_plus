# How google_map_plus works

This explains the whole pipeline and why each part of it exists. It assumes no
prior knowledge of map projections.

---

## 1. How Google Maps represents the world

The entire planet is drawn into **one 256×256 pixel tile at zoom 0**. Each zoom
level doubles the linear size, so at zoom `z` the map is `256 × 2^z` pixels on a
side:

| zoom | map width |
|---:|---:|
| 0 | 256 px |
| 10 | 262,144 px |
| 20 | 268,435,456 px |

Everything else follows from that. "How far apart do these two points look?" has
a different answer at every zoom, because the map they sit on is a different size.

## 2. Web Mercator, and why the poles are missing

Longitude maps straight onto the horizontal axis. Latitude does not: it is
stretched more and more toward the poles, so that small shapes keep their true
form. That property is called *conformality*, and it is why Mercator is used for
navigation — a compass bearing is a straight line on it.

```
x = (longitude + 180) / 360
y = 0.5 − ln((1 + sin φ) / (1 − sin φ)) / (4π)
```

The stretching goes to infinity at the poles, so the map has to be cut off
somewhere. Google cuts at **±85.05112878°**, which is not arbitrary: it is
exactly the latitude at which the map's height equals its width, making it a
square that divides evenly into square tiles.

Note that `y` grows **downward** — 0 at the north edge, 1 at the south. That
matches screen coordinates rather than geography, and saves a flip later.

## 3. Map space, not pixel space

A pixel position only means something alongside the zoom it was computed for. So
points are stored in **normalised map coordinates**: `x` and `y` in `[0, 1]`,
independent of zoom. Converting to pixels for any zoom is then one multiplication:

```dart
final pixelX = position.x * projection.mapSizeInPixels(zoom);
```

This is the single biggest performance decision in the package. Projection needs
a `sin` and a `log` per point; doing that for 40,000 points on every camera
change would be pure waste. Instead it happens **once**, when the dataset is
built, and no trigonometry ever runs during a camera change.

`GeoCoordinate` is a position on the globe, in degrees. `MapPosition` is a
position on the flat picture of it. The `Geo*` / `Map*` split runs through the
whole package: `GeoViewport` against `MapBounds`, and so on.

## 4. Storing points for scanning, not for browsing

The dataset keeps positions in two parallel `Float64List`s rather than in a list
of objects:

```dart
Float64List mapX;
Float64List mapY;
```

Filtering has to look at every candidate, so it is the one place where the cost
of walking a `List<ClusterPoint>` — a pointer dereference and a likely cache miss
per point — actually shows up in a frame budget. Two typed arrays sit
contiguously in memory and scan without allocating anything.

Everything downstream passes around **indices**. A `ClusterPoint` object is only
ever reached for when something genuinely needs one, such as a tap handler asking
what is inside a cluster.

## 5. The viewport, and the antimeridian

Google Maps gives us a `LatLngBounds` and a zoom. Both get converted to map space
and become a `MapBounds`.

One case needs care. A viewport centred on the Pacific can have a south-west
corner at longitude **170** and a north-east corner at **−170**: the rectangle has
wrapped around the back of the globe. Testing `lng >= 170 && lng <= -170` matches
nothing, and the map goes blank in the Pacific and nowhere else.

In map space the condition is pleasingly simple — the rectangle is wrapped
exactly when `minX > maxX` — and the test becomes an `or` instead of an `and`.

## 6. Finding the points that matter

A dataset may hold 40,000 points while only 2,000 are anywhere near the screen.
Everything downstream should only ever see those 2,000.

Two implementations satisfy the same contract:

* **`LinearPointIndex`** scans every point. Nothing to build, and it is the
  oracle the other one is checked against.
* **`UniformGridPointIndex`** sorts points into a fixed grid once, in compressed
  sparse row form, and consults only the buckets a query overlaps.

The plan assumed there would be a dataset size below which scanning wins. **There
is not** — the grid measured faster at every size tested, down to 100 points.
Getting there took two fixes, both found by measuring:

1. **The result sort was removed.** Guaranteeing ascending indices meant sorting
   the grid's output, which was 43% of a typical query and made a zoomed-out
   query *eighty times slower* than a plain scan. Nothing downstream needs the
   order, so the contract now promises determinism rather than sortedness.
2. **Rows of buckets are scanned as one contiguous run.** Buckets in a row are
   adjacent in the offset array, so counting a whole row costs one subtraction
   instead of one per bucket — a query spanning 1,250 buckets does 50
   subtractions, not 1,250.

## 7. Clustering by grid, not by distance

The obvious way to cluster is to measure the distance between every pair of
points and merge the close ones. That is `O(n²)`: at 2,000 visible points, four
million distance calculations **per camera frame**; at 40,000, 1.6 billion. This
is why naive clustering makes maps stutter.

So distances are never measured. The map is divided into cells the size of the
clustering radius, and each point is assigned to one by integer division:

```dart
cellX = (pixelX / cellSize).floor();
cellY = (pixelY / cellSize).floor();
```

Points in the same cell are one group. One division and one map lookup per point
— `O(n)`, with no comparisons at all.

The trade is precision: two points either side of a cell boundary stay apart even
though they are close. At realistic marker sizes that is not visible, and the
complexity saving is enormous.

**Cells are sized in pixels** because "should these be one marker?" is a question
about the screen. Two points five kilometres apart are far apart at zoom 16 and
share a pixel at zoom 4. Zoom therefore changes clustering for free.

### Keeping the integer keys small

At zoom 20, absolute cell coordinates reach into the millions, and packing two of
them into one integer overflows the range JavaScript can represent exactly. So
the *hash key* is packed from coordinates relative to the processed region's
first cell, which are bounded by the size of that region. Grouping stays
absolute; only the key encoding is relative.

## 8. The three decisions that make it stable

Clustering that is correct but jittery is not usable. Three decisions, working
together, mean the camera's position has **no influence whatsoever** on what
comes out:

### The grid is anchored to the map, not the viewport

If cells were laid out relative to the current viewport, panning one pixel would
shift every boundary and clusters would re-form constantly. Cell boundaries come
from **absolute** map coordinates, so which points share a cell depends on zoom
alone. Panning cannot change the grouping.

### Zoom is quantized into bands

Google Maps reports fractional zoom continuously during a pinch — 14.37, 14.41,
14.44. Sizing cells from the raw value would rescale the grid on every frame.
Zoom is snapped to a step (0.5 by default), so within a band the grid is
identical.

### The engine reads further out than it draws

A cluster's position is the average of its members. A cell straddling the edge of
the processed region would have some members outside it entirely, so its average
would be taken over only part of its membership — and would shift as the camera
moved.

So there are two regions, not one:

```
emitBounds   = visible area + margin      // what gets drawn
filterBounds = emitBounds + one cell      // what gets read
```

A cell produces a marker only if one of its members is inside `emitBounds`.
Because the read region extends a full cell further, every such cell is
guaranteed complete.

Padding the drawn region by a whole cell is **not enough on its own**: it makes
cells touching the *visible* area complete, but the engine also emits cells out
in the margin, and those would still be partial. Measured at zoom 11, that was a
ten-pixel jump when a marker near the screen edge was recomputed.

### What the three buy together

| camera change | markers | reused |
|:--|---:|---:|
| pan 1% of viewport | 168 | 100% |
| pan 50% of viewport | 152 | 100% |
| zoom within a band | 168 | 100% |
| zoom across a band | 326 | 0.3% |

Any one of them missing and that table fills with rebuilds.

## 9. Capping the markers, without losing points

Clustering 40,000 points takes a few hundred microseconds. Drawing the result
might not: every marker becomes a real object in the native Maps SDK. Hand it
three thousand and the bottleneck stops being anything this package controls.

The obvious way to fit a budget is to keep the first N markers and drop the rest.
That puts points on the map that are simply missing — a whole city vanishing
because it sorted late.

Instead the **radius widens** and clustering runs again. Every point stays
represented, just more coarsely. It converges quickly because the marker count is
bounded by how many cells fit on screen, which falls with the *square* of the
radius: each 1.5× step roughly halves the count.

Truncation exists only as a bounded last resort, so the loop cannot hang the UI.
It sets `ClusteringResult.wasTruncated`, and it is a failure mode rather than a
feature.

## 10. Not rebuilding what did not change

`google_maps_flutter` already diffs the marker set it is given. So the diff here
is not about telling the map what changed — it is about not doing the work of
*describing* markers that did not change.

Building a marker means allocating a `Marker`, a `MarkerId`, a `LatLng` and a tap
closure, and awaiting an icon. For five hundred markers that is thousands of
allocations and five hundred asynchronous hops, repeated on every camera event.

Comparison is by `ClusterEntry.id`, which is exactly why those ids were made
stable: a cluster's id comes from its zoom band and its absolute grid cell, so it
survives panning.

Icons get the same treatment one level down. Drawing one means `PictureRecorder`
→ `Canvas` → `toImage` → PNG encode — milliseconds, on the UI isolate. They are
cached by what the icon *looks like*, and the cache holds **futures rather than
results**, because a frame requests every icon at once and ten markers wanting the
same icon must not start ten identical drawings.

## 11. Camera events are a firehose

`onCameraMove` fires on every frame of a gesture. Clustering on each one is
wasted: the user cannot perceive the intermediate states.

Movement is rate-limited to one pass per interval (120 ms by default), and
`onCameraIdle` then triggers a final authoritative pass. A camera that has not
actually moved does no work at all.

There is **no `Timer`** in the throttle. The obvious implementation debounces on
the trailing edge, but Google Maps already supplies the trailing edge. So it is a
comparison against a clock with no scheduling of its own — testable with a fake
clock, and impossible to leak when disposed mid-gesture.

### The race that is easy to miss

`getVisibleRegion` returns a `Future`. Two camera events can be in flight at once
and the **older one can resolve last**, publishing stale markers over fresh ones
and leaving them there until the next event. Every pass carries a sequence number
and abandons itself if a newer pass has started since.

## 12. The core knows nothing about Flutter

Everything above lives in `lib/src/core/` and imports neither Flutter nor Google
Maps. Only `lib/src/maps/` does.

That makes the engine unit-testable without a device, benchmarkable as a native
executable, and movable onto a background isolate without a redesign. A test
walks every file under `lib/src/core/` and fails the build if any of them ever
imports Flutter, so the boundary cannot rot quietly.

### What that buys the isolate

Moving clustering to a worker sounds like it should mean sending results back.
It must not: a `PointClusterEntry` holds a reference to its dataset, so sending
one would drag every application object back on every camera change.

So the geometry travels and the data does not. The worker answers in **indices**;
the caller already holds the dataset those indices point into and rebinds them.
Which means the worker never sees the application's type at all — no
serialisability requirement on what you put in your points, no registration,
nothing.

It is also, on current hardware, rarely needed: clustering half a million points
takes 566 µs on the calling isolate. It earns its place on low-end devices, where
that figure can be five to ten times larger.

---

## Where the pieces live

```
lib/src/core/                 no Flutter, no Google Maps — enforced by test
  models/       ClusterPoint, GeoCoordinate, MapPosition, GeoViewport,
                MapBounds, ClusterEntry, ClusteringResult
  projection/   MapProjection, WebMercatorProjection
  viewport/     ViewportPaddingCalculator, ViewportPointFilter
  dataset/      ClusterDataset, SpatialPointIndex, LinearPointIndex,
                UniformGridPointIndex, SpatialIndexSelector
  clustering/   ClusteringConfiguration, ClusteringEngine,
                GridClusteringEngine, MarkerBudgetPolicy
  diffing/      ClusterDiff, ClusterDiffCalculator
  runner/       ClusteringRunner, SynchronousClusteringRunner,
                IsolateClusteringRunner, ClusterLayout

lib/src/maps/                 Flutter and Google Maps
  rendering/    ClusterIconStyle, ClusterIconPainter, ClusterIconCache,
                ClusterMarkerBuilder
  controller/   MapClusterController, CameraChangeThrottle
  widget/       GoogleMapPlus (drop-in) and GoogleMapPlus.controlled
```
