import 'dart:math' as math;

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/models/map_position.dart';
import '../../core/projection/web_mercator_projection.dart';

/// Identifies the spot a position is on, to within about a metre.
///
/// Markers on the same spot cannot be told apart by zooming in.
(int, int) spotOf(LatLng position) =>
    ((position.latitude * 1e5).round(), (position.longitude * 1e5).round());

/// Whether every one of [markers] is on the same spot.
bool shareASpot(List<Marker> markers) {
  final spot = spotOf(markers.first.position);
  return markers.every((marker) => spotOf(marker.position) == spot);
}

/// Where to draw [count] markers so that each can be tapped, around [centre].
///
/// A few go in a circle; more go in a spiral, which stays compact. Distances are
/// in screen pixels at [zoom].
List<LatLng> spreadAround(LatLng centre, int count, double zoom) {
  const projection = WebMercatorProjection();
  const spacing = 40.0;
  const largestCircle = 8;

  final origin = projection.toMapPosition(centre.latitude, centre.longitude);
  final mapSize = projection.mapSizeInPixels(zoom);

  LatLng at(double radius, double angle) {
    final spread = projection.toGeoCoordinate(
      MapPosition(
        origin.x + radius * math.cos(angle) / mapSize,
        origin.y + radius * math.sin(angle) / mapSize,
      ),
    );
    return LatLng(spread.latitude, spread.longitude);
  }

  if (count <= largestCircle) {
    final radius = math.max(50.0, count * spacing / (2 * math.pi));
    return <LatLng>[
      for (var i = 0; i < count; i++)
        at(radius, 2 * math.pi * i / count - math.pi / 2),
    ];
  }

  final positions = <LatLng>[];
  var angle = 0.0;
  var radius = 40.0;
  for (var i = 0; i < count; i++) {
    positions.add(at(radius, angle));
    angle += spacing / radius;
    radius += spacing * spacing / (2 * math.pi * radius);
  }
  return positions;
}
