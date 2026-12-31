import 'dart:convert';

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
