# google_map_plus_desktop

Desktop support for [google_map_plus](../../). The map is the Google Maps
JavaScript API in a web view, plugged in underneath `google_maps_flutter`, so
app code does not change.

**A prototype.** macOS only, and not published.

## Setup

1. Add the package next to `google_map_plus`. It registers itself.
2. Pass an API key with the Maps JavaScript API enabled:
   `flutter run -d macos --dart-define=GOOGLE_MAPS_API_KEY=your-key`
3. Allow outgoing connections: add `com.apple.security.network.client` to
   `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`.

## What works

Markers (default and byte icons), info windows, polylines, marker and map taps,
camera moves and queries, map type, zoom limits and map styles.

Not yet: polygons, circles, heatmaps, tile and ground overlays, marker
dragging, long press, asset icons, snapshots.
