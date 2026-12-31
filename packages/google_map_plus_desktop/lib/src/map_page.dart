/// The page the web view shows. `gm` is what Dart calls into.
String mapPage({required String apiKey, required String options}) {
  final key = Uri.encodeQueryComponent(apiKey);
  return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>html, body, #map { height: 100%; margin: 0; }</style>
</head>
<body>
<div id="map"></div>
<script>
const send = (type, data) => GoogleMapPlus.postMessage(JSON.stringify({type, ...data}));
const at = (latLng) => ({lat: latLng.lat(), lng: latLng.lng()});
const markers = new Map(), lines = new Map(), icons = {};
let map, info, infoId = null, moving = false, frame = 0;

const gm = {
  camera() {
    return {...at(map.getCenter()), zoom: map.getZoom()};
  },
  bounds() {
    const b = map.getBounds();
    return JSON.stringify({sw: at(b.getSouthWest()), ne: at(b.getNorthEast())});
  },
  options(o) {
    map.setOptions(o);
  },
  markers(update) {
    Object.assign(icons, update.icons);
    for (const id of update.remove) {
      markers.get(id)?.setMap(null);
      markers.delete(id);
      if (infoId === id) gm.hideInfo(id);
    }
    for (const m of [...update.add, ...update.change]) {
      let marker = markers.get(m.id);
      if (!marker) {
        marker = new google.maps.Marker({map});
        marker.addListener('click', () => {
          if (marker.data.title) gm.showInfo(marker.data.id);
          send('markerTap', {id: marker.data.id});
        });
        markers.set(m.id, marker);
      }
      const icon = m.icon ? icons[m.icon] : null;
      marker.data = m;
      marker.setOptions({
        position: {lat: m.lat, lng: m.lng},
        visible: m.visible,
        opacity: m.opacity,
        zIndex: m.z,
        icon: icon ? {
          url: icon.url,
          scaledSize: new google.maps.Size(icon.width, icon.height),
          anchor: new google.maps.Point(m.ax * icon.width, m.ay * icon.height),
        } : null,
      });
    }
  },
  polylines(update) {
    for (const id of update.remove) {
      lines.get(id)?.setMap(null);
      lines.delete(id);
    }
    for (const l of update.set) {
      let line = lines.get(l.id);
      if (!line) {
        line = new google.maps.Polyline({map});
        lines.set(l.id, line);
      }
      line.setOptions({path: l.points, strokeColor: l.color,
        strokeOpacity: l.opacity, strokeWeight: l.width, visible: l.visible});
    }
  },
  showInfo(id) {
    const marker = markers.get(id);
    if (!marker) return;
    const content = document.createElement('div');
    for (const [tag, text] of [['strong', marker.data.title], ['div', marker.data.snippet]]) {
      if (!text) continue;
      const element = document.createElement(tag);
      element.textContent = text;
      content.appendChild(element);
    }
    content.onclick = () => send('infoTap', {id});
    info.setContent(content);
    info.open(map, marker);
    infoId = id;
  },
  hideInfo(id) {
    if (infoId !== id) return;
    info.close();
    infoId = null;
  },
  isInfoShown(id) {
    return infoId === id;
  },
  move(update) {
    const [kind, a, b] = update;
    const point = (p) => ({lat: p[0], lng: p[1]});
    if (kind === 'newCameraPosition') {
      map.moveCamera({center: point(a.target), zoom: a.zoom});
    } else if (kind === 'newLatLng') {
      map.panTo(point(a));
    } else if (kind === 'newLatLngZoom') {
      map.moveCamera({center: point(a), zoom: b});
    } else if (kind === 'newLatLngBounds') {
      map.fitBounds(new google.maps.LatLngBounds(point(a[0]), point(a[1])), b);
    } else if (kind === 'scrollBy') {
      map.panBy(a, b);
    } else if (kind === 'zoomBy') {
      map.setZoom(map.getZoom() + a);
    } else if (kind === 'zoomTo') {
      map.setZoom(a);
    } else if (kind === 'zoomIn') {
      map.setZoom(map.getZoom() + 1);
    } else if (kind === 'zoomOut') {
      map.setZoom(map.getZoom() - 1);
    }
  },
};

function start() {
  map = new google.maps.Map(document.getElementById('map'), $options);
  info = new google.maps.InfoWindow();
  info.addListener('closeclick', () => infoId = null);
  map.addListener('click', (e) => {
    if (e.placeId) send('poiTap', {id: e.placeId, ...at(e.latLng)});
    else send('tap', at(e.latLng));
  });
  map.addListener('bounds_changed', () => {
    if (!moving) {
      moving = true;
      send('moveStarted', {});
    }
    if (!frame) {
      frame = requestAnimationFrame(() => {
        frame = 0;
        send('move', gm.camera());
      });
    }
  });
  map.addListener('idle', () => {
    moving = false;
    send('move', gm.camera());
    send('idle', {});
  });
  google.maps.event.addListenerOnce(map, 'idle', () => send('ready', {}));
}

function failed() {
  send('error', {message: 'The Google Maps script did not load.'});
}
window.gm_authFailure = () => send('error', {message: 'Google rejected the API key.'});
</script>
<script async onerror="failed()"
  src="https://maps.googleapis.com/maps/api/js?key=$key&loading=async&callback=start"></script>
</body>
</html>
''';
}
