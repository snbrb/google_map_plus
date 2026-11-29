# google_map_plus example

A live test bench, not a showcase. It exists so the decisions in the package can
be *seen* rather than read about: drag the cluster radius and watch the marker
count fall, turn off zoom quantization and watch clusters churn while you pinch.

## Running it

The map needs a Google Maps API key. Without one it still runs — you get an
empty grey map with the markers and the metrics overlay on top, which is enough
to exercise clustering, but not much fun.

Get a key from the [Google Cloud console](https://console.cloud.google.com/)
with **Maps SDK for Android** and/or **Maps SDK for iOS** enabled.

**Android** — pass it to Gradle, so it never lands in the repository:

```
flutter run -PMAPS_API_KEY=your-key-here
```

**iOS** — replace `YOUR_KEY_HERE` in `ios/Runner/AppDelegate.swift`.

## What to try

**Switch dataset sizes.** The chips run from 1,000 to 100,000 points. Watch the
`points → markers drawn` row at the top: at world zoom, a hundred thousand
points become a few dozen markers. That ratio is the whole package.

**Watch `clustered in`.** It stays in the hundreds of microseconds as the
dataset grows by two orders of magnitude, because the work scales with what is
*visible*, not with what exists. `in range` shows how many points the viewport
filter let through.

**Compare `zoom` against `band`.** The band is the quantized zoom the grid is
actually built for. Pinch slowly and watch the zoom move continuously while the
band holds still — that is what stops clusters churning on every frame.

**Turn zoom quantization off.** Set it to `off` under *Tune* and pinch again.
The grid now rescales continuously and clusters re-form constantly. Turn it back
to `0.5` to feel the difference.

**Enable the marker budget.** Zoom into a city so the marker count climbs, then
switch the budget on and drag it down. The `radius used` readout shows the
package widening the radius to fit — no marker is ever dropped unless widening
fails, and if it does the overlay says so.

**Pan around.** The frame timings should barely move. Panning reuses every
marker object from the previous frame, because the clustering grid is anchored
to the map rather than to the viewport.

**Tap a cluster.** The sheet lists the actual `Store` objects the cluster stands
for. Those are resolved on tap, never during clustering.

## What the overlay means

| field | meaning |
|---|---|
| `points` | how many are in the dataset |
| `markers drawn` | how many the map was handed |
| `in range` | points inside the processed region — the visible area plus a margin |
| `clustered in` | how long the clustering pass took |
| `zoom / band` | the camera's real zoom, and the quantized zoom the grid uses |
| `radius used` | the clustering radius actually applied, after any budget widening |
| `frame median` / `frame worst` | real frame times from the engine, over the last 60 frames |
