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
const markers = new Map(), icons = {};
const shapes = {polyline: new Map(), polygon: new Map(), circle: new Map()};
const kinds = {polyline: 'Polyline', polygon: 'Polygon', circle: 'Circle'};
let press = 0, pressed = false;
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
        for (const [event, type] of [['dragstart', 'dragStart'], ['drag', 'drag'], ['dragend', 'dragEnd']]) {
          marker.addListener(event, (e) => send(type, {id: marker.data.id, ...at(e.latLng)}));
        }
        markers.set(m.id, marker);
      }
      const icon = m.icon ? icons[m.icon] : null;
      marker.data = m;
      marker.setOptions({
        position: {lat: m.lat, lng: m.lng},
        visible: m.visible,
        draggable: m.draggable,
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
  shapes(kind, update) {
    const all = shapes[kind];
    for (const id of update.remove) {
      all.get(id)?.setMap(null);
      all.delete(id);
    }
    for (const s of update.set) {
      let shape = all.get(s.id);
      if (!shape) {
        shape = new google.maps[kinds[kind]]({map});
        shape.addListener('click', () => send(kind + 'Tap', {id: s.id}));
        all.set(s.id, shape);
      }
      shape.setOptions(s.options);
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
  // The JavaScript API has no long press: a held button or a right click is one.
  const release = () => clearTimeout(press);
  map.addListener('mousedown', (e) => {
    release();
    pressed = false;
    press = setTimeout(() => {
      pressed = true;
      send('longPress', at(e.latLng));
    }, 500);
  });
  for (const event of ['mouseup', 'dragstart', 'bounds_changed']) {
    map.addListener(event, release);
  }
  map.addListener('contextmenu', (e) => {
    release();
    send('longPress', at(e.latLng));
  });
  map.addListener('click', (e) => {
    if (pressed) {
      pressed = false;
      return;
    }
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
