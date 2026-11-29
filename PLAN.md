# google_map_plus — Implementation Plan

A high-performance Google Maps clustering package for Flutter, built for datasets of
1,000 → 40,000+ geographic points.

This plan is deliberately **phase-by-phase**. Each phase has four parts:

1. **Concept** — the idea you need to understand before any code is written.
2. **Design** — the classes and their responsibilities.
3. **Build** — what gets implemented.
4. **Proof** — the tests/benchmarks that show it works.

Each phase ends at a **review gate**. Nothing from the next phase starts until the
previous phase is reviewed and accepted.

---

## Part 0 — Decisions taken up front

These are the choices that shape everything else. They are stated here so they can be
challenged during review, before any code exists.

### D1. One package, two public entry points

```
package:google_map_plus/google_map_plus_core.dart   → pure Dart. No Flutter, no Google Maps.
package:google_map_plus/google_map_plus.dart        → everything above + Google Maps rendering.
```

The clustering pipeline (points → projection → viewport → grid → results) never imports
`google_maps_flutter` or even `flutter`. Only the rendering layer does.

**Why:** it makes the engine unit-testable with plain `dart test`, benchmarkable without a
device, movable into an isolate later, and reusable with Mapbox/MapLibre if we ever want that.
A lint test in Phase 1 will *fail the build* if a `src/core/**` file imports Flutter, so this
boundary cannot rot silently.

**Alternative rejected:** two separate published packages (`google_map_plus_core` +
`google_map_plus`). More ceremony than value for a single-author package; the dual-barrel
approach gets the same isolation with one `pubspec.yaml`.

### D2. Project once into zoom-independent map space, not per-frame into pixels

Latitude/longitude → Web Mercator involves `sin()` and `log()`. Doing that for 40,000 points on
every camera change is pure waste.

Instead each point is projected **once, at load time**, into normalised map positions in the
range `[0, 1]`. Converting that to pixels at any zoom is then a single multiplication:

```
pixelX = mapX * 256 * 2^zoom
```

No trigonometry ever runs during a camera change. This is the single biggest performance
decision in the package.

### D3. Points are stored as parallel typed arrays, not a list of objects

40,000 `ClusterPoint` objects = 40,000 heap allocations to walk on every filter pass. Instead the
dataset is stored internally as:

```dart
Float64List _mapX;     // length n
Float64List _mapY;     // length n
List<T>     _payloads; // user data, only touched for points that survive filtering
```

Scanning two `Float64List`s is contiguous, cache-friendly, and allocation-free. The public API
still speaks in terms of `ClusterPoint<T>` objects — the typed arrays are an internal detail.

### D4. Clustering grid is anchored to the map, not to the viewport

If grid cells were laid out relative to the current viewport, panning one pixel would shift every
cell boundary and clusters would visibly re-form and jump. Instead cell boundaries are computed
from **absolute** map pixel coordinates. Cell membership therefore depends on zoom only — never
on pan. Panning cannot change which points group together.

### D5. Viewport padding is at least one full grid cell

This is the fix for the "cluster centroid drifts while panning" problem, and it is worth
understanding properly:

- A cluster's position is the average of its members.
- If we filter to exactly the visible viewport, a cluster sitting on the screen edge computes its
  average from only the members that happen to be on-screen.
- Pan slightly, more members become visible, the average moves — the cluster marker slides.

If the padded region is at least one cell wider than the visible viewport on every side, then any
cell that touches the visible viewport is **entirely** inside the padded region. Every such
cluster sees all of its members, so its centroid is exact and stable.

```
padding = max(userConfiguredPadding, cellSizeInPixels)
```

### D6. Zoom is quantized before clustering

Google Maps reports fractional zoom (14.37, 14.41, …) during a pinch. If cell size in map units
is derived from raw fractional zoom, the grid rescales continuously and clusters churn every frame.

Clustering zoom is therefore snapped to a step (default `0.5`). Within a zoom band the grid is
completely stable; results only change when the band changes. Combined with D4 this gives us the
determinism goal: **same dataset + same zoom band ⇒ identical clustering output, regardless of pan.**

### D7. Naming convention

Following `coding_instructions.md`:

- **Value objects keep plain domain nouns** — `ClusterPoint`, `GeoViewport`, `MapPosition`,
  `ClusteringResult`. Suffixing these `Model` would be noise (rule 15: readable over ceremonial).
- **Anything with behaviour carries a role suffix** — `WebMercatorProjection`,
  `ViewportPointFilter`, `GridClusteringEngine`, `ClusterDiffCalculator`, `ClusterIconCache`,
  `MapClusterController`, `ClusterMarkerBuilder`.
- All concrete implementations are `final class`.
- One domain noun per concept: `Cluster*` everywhere, never `Group*`/`Bucket*` midway.

### D8. No blanket prefix — targeted renames instead

A `Gmp`/`GoogleMapPlus` prefix on every class was considered and rejected. It contradicts
`coding_instructions.md` rule 7 (meaningful full names over abbreviations) and rule 15 (readable
over shorthand): `GmpClusterPoint` is cryptic and `GoogleMapPlusClusterPoint` is unusable. Dart
also already solves collisions at the *import site* — `import '...' as gmp;`, or `show`/`hide` — so
the consumer only pays the cost when they genuinely have a conflict. No mainstream Flutter package
prefixes; `google_maps_flutter` itself exports a bare `Marker` and `LatLng`.

The real risk is *generic* names, so those were made specific instead:

| Originally planned | Final | Reason |
|---|---|---|
| `MapPoint<T>` | `ClusterPoint<T>` | `MapPoint` is exactly what a consuming app is likely to already own. Also unifies on the `Cluster*` domain noun (rule 13). |
| `LatLngValue` | `GeoCoordinate` | `LatLng*` would sit confusingly next to `google_maps_flutter`'s own `LatLng`. |
| `WorldPoint` | `MapPosition` | "World" is Google's own term for this space, but it is jargon: a reader peeking at the type has no idea what it holds. `MapPosition` says where something sits on the flat map, against `GeoCoordinate` for where it sits on the globe. |
| `projectToWorld` / `unprojectToGeographic` / `worldSizeInPixels` | `toMapPosition` / `toGeoCoordinate` / `mapSizeInPixels` | Same reasoning applied to the methods. The `to…` converter idiom makes both the direction and the return type obvious at the call site. |
| `WorldBounds` | `MapBounds` | Follows `MapPosition`: a rectangle in map space. |
| `MapViewport` | `GeoViewport` | `MapViewport` and `MapBounds` both starting with "Map" hid the very distinction that matters. `Geo*` now always means degrees on the globe and `Map*` always means the flat map, so `GeoCoordinate`/`GeoViewport` sit against `MapPosition`/`MapBounds`. |
| `ClusterItem` / `SinglePointItem` / `PointClusterItem` | `ClusterEntry` / `SinglePointEntry` / `PointClusterEntry` | Drops the generic "Item"; `ClusterItem` is a name other clustering packages already use. |

