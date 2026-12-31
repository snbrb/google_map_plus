import 'dart:convert';
import 'dart:ui' show Color;

import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

/// Turns marker updates into what the page's `gm.markers` expects.
///
/// An icon is sent once and referred to by key after that: cluster bubbles
/// share a few images between many markers.
class MarkerEncoder {
  final Expando<String> _keys = Expando<String>();
  final Set<String> _sent = <String>{};
  int _nextKey = 0;

  /// Encodes [updates].
  Map<String, Object?> encode(MarkerUpdates updates) {
    final icons = <String, Object?>{};
    return <String, Object?>{
      'add': [for (final m in updates.markersToAdd) _marker(m, icons)],
      'change': [for (final m in updates.markersToChange) _marker(m, icons)],
      'remove': [for (final id in updates.markerIdsToRemove) id.value],
      'icons': icons,
    };
  }

  Map<String, Object?> _marker(Marker marker, Map<String, Object?> icons) {
    return <String, Object?>{
      'id': marker.markerId.value,
      'lat': marker.position.latitude,
      'lng': marker.position.longitude,
      'visible': marker.visible,
      'draggable': marker.draggable,
      'opacity': marker.alpha,
      'z': marker.zIndexInt,
      'ax': marker.anchor.dx,
      'ay': marker.anchor.dy,
      'title': marker.infoWindow.title,
      'snippet': marker.infoWindow.snippet,
      'icon': _icon(marker.icon, icons),
    };
  }

  String? _icon(BitmapDescriptor icon, Map<String, Object?> icons) {
    if (icon is! BytesMapBitmap) {
      return null;
    }
    final key = _keys[icon.byteData] ??= 'i${_nextKey++}';
    if (_sent.add(key)) {
      // A PNG states its size in pixels at bytes 16 to 23.
      final header = icon.byteData.buffer.asByteData(
        icon.byteData.offsetInBytes,
      );
      final ratio = icon.imagePixelRatio;
      icons[key] = <String, Object?>{
        'url': 'data:image/png;base64,${base64Encode(icon.byteData)}',
        'width': icon.width ?? header.getUint32(16) / ratio,
        'height': icon.height ?? header.getUint32(20) / ratio,
      };
    }
    return key;
  }
}

/// A point as the Maps JavaScript API takes it.
Map<String, double> encodeLatLng(LatLng point) => <String, double>{
  'lat': point.latitude,
  'lng': point.longitude,
};

/// Encodes a polyline as options for the page's `gm.shapes`.
Map<String, Object?> encodePolyline(Polyline line) => <String, Object?>{
  'id': line.polylineId.value,
  'options': <String, Object?>{
    'path': [for (final point in line.points) encodeLatLng(point)],
    'strokeColor': _hex(line.color),
    'strokeOpacity': line.color.a,
    'strokeWeight': line.width,
    'geodesic': line.geodesic,
    'zIndex': line.zIndex,
    'visible': line.visible,
    'clickable': line.consumeTapEvents,
  },
};

/// Encodes a polygon as options for the page's `gm.shapes`.
Map<String, Object?> encodePolygon(Polygon polygon) => <String, Object?>{
  'id': polygon.polygonId.value,
  'options': <String, Object?>{
    'paths': [
      [for (final point in polygon.points) encodeLatLng(point)],
      // A hole has to wind the other way round from the outline.
      for (final hole in polygon.holes)
        _wound([for (final p in hole) p], !_isClockwise(polygon.points)),
    ],
    'fillColor': _hex(polygon.fillColor),
    'fillOpacity': polygon.fillColor.a,
    'strokeColor': _hex(polygon.strokeColor),
    'strokeOpacity': polygon.strokeColor.a,
    'strokeWeight': polygon.strokeWidth,
    'geodesic': polygon.geodesic,
    'zIndex': polygon.zIndex,
    'visible': polygon.visible,
    'clickable': polygon.consumeTapEvents,
  },
};

/// Encodes a circle as options for the page's `gm.shapes`.
Map<String, Object?> encodeCircle(Circle circle) => <String, Object?>{
  'id': circle.circleId.value,
  'options': <String, Object?>{
    'center': encodeLatLng(circle.center),
    'radius': circle.radius,
    'fillColor': _hex(circle.fillColor),
    'fillOpacity': circle.fillColor.a,
    'strokeColor': _hex(circle.strokeColor),
    'strokeOpacity': circle.strokeColor.a,
    'strokeWeight': circle.strokeWidth,
    'zIndex': circle.zIndex,
    'visible': circle.visible,
    'clickable': circle.consumeTapEvents,
  },
};

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

bool _isClockwise(List<LatLng> ring) {
  var area = 0.0;
  for (var i = 0; i < ring.length; i++) {
    final a = ring[i];
    final b = ring[(i + 1) % ring.length];
    area += (b.longitude - a.longitude) * (b.latitude + a.latitude);
  }
  return area > 0;
}

List<Map<String, double>> _wound(List<LatLng> ring, bool clockwise) => [
  for (final point in _isClockwise(ring) == clockwise ? ring : ring.reversed)
    encodeLatLng(point),
];