Confirmed collisions to avoid, taken from `google_maps_flutter`'s own exports: `Cluster`,
`ClusterManager`, `ClusterManagerId`, `LatLng`, `LatLngBounds`, `Marker`, `MarkerId`,
`ScreenCoordinate`, `CameraPosition`, `BitmapDescriptor`.

The one place a prefix *is* correct is the widget: **`GoogleMapPlus`**, because matching the
package name is a feature for a package's entry point.

### D9. Query results are deterministic, not sorted

`SpatialPointIndex` originally promised indices in ascending order, which meant sorting the grid's
output. Phase 3's benchmark showed that sort costing **43% of a typical query**, and on a
zoomed-out query it made the grid **86× slower than a plain scan** (11.18 ms against 129.7 µs at
40,000 points).

Nothing downstream needs sorted results. Clustering accumulates points into cells, which is
order-independent, and determinism only requires that the *same* query returns the *same* order —
which bucket-traversal order already does.

So the contract is now "the same set of indices, in a deterministic but implementation-defined
order". Tests that compare two implementations sort both sides, which costs nothing there.

One consequence worth knowing: because floating-point addition is not associative, two
implementations returning different orders can compute cluster centroids that differ in the last
bit. Both are stable and neither is visible on a map, but a test asserting exact centroid equality
must fix the index implementation rather than let `SpatialIndexSelector` choose.

### D10. The engine reads one cell further out than it draws

D5 said padding of one full grid cell makes every cluster's position exact. That was half right, and
Phase 4's test caught the other half.

One cell of padding makes cells touching the **visible** area complete. But the engine also emits the
cells out in the margin, and those are still only partly covered — so their centroids are averages of
part of their membership, and they shift as the camera moves. Measured at zoom 11, markers near the
screen edge jumped about **ten pixels** on recompute.

The fix is two regions rather than one:

* **`emitBounds`** — the visible area plus the configured margin. What gets drawn.
* **`filterBounds`** — `emitBounds` grown by one more cell. What gets *read*.

A cell is emitted only if at least one of its members lies inside `emitBounds`. Because the read
region extends a full cell beyond the emit region, every such cell is guaranteed complete. The
guarantee is now unconditional for every marker the engine produces, not just the central ones.

---

## Phase 1 — Foundation and the coordinate system

### Concept

**How Google Maps represents the world.** The whole planet is squashed into one 256×256 pixel
tile at zoom 0. Every zoom level doubles the linear size, so at zoom `z` the map is
`256 × 2^z` pixels on a side. Zoom 0 = 256px, zoom 10 = 262,144px, zoom 20 = 268 million px.

**Web Mercator.** Longitude maps linearly to x. Latitude does not — it is stretched more and more
toward the poles so that any small shape keeps its true shape (conformality). The projection is
undefined at the poles, which is why Google clips latitude at ±85.05112878° (the value that makes
the map exactly square).

```
x = (lng + 180) / 360                                        →  [0, 1]
y = 0.5 − ln( (1 + sin φ) / (1 − sin φ) ) / (4π),   φ = lat in radians   →  [0, 1]
```

`y` grows **downward** (0 = north pole edge, 1 = south pole edge), matching screen coordinates.

**Why normalised [0,1] and not pixels.** Pixels are zoom-dependent. `[0,1]` map space is not.
Store once, multiply by `256 * 2^zoom` whenever pixels are needed. This is D2 made concrete.

### Design

| Class | Responsibility |
|---|---|
| `ClusterPoint<T>` | Immutable: `id`, `latitude`, `longitude`, `data` (the caller's own object). Nothing else. |
| `MapPosition` | Immutable `x`/`y` in `[0,1]`. Zoom-independent. Where something sits on the flat map. |
| `MapProjection` (abstract) | `MapPosition toMapPosition(double lat, double lng)`, `GeoCoordinate toGeoCoordinate(MapPosition position)`, `double mapSizeInPixels(double zoom)`. |
| `WebMercatorProjection` | The one real implementation. Stateless, `const`-constructible. |
| `GeoCoordinate` | Package-internal lat/lng pair so the core never depends on `google_maps_flutter`'s `LatLng`. |

### Build

- Rewrite `pubspec.yaml`: real description, `google_maps_flutter` dependency, `collection`, dev
  deps `test`, `benchmark_harness`.
- Tighten `analysis_options.yaml`: `strict-casts`, `strict-raw-types`, `implicit-casts: false`,
  `public_member_api_docs`.
- Delete the `Calculator` placeholder and its test.
- Create the `lib/src/core/...` + `lib/src/maps/...` folder skeleton.
- Implement the five classes above.
- Create both barrel files.

### Proof

- Golden-value tests: (0,0) → (0.5, 0.5). London (51.5074, −0.1278) → known x/y to 9 decimals.
- Round-trip: `toGeoCoordinate(toMapPosition(p)) ≈ p` within 1e-9 across a lat/lng sweep.
- Latitude clamping at ±85.05112878 produces y in `[0,1]` and never NaN/Infinity.
- Longitude −180 and +180 land on opposite edges of the map.
- **Architecture test:** walk every file under `lib/src/core/`, assert no import matches
  `package:flutter/` or `package:google_maps_flutter`. This test is the guardrail for D1.

**🚦 Review gate 1** — projection math verified against known values, boundary enforced.

---

## Phase 2 — Viewport and visible-point filtering

### Concept

**A viewport is a lat/lng rectangle plus a zoom.** Google Maps hands us
`LatLngBounds` (southwest + northeast corners) via
`GoogleMapController.getVisibleRegion()`, and zoom via the `CameraPosition`.

**Padding.** If we filter to exactly the visible rectangle, a marker appears the instant its point
crosses the screen edge — visible popping. We expand the rectangle by a margin so markers just
off-screen are already computed. Per D5 this margin also has a correctness role, not only a
cosmetic one.

**The antimeridian.** A viewport centred on the Pacific can have `southwest.longitude = 170` and
`northeast.longitude = −170`. Naively testing `lng >= 170 && lng <= -170` matches nothing and the
map goes blank. The rectangle has *wrapped*, and the test must become
`lng >= 170 || lng <= -170`. Latitude never wraps, so only x needs this treatment.

We do the filtering in map space (`[0,1]`), so "wrapped" simply means `minX > maxX`.

### Design

| Class | Responsibility |
|---|---|
| `GeoViewport` | Immutable: `southWest`, `northEast`, `zoom`, plus `isWrappedAcrossAntimeridian`. |
| `MapBounds` | The viewport converted to map space: `minX`, `minY`, `maxX`, `maxY`, `isWrappedAcrossAntimeridian`, `width`, `height`. Has `contains(x, y)` handling the wrap and `expanded(byX:, byY:)` that wraps horizontally and clamps vertically. |
| `ViewportPaddingCalculator` | Turns `paddingFraction` plus a required `minimumPadding` (the grid cell size) into the final expanded `MapBounds`. Enforces the ≥ 1-cell rule from D5 — the minimum is required rather than defaulted so it cannot be forgotten. |
| `ViewportPointFilter` | Given a `MapBounds` and the dataset's typed arrays, produces the indices of points inside. |

### Build

- The three value objects with `==`/`hashCode`.
- `ViewportPointFilter.selectIndices()` returning an `Int32List` of surviving indices — no
  `ClusterPoint` objects allocated during filtering.

### Proof

- Point exactly on each boundary is included (inclusive bounds, documented).
- Wrapped-viewport test: bounds `lng 170 → −170` includes points at 175, −175, 180; excludes 0.
- Padding test: a viewport padded by one cell contains every cell that touches the unpadded one.
- Zoom-out to whole world: every point survives, no crash at latitude clamp edges.
- **Differential test:** the filter is checked against an independently written containment
  predicate — one that shifts the horizontal axis to the origin and compares linearly, collapsing
  the wrapped and unwrapped cases into a single expression rather than branching. 200 random
  bounds × 5,000 points, with an assertion that at least 20 of those bounds actually wrapped so
  the check cannot quietly go vacuous.

**🚦 Review gate 2 — PASSED.** 68 tests green, `flutter analyze` clean.
The one-cell guarantee is verified across 300 randomised viewport/cell-size combinations by
walking every grid cell that touches the visible region and asserting all four of its corners
survive inside the padded region. A companion test shows the guarantee *failing* when the
minimum is dropped, so the requirement is demonstrated rather than asserted.

---

## Phase 3 — The dataset and its spatial index

### Concept

**Why filtering needs help.** A linear scan of 40,000 points is genuinely fast — roughly
0.3–0.6 ms in Dart AOT over `Float64List`s. That is already acceptable. But it is `O(n)` on every
single camera event *regardless of how few points are visible*, which violates the project's
stated goal that work should scale with the number of **relevant** points, not the dataset size.

**The fix: a static uniform grid over map space.** Build once at load time. Divide `[0,1]²` into
a fixed grid (e.g. 512×512 buckets). Each bucket holds the indices of the points inside it. A
viewport query then touches only the buckets the viewport overlaps — typically a handful — so cost
becomes proportional to what is visible.

Uniform grid over quadtree/k-d tree: build is `O(n)` with no comparisons or recursion, lookup is
arithmetic rather than tree traversal, and geographic point data is dense enough that the wasted
empty buckets are cheap. A quadtree wins on extremely clustered data; we will let the benchmark
decide rather than assume.

### Design

| Class | Responsibility |
|---|---|
| `ClusterDataset<T>` | Owns `Float64List mapX`, `Float64List mapY`, `List<ClusterPoint<T>> points`. Built once from `List<ClusterPoint<T>>` via `ClusterDataset.fromPoints(points, projection)`. Immutable after construction. |
| `SpatialPointIndex` (abstract) | `Int32List queryBounds(MapBounds bounds)`, `int get pointCount`. Results are deterministic but unsorted (D9). |
| `LinearPointIndex` | Straight scan, delegating to `ViewportPointFilter`. The baseline and the correctness oracle. |
| `UniformGridPointIndex` | Bucketed grid in compressed-sparse-row form. `build(dataset, resolution:)`, plus `resolutionFor(pointCount)` targeting ~2 points per bucket. |
| `SpatialIndexSelector` | Picks `Linear` at or below `linearScanThreshold` (default **256**) and `UniformGrid` above it. |

### Build

- Dataset construction: one pass, projecting each point and writing into the typed arrays.
- Both index implementations, sharing the `queryBounds` contract including antimeridian wrap
  (a wrapped query splits into two sub-queries).

### Proof

- **Differential test:** across dataset sizes 0 / 1 / 2 / 100 / 5,000 / 20,000 and 200 random
  viewports each, `UniformGridPointIndex` returns the same index set as `LinearPointIndex` —
  repeated at grid resolutions 1, 2, 3, 8, 64 and 512, including the degenerate single-bucket case.
  Guards assert that wrapped viewports and non-empty results were actually exercised, so the check
  cannot quietly go vacuous.
- Degenerate cases: empty dataset, 5,000 points on one identical coordinate, points on all four map
  edges and at the poles.
- Benchmark across 9 dataset sizes × 4 viewport scales, recorded in `benchmark/results.md`.

### What the benchmark actually changed

The plan assumed a crossover below which a plain scan wins. **There is no crossover** — the grid
measured faster at every size down to 100 points. Reaching that took two fixes, both found by
measuring rather than reasoning:

1. **The result sort was removed** (D9). It was 43% of a typical query and made zoomed-out queries
   86× slower than a plain scan.
2. **Bucket rows are scanned as one contiguous run.** Buckets in a row are adjacent in the offset
   array, so counting a row costs one subtraction instead of one per bucket — a query spanning
   1,250 buckets does 50 subtractions, not 1,250 — and knowing the count up front means the result
   is allocated once at exactly the right size.

Before those fixes the grid lost to a plain scan in 19 of 20 cases; after them it wins all 20, by
between 1.4× and 60×. At 40,000 points a city-level viewport went from 164.8 µs to **3.1 µs**.

**🚦 Review gate 3 — PASSED.** 95 tests green, `flutter analyze` clean.
The differential test found a real bug on its first run: at coarse resolutions a wrapped query's
two bucket-column ranges overlap, so shared columns were scanned twice and their points returned
twice — which would have silently inflated cluster counts near the antimeridian. Fixed, with a
dedicated regression test.

---

## Phase 4 — The clustering engine

### Concept

**Why not compare every pair.** Pairwise distance clustering on `n` points is `O(n²)`.
At 2,000 visible points that is 4,000,000 distance computations *per camera frame*. At 40,000 it is
1.6 billion. This is the core reason naive clustering makes maps stutter.

**Screen-space, not geographic.** Two points 5 km apart look far apart at zoom 16 and occupy the
same pixel at zoom 4. Clustering should answer "do these overlap on the user's screen?", which is a
question about **pixels**, so we convert to pixels for the current zoom first and cluster there. A
clustering radius expressed in pixels also means the developer can reason about it directly:
`120` means "markers closer than about 120 screen pixels get merged".

**The grid trick.** Instead of measuring distances, divide the plane into cells of the clustering
radius and assign each point to a cell by integer division:

```
cellX = (pixelX / cellSize).floor()
cellY = (pixelY / cellSize).floor()
```

Points in the same cell are one group. This is `O(n)` — one division and one hash-map write per
point, no comparisons at all. It trades a little precision (two points either side of a boundary
stay separate) for an enormous complexity win, and at typical marker sizes the difference is not
visible to the user.

**Cell keys must be integers, safely.** At zoom 20 absolute cell coordinates reach ~2 million; a
packed `cellX * 2^32 + cellY` key overflows the 53-bit safe integer range on the web. So the key is
packed from cell coordinates **relative to the padded viewport's first cell** — those are bounded by
`viewportPixels / cellSize`, typically under 100. Grouping is still absolute (D4); only the hash key
encoding is relative. The stable, absolute cluster id is built later, for the few dozen results, not
for every point.

**Determinism.** Hash map iteration order is not guaranteed to be meaningful, so before returning,
results are sorted by `(cellY, cellX)`. Same input ⇒ byte-identical output ordering, every time.

### Design

| Class | Responsibility |
|---|---|
| `ClusteringConfiguration` | `clusterRadiusPixels` (default 120), `viewportPaddingFraction` (0.2), `zoomQuantizationStep` (0.5), `minimumPointsPerCluster` (2), `maximumMarkerCount`, `clusterPositionStrategy`. Immutable, `copyWith`. |
| `ClusterPositionStrategy` (enum) | `centroid` (default), `cellCentre` (maximum stability), `firstPoint`. |
| `ClusteringEngine` (abstract) | `ClusteringResult<T> cluster(ClusterDataset<T> dataset, GeoViewport viewport, ClusteringConfiguration config)`. |
| `GridClusteringEngine` | The screen-space grid implementation. |
| `ClusterEntry<T>` (sealed) | Base of the result union. |
| `SinglePointEntry<T>` | One unclustered point: `point`, `position`, stable `id = 'p:<pointId>'`. |
| `PointClusterEntry<T>` | `pointCount`, `position`, `points` (lazily materialised), stable `id = 'c:<zoomBand>:<cellX>:<cellY>'`. |
| `ClusteringResult<T>` | `items`, `zoomBand`, `visiblePointCount`, `totalPointCount`, `computeDuration`. |

### Build

The engine's single pass, in order:

1. Quantize zoom → `zoomBand` (D6).
2. Compute `mapSizePixels = 256 * 2^zoomBand`, and `cellSizeOnMap = cellSizePixels / mapSizePixels`.
3. Build padded `MapBounds` with padding ≥ one cell (D5).
4. `index.queryBounds(paddedBounds)` → candidate indices.
5. For each candidate: compute absolute cell coords, pack a relative key, accumulate into
   `sumX`, `sumY`, `count` held in growable typed arrays keyed through a `Map<int, int>`.
6. Emit: `count == 1` (or `< minimumPointsPerCluster`) → `SinglePointEntry`; otherwise
   `PointClusterEntry` positioned per `ClusterPositionStrategy`.
7. Sort by `(cellY, cellX)`; unproject positions back to lat/lng.

Member point lists are **not** built during the pass. `PointClusterEntry.points` resolves the
member indices to `ClusterPoint` objects only when the application actually asks (a tap handler),
because materialising a 3,000-element list for a cluster nobody taps is wasted work.

### Proof

- Two points 10 px apart cluster; 500 px apart do not.
- The same dataset clustered at the same zoom from five different pan positions produces
  identical cluster ids, counts and positions (D4 + D5 proven together — this is the headline test).
- Zoom progression: as zoom increases 4 → 18, cluster count rises monotonically and total
  represented point count is conserved at every step (nothing lost, nothing duplicated).
- Every input point appears in exactly one output item.
- Degenerate cases: empty dataset, one point, 10,000 points at identical coordinates, points at
  ±85° latitude, viewport across the antimeridian.
- Benchmark: cluster time at 1k / 10k / 20k / 40k, tracked in `benchmark/results.md`.
  Target: **< 5 ms** for 40,000 points with ~2,000 visible.

**🚦 Review gate 4 — PASSED.** 121 tests green, `flutter analyze` clean.

Measured against the < 5 ms target for 40,000 points (`benchmark/clustering_results.md`):

| 40,000 points | visible | markers | clustering |
|---|---:|---:|---:|
| city (z13) | 1,269 | 539 | **276 µs** |
| region (z9) | 2,434 | 18 | 95 µs |
| continent (z5) | 11,660 | 319 | 510 µs |
| whole map (z1) | 40,000 | 20 | 1.22 ms |

Roughly eighteen times inside budget in the target case.

Three of the phase's tests initially failed on **wrong test assumptions rather than engine bugs**,
and correcting them was worth more than the tests would have been had they passed:

* *"a larger radius merges what a smaller one separates"* — the chosen pair straddled an absolute
  cell boundary, which is the documented cost of grid clustering, not a defect. Replaced with a
  statistical check across five radii, plus a test that **documents** the boundary trade-off
  explicitly.
* *"clusters break apart as zoom increases"* — total marker count is not monotonic in zoom, because
  the padded region shrinks as cells shrink. Rewritten to count markers over a *fixed patch of map*,
  which is the comparable quantity.
* *"positions do not drift"* — this one found a real gap, and produced D10.

---

## Phase 5 — Marker budget

### Concept

Even a fast algorithm can hand Google Maps 3,000 markers. The native SDK then has to allocate,
position and draw 3,000 views — and *that* becomes the bottleneck, not our clustering. So the
package caps how many markers it will ever emit.

**Strategy: adaptive radius.** If a pass produces more items than the budget, re-run with a larger
cell size and try again. Growing the cell merges more points, so the count falls fast — each 1.5×
growth roughly halves the item count. Cap at 4 attempts, then hard-truncate keeping the largest
clusters (with a documented warning) so we can never loop.

This is preferred over simply truncating the first result, because truncation drops real data off
the map, whereas a larger radius still represents every point — just more coarsely.

### Design

| Class | Responsibility |
|---|---|
| `MarkerBudgetPolicy` (abstract) | `apply<T>({engine, dataset, index, viewport, configuration})`. Owns the whole clustering call rather than post-processing a result, because the way to reduce the marker count is to cluster again, not to edit output. |
| `AdaptiveRadiusBudgetPolicy` | The growth loop. `growthFactor` (1.5), `maximumAttempts` (4), then bounded truncation. |
| `UnlimitedBudgetPolicy` | Runs the engine once. For benchmarking, and for callers who want the radius respected exactly. |

### Proof

- 40,000 dense points with a budget of 60 yields ≤ 60 markers, and the sum of all `pointCount`
  values still equals the visible point count — nothing is lost when the radius grows.
- Truncation is exercised by forcing `maximumAttempts: 0`, because provoking it with realistic data
  proved difficult. It keeps the largest clusters, preserves the engine's canonical order among the
  survivors, breaks size ties by id so it is deterministic, and sets `wasTruncated`.
- A hostile case — 30,000 evenly spread points, budget of 1 — terminates rather than spinning.

**🚦 Review gate 5 — PASSED.** 134 tests green, `flutter analyze` clean.

| 40,000 points | budget | markers | radius | cost |
|---|---:|---:|---:|---:|
| uncapped | — | 539 | 120px | 288 µs |
| capped | 400 | 288 | 180px | 462 µs |
| capped | 200 | 146 | 270px | 598 µs |
| capped | 100 | 69 | 405px | 677 µs |
| capped | 50 | 34 | 608px | 742 µs |

The policy overshoots deliberately: asking for at most 400 markers yields 288, because the radius
grows in fixed 1.5× steps and one step past the threshold merges more than strictly necessary.
Converging exactly would need a search costing more passes than the overshoot costs in detail.
No result in the table was truncated.

---

## Phase 6 — Diffing and marker lifecycle

### Concept

`google_maps_flutter` takes a `Set<Marker>` and diffs it internally by `MarkerId`. So why diff
ourselves? Because the expensive part is not the set comparison — it is **building the `Marker`
objects and their `BitmapDescriptor` icons**. Rendering a cluster bubble is a `dart:ui` canvas
draw plus a PNG encode; doing that for 400 markers on every camera idle is what actually costs
frames.

So the diff exists to answer: *which icons and `Marker` objects can I reuse verbatim from the last
frame?* Stable ids (Phase 4) are what make this possible — a cluster keeps its id as long as the
zoom band and cell are unchanged, which under D4/D6 means it survives all panning.

### Design

| Class | Responsibility |
|---|---|
| `ClusterDiff<T>` | `added`, `removed`, `updated`, `unchanged`, plus `reuseRatio` and `changedCount`. |
| `ChangedClusterEntry<T>` | An entry present in both frames but altered: carries `previous` and `current`, with `hasCountChanged` / `hasMoved`. |
| `ClusterDiffCalculator` | `calculateDifference({required current, previous})`. A null `previous` means everything is new. |
| `ClusterMarkerBuilder.applyDiff` | Builds only what changed, handing back the previous frame's marker objects for the rest. Pulled forward from Phase 8 so the diff is actually exercised rather than merely computed. |

### Proof

- Panning → `unchanged` dominates; `updated` is empty, because panning alone must not change any
  entry's size or position.
- Zoom band change → most entries are new; staying inside a band changes nothing.
- Data change → a cluster that grew is reported as `updated`, keeping its id, rather than as a
  remove-plus-add.
- **Losslessness, over four different camera changes:** `added + unchanged + updated` reconstructs
  the new frame's ids exactly, `removed + unchanged + updated` accounts for the whole old frame, and
  no entry appears in two buckets.
- `applyDiff` hands back objects that are `identical()` to the previous frame's markers, consults
  the icon cache zero times for an unchanged frame, and still produces exactly the marker set a full
  rebuild would.

**🚦 Review gate 6 — PASSED.** 185 tests green, `flutter analyze` clean.

### Panning turns out to be free, not merely cheap

From `benchmark/diff_results.md` — 40,000 points, starting at a London viewport at zoom 12:

| camera change | markers | reused | rebuilt | reuse |
|:--|---:|---:|---:|---:|
| no movement | 168 | 168 | 0 | 100% |
| pan 1% of viewport | 168 | 168 | 0 | 100% |
| pan 10% of viewport | 168 | 168 | 0 | 100% |
| pan 50% of viewport | 152 | 152 | 0 | 100% |
| zoom 12.0 → 12.2 (same band) | 168 | 168 | 0 | 100% |
| zoom 12.0 → 12.5 (new band) | 326 | 1 | 325 | 0.3% |
| zoom 12.0 → 14.0 (new band) | 973 | 3 | 970 | 0.3% |

Not one marker is rebuilt while panning, even across half a viewport. This is the combined payoff of
three earlier decisions, and any one of them missing would fill this table with rebuilds:

* **D4** — the grid is anchored to the map, so panning cannot change which points share a cell.
* **D6** — zoom is quantized, so a small zoom change does not rescale the grid.
* **D10** — the engine reads a cell further out than it draws, so positions never shift.

Crossing a zoom band replaces the frame, and should: a new band is a new grid, so those clusters
genuinely are different objects. That is the moment the Phase 7 icon cache earns its keep instead.

The diff costs about 0.1 µs per marker — 18 µs for a 168-marker frame, under a tenth of a percent of
a 16 ms budget, paid once per camera event rather than per marker.

---

## Phase 7 — Icon rendering and caching

### Concept

A cluster icon is a circle with a number in it. Producing one means: `PictureRecorder` →
`Canvas` draw → `Picture.toImage()` → `toByteData(png)` → `BitmapDescriptor.bytes(...)`. That is
milliseconds, not microseconds, and it is all on the UI isolate.

**Caching by bucket, not by exact count.** A cluster of 47 and a cluster of 52 do not need
different artwork if they render as "47" and "52" in the same size bubble — but they *do* need
different text. What is shareable is the *style*: size and colour tier. So the cache key is
`(countBucket, styleTier, devicePixelRatio)` and the label is drawn per icon. In practice bucketed
sizing (1–9, 10–99, 100–999, 1000+) means a typical frame needs 4 distinct bubble sizes, and only
the numeral differs — so a second-level cache keyed on the exact count string gets very high hit
rates during panning.

### Design

| Class | Responsibility |
|---|---|
| `ClusterIconStyle` | Tiers (size + colour bands), border, halo, font, and a `labelFormatter`. A plain value, so it compares by equality and can form part of a cache key. |
| `ClusterIconTier` | One size/colour band, applied at or above a point count. |
| `ClusterIconPainter` (abstract) | `Future<Uint8List> paintClusterIcon(...)` — PNG bytes. An interface so the cache can wrap it and tests can *count* drawings. |
| `BubbleClusterIconPainter` | Filled circle, ring, soft halo, centred count. |
| `ClusterIconCache` | Bounded LRU over `Future<BitmapDescriptor>`, with `hitCount`/`missCount`. |
| `ClusterMarkerBuilder<T>` (abstract) | `Future<Set<Marker>> buildMarkers(entries, devicePixelRatio:)`. The application's extension point. |
| `DefaultClusterMarkerBuilder<T>` | Built-in look, plus `onClusterTap` / `onPointTap`. |

Two label formatters ship: `exactClusterLabel` writes the number, `roundedClusterLabel` writes
`20+` / `1K+`. The second exists purely for cache economy — every count from 1 to 5,000 collapses
onto fewer than 20 labels, so a frame of wildly varying clusters needs only that many drawings.

### Proof

- The painter produces a decodable PNG (magic number checked), sized correctly per tier and scaled
  by device pixel ratio; bigger clusters draw bigger icons.
- **Cache proven by counting, not timing.** A fake painter records every call: 100 requests for the
  same icon issue exactly 1 drawing; a rebuilt frame issues 0; ten concurrent requests for one
  in-flight icon issue 1.
- LRU eviction drops the least *recently used*, not the oldest inserted, and never exceeds its bound.
- A failed drawing is not cached, so one transient failure does not permanently break an icon.
- Markers carry the entry's id and position; clusters are centre-anchored, points use the default pin.
- Tap callbacks hand back the entry, and a cluster tap resolves its member points.

**🚦 Review gate 7 — PASSED.** 169 tests green, `flutter analyze` clean.

**A real bug, caught by a test asserting what the docs claimed.** `tierFor` seeded its search from
`tiers.first`, so a style whose tiers were declared largest-first gave a cluster of 0 the `1000+`
tier. The doc comment already promised order-independence, so the code was wrong rather than the
test. Now it falls back to the *lowest* tier rather than the first listed.

Two testing notes worth recording:

* `flutter_test` draws text with a placeholder font whose glyphs are all identical boxes, so an icon
  of "1" and one of "2" encode to **byte-identical PNGs**. Comparing against an *empty* label proves
  the text is drawn without depending on glyph shapes.
* The cache caches **futures, not results**. A frame requests every icon at once; caching finished
  bytes would let ten markers wanting the same icon all miss — none has completed yet — and start ten
  identical drawings.

---

## Phase 8 — Google Maps integration

### Concept

**Camera events are a firehose.** `onCameraMove` fires on every frame of a pan or pinch —
60+ times a second. Clustering on each is pointless because the user cannot perceive the
intermediate states.

The policy:
- `onCameraMove` → throttled recompute (default every 120 ms) so panning still feels live.
- `onCameraIdle` → guaranteed final, authoritative recompute.
- Skip recompute entirely if the quantized zoom band and the viewport are unchanged since the last
  result — a stationary camera does zero work.

The controller also has to deal with `getVisibleRegion()` being **async**. It returns a `Future`,
so a naive implementation can race: two camera events in flight, the older resolving last and
overwriting newer results. Every recompute therefore carries a monotonically increasing sequence
number, and a result whose sequence is behind the latest is discarded.

### Design

| Class | Responsibility |
|---|---|
| `MapClusterController<T>` | The orchestrator, a `ChangeNotifier`. Owns dataset, index, engine, budget policy, diff and marker builder. Exposes `markers`, `latestResult`, `setPoints()`, `updateConfiguration()`, `handleCameraMove()`, `handleCameraIdle()`, `refresh()`. |
| `CameraChangeThrottle` | The timing policy, with an injectable clock. |
| `ViewportResolver` | `Future<GeoViewport?> Function()`. The controller's actual input, so it can be driven with no map at all. `attachMap` is sugar that builds one from a `GoogleMapController`. |
| `GoogleMapPlus` | A `StatefulWidget` wrapping `GoogleMap`, forwarding the commonly used parameters and keeping `devicePixelRatio` in step with the screen. |
| `ClusterTapCallback<T>` | Already delivered in Phase 7, on `DefaultClusterMarkerBuilder`. |

**A `Timer`-free throttle.** The obvious implementation debounces on the trailing edge, but Google
Maps already supplies the trailing edge — `onCameraIdle` always fires once movement stops. So the
throttle is a rate limiter comparing against a clock, with no scheduling of its own. That makes it
testable with a fake clock, and means a controller cannot leak a pending timer when disposed
mid-gesture.

Both a **widget** path (drop-in, easy) and a **controller-only** path (bring your own `GoogleMap`)
are supported, because forcing a wrapper widget on an app that already has a heavily-customised
`GoogleMap` is exactly the "tightly coupled" failure the project description calls out.

### Proof

- Fake-clock test: 60 camera moves over one simulated second yield 7–9 recomputes, not 60. Idle
  always recomputes regardless of what the throttle skipped.
- **Out-of-order resolution:** a fake viewport source holds two passes in flight and completes them
  in reverse order. The stale pass is discarded and only the newest notifies.
- Identical camera position twice → the second event publishes nothing and notifies nobody.
- A dataset change rebuilds every marker; panning reuses every one.
- `dispose()` invalidates in-flight passes; a pass resolving afterwards never notifies, and camera
  events after disposal are harmless.

**🚦 Review gate 8 — PASSED.** 208 tests green, `flutter analyze` clean.

### A weaker test than I thought

The Phase 6 and Phase 8 reuse tests used `Set<Marker>.contains` to count reused markers. `Marker`
overrides `==` **by value**, so that check passes just as happily when every marker has been rebuilt
from scratch — it was asserting far less than it appeared to.

It surfaced because a dataset-change test also reused the same generator seed, so the "new" data was
identical and the rebuilt markers compared equal. Both faults are fixed: reuse is now counted with
`identical()`, and the dataset-change test uses a different seed. The panning claim is genuinely
proven at controller level now, rather than merely appearing to be.

### The widget is not unit tested, deliberately

`GoogleMap` creates a platform view, which a unit test cannot instantiate. Testing the widget would
mean mocking an entire platform channel to prove that a listener is attached and detached.

All the behaviour worth testing lives in `MapClusterController`, which is fully covered because
`ViewportResolver` lets it run with no map at all. The widget is a wiring layer, and Phase 9's
example app is where it gets exercised against a real map.

---

## Phase 9 — Example app

An `example/` Flutter app that is a test bench rather than a showcase — built so the decisions in
the package can be *seen* rather than read about.

- Dataset chips: 1k / 10k / 20k / 40k / 100k, generated deterministically from a fixed seed so
  switching away and back gives an identical map and the numbers stay comparable. Points clump
  around 27 real cities with a sparse rural background, including two either side of the
  antimeridian.
- Metrics overlay: `points → markers drawn` as the headline pair, plus points in range, clustering
  duration, real zoom against quantized band, the radius actually applied after any budget
  widening, and **real frame times** read from `SchedulerBinding.addTimingsCallback`.
- Live controls for `clusterRadiusPixels`, `maximumMarkerCount`, `zoomQuantizationStep` and
  `minimumPointsPerCluster`, each with a line explaining what to watch when you drag it.
- Cluster tap → a bottom sheet listing the actual `Store` objects, resolved on tap rather than
  during clustering, with a zoom-in action.
- API keys wired for both platforms — Android via a Gradle property so no key is ever committed,
  iOS via `AppDelegate`. A keyless build still runs, showing an empty map with a working overlay.

**🚦 Review gate 9 — PASSED.** 208 tests green, `flutter analyze` clean in both the package and the
example, and `flutter build bundle` compiles the example against the real plugin.

**Using the API found a gap in it.** `GoogleMapPlus` consumed `onCameraMove` for the controller and
never forwarded it, so an application could not observe the live zoom — which the overlay needs in
order to show real zoom against quantized band. Added as a passthrough, documented as un-throttled
so callers know to keep the work cheap. That is exactly what this phase is for: the first code
written *against* the package rather than inside it.

**Not verified on a device.** The example compiles and its Dart is exercised, but running it needs a
Maps API key and a device or simulator, neither of which is available here. Frame timings, gesture
smoothness and the visual behaviour of the icons remain unconfirmed by me.

---

## Phase 10 — Background computation

### Concept

Everything so far runs on the UI isolate. At 40,000 points with a good index that is fine
(sub-5 ms). It stops being fine at 200,000+, or on low-end hardware.

Because the core is pure Dart with no Flutter dependency (D1) and its inputs are typed arrays (D3),
moving it to an isolate is a *wrapper*, not a rewrite. `Float64List` can be transferred to an
isolate with zero copying via `TransferableTypedData`.

### Design

| Class | Responsibility |
|---|---|
| `ClusteringRunner<T>` (abstract) | `Future<ClusteringResult<T>> run({dataset, viewport, configuration})`, plus `dispose()`. |
| `SynchronousClusteringRunner<T>` | Calls the engine directly, keeping the spatial index between calls. The default. |
| `IsolateClusteringRunner<T>` | A long-lived worker. Coordinates go over once; afterwards only viewports cross. `warmUp()` pays the spawn cost at a quiet moment. |
| `ClusterLayout` | The wire format: positions, sizes and *indices*, all typed arrays. `fromResult` flattens, `bindTo` rebuilds. |
| `ClusterDataset.forGeometry` | A dataset of coordinates with no point objects behind it. What the worker holds. |

### The worker never sees `T`

A `PointClusterEntry` holds a reference to its dataset so it can resolve members lazily. Sending one
would drag the whole dataset with it — every point, every application object, copied back on every
camera change, costing far more than the clustering it was meant to move.

So the geometry travels and the data does not. The worker answers in **indices**; the caller already
holds the dataset those indices point into, and rebinds them.

That has a consequence worth stating plainly: because the worker deals only in coordinates and
indices, **it never sees the application's type at all**. No serialisability requirement is placed on
what callers put in their points, no registration, nothing.

The dataset is sent **once**, not per frame — sending 40,000 points on every camera move would cost
more than the clustering it replaces.

### Proof

- **Differential test:** the isolate must not merely be close to the synchronous runner but
  identical — same entry ids, counts and positions — across five viewports including one spanning
  the antimeridian.
- Members resolve to the *caller's* objects, never the worker's placeholders.
- Layout round-trip is lossless at five zoom levels, for empty results, and for truncated ones.
- Lifecycle: lazy start, `warmUp()`, concurrent requests all resolving to the right answers,
  disposal killing the isolate, use-after-dispose failing loudly, double disposal harmless.

**🚦 Review gate 10 — PASSED.** 222 tests green, `flutter analyze` clean.

### The measurements argue against using it

| points | markers | sync (blocks UI) | isolate latency | isolate UI cost |
|---:|---:|---:|---:|---:|
| 10,000 | 147 | 64 µs | 107 µs | 25 µs |
| 100,000 | 170 | 177 µs | 248 µs | 39 µs |
| 500,000 | 170 | 566 µs | 826 µs | 44 µs |

Synchronous clustering takes **566 µs at half a million points** — three and a half percent of a
frame. The isolate was built for a problem that, on this hardware, does not arise, and it remains
the non-default for good reason.

Where it *does* help it helps a lot: UI cost falls 566 µs → 44 µs, and that 44 µs is roughly
constant, because it depends on the marker count rather than the dataset size. The realistic case is
low-end hardware five to ten times slower, where 566 µs becomes 3–6 ms and is felt during a gesture.

### Handing the dataset over cost 73 ms, and now costs 5.5 ms

The first version rebuilt every point object in the worker and re-ran the projection. Two changes
cut it thirteenfold at 500,000 points: coordinates are sent **already projected**, and the worker
holds **coordinates only**, via `ClusterDataset.forGeometry`.

### A half-applied refactor produced a silent wrong answer

While making that change, one edit script failed partway through, so the *worker* was updated to read
projected coordinates while the *sender* still transmitted degrees. Latitudes of 51.5 against a
`[0,1]` space match nothing, so every result came back empty — no crash, no error, just an empty map
and an impossible 3 µs round trip in the benchmark.

The differential test caught it on the next run. Worth recording as the reason that test exists: an
isolate that silently returns nothing is exactly the failure a plausibility check would wave through.

---

## Phase 11 — Documentation, benchmarks, release polish

- `README.md`: what it is, both integration paths, tap handling, a benchmark table, the full
  configuration reference, appearance customisation, the core-only import, and the pipeline in
  outline.
- `doc/architecture.md` — 12 sections, the written form of the brief's "what we want to learn":
  how Google Maps represents the world, Web Mercator and why the poles are missing, map space
  against pixel space, typed-array storage, the antimeridian, spatial indexing, why grid clustering
  beats pairwise distance, the three decisions that make it stable, the marker budget, diffing and
  icon caching, camera throttling and the async race, and the core/Flutter boundary.
- Dartdoc on every public member, enforced by `public_member_api_docs` since Phase 1.
- Four benchmark harnesses with committed results: `results.md` (spatial index),
  `clustering_results.md`, `diff_results.md`, `isolate_results.md`.
- `CHANGELOG.md` written against what actually shipped. MIT `LICENSE`. pub.dev topics, homepage,
  repository and issue tracker set to `github.com/snbrb/google_map_plus`.
- Version set to **0.1.0** rather than 0.0.1: the API is complete and coherent, and 0.0.1 would
  understate it.

**🚦 Final review — PASSED.** 222 tests green, `flutter analyze` clean in package and example,
`dart pub publish --dry-run` reports **0 warnings**.

### What is not verified

The package has never run on a device. The example compiles and its Dart is exercised, but running
it needs a Maps API key and hardware. Frame timings under real load, gesture smoothness, and how the
cluster icons actually look at device pixel density are all unconfirmed.

Every benchmark figure comes from an Apple M-series laptop with an otherwise idle process. Low-end
hardware should be assumed five to ten times slower, and a real device is also painting and driving
the Maps SDK on the same isolate — which the numbers do not capture.

---

## Target directory layout

```
lib/
  google_map_plus.dart              # full public API (includes Google Maps rendering)
  google_map_plus_core.dart         # pure-Dart clustering API only
  src/
    core/                           # NO flutter, NO google_maps_flutter — enforced by test
      models/
        cluster_point.dart
        geo_coordinate.dart
        geo_viewport.dart
        map_bounds.dart
        map_position.dart
        cluster_entry.dart
        clustering_result.dart
      projection/
        map_projection.dart
        web_mercator_projection.dart
      viewport/
        viewport_padding_calculator.dart
        viewport_point_filter.dart
      dataset/
        cluster_dataset.dart
        spatial_point_index.dart
        linear_point_index.dart
        uniform_grid_point_index.dart
        spatial_index_selector.dart
      clustering/
        clustering_configuration.dart
        clustering_engine.dart
        grid_clustering_engine.dart
        marker_budget_policy.dart
      diffing/
        cluster_diff.dart
        cluster_diff_calculator.dart
      runner/
        clustering_runner.dart
        synchronous_clustering_runner.dart
        isolate_clustering_runner.dart
    maps/                           # Flutter + Google Maps only
      rendering/
        cluster_icon_cache.dart
        cluster_icon_painter.dart
        cluster_icon_style.dart
        cluster_marker_builder.dart
      controller/
        camera_change_throttle.dart
        map_cluster_controller.dart
      widget/
        google_map_plus_widget.dart
test/          # mirrors lib/src
benchmark/
example/
doc/
```

---

## Phase summary

| Phase | Deliverable | Depends on |
|---|---|---|
| 1 | Projection + coordinate system + architecture guardrail | — |
| 2 | Viewport, padding, antimeridian filtering | 1 |
| 3 | Dataset + spatial index (benchmarked) | 1, 2 |
| 4 | **Grid clustering engine** | 1–3 |
| 5 | Marker budget | 4 |
| 6 | Diffing / lifecycle | 4 |
| 7 | Icon rendering + cache | — (parallel with 4–6) |
| 8 | Google Maps controller + widget | 4–7 |
| 9 | Example app / test bench | 8 |
| 10 | Isolate runner | 4, 9 |
| 11 | Docs, benchmarks, release | all |

---

## Open questions for review

1. ~~**Naming of the sealed result type.**~~ Settled in D8: `ClusterEntry` / `SinglePointEntry` /
   `PointClusterEntry`.
2. **Widget name** — `GoogleMapPlus` (matches the package) or `ClusteredGoogleMap`
   (more descriptive of what it does)?
3. **Default clustering radius** — 120 px is a common choice; do you want tighter (80) or
   looser (150) as the out-of-the-box feel?
4. **`google_maps_flutter` as a hard dependency** — this plan assumes yes, with the core kept
   import-clean so it stays optional in spirit. Confirm that is acceptable rather than splitting
   into two published packages.
5. ~~**Minimum Flutter/Dart SDK.**~~ Settled in Phase 1: widened from the scaffold's `^3.12.0` to
   `sdk: ^3.6.0` / `flutter: >=3.27.0` (Dec 2024), which is the floor
   `google_maps_flutter: ^2.12.0` allows. Resolution verified locally.
