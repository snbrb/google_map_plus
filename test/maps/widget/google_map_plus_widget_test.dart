import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_map_plus/google_map_plus.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    show GoogleMapsFlutterPlatform;

import '../../support/fake_maps_platform.dart';

const _camera = CameraPosition(target: LatLng(51.5, -0.1), zoom: 11);

Marker _marker(String id, {double lat = 51.5, double lng = -0.1}) =>
    Marker(markerId: MarkerId(id), position: LatLng(lat, lng));

/// Two markers on top of each other, and one well away from them.
Set<Marker> _sample() => <Marker>{
  _marker('a'),
  _marker('b', lat: 51.5001),
  _marker('far', lat: 51.45, lng: -0.25),
};

void main() {
  late FakeMapsPlatform platform;

  setUp(() {
    platform = FakeMapsPlatform();
    GoogleMapsFlutterPlatform.instance = platform;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      // Icons are drawn by the engine, which needs real time to answer.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(WidgetTester tester, Widget map) async {
    await tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: map),
    );
    await settle(tester);
  }

  Iterable<Marker> clusters() => platform.markers.values.where(
    (m) => m.markerId.value.startsWith('gmap_plus_cluster:'),
  );

  testWidgets('clusters close markers and keeps lone ones untouched', (
    tester,
  ) async {
    final markers = _sample();
    await show(
      tester,
      GoogleMapPlus(initialCameraPosition: _camera, markers: markers),
    );

    expect(clusters(), hasLength(1));
    expect(platform.markers, hasLength(2));
    expect(
      platform.markers[const MarkerId('far')],
      markers.firstWhere((m) => m.markerId.value == 'far'),
    );
  });

  testWidgets('works with no markers at all', (tester) async {
    await show(tester, const GoogleMapPlus(initialCameraPosition: _camera));

    expect(platform.markers, isEmpty);
  });

  testWidgets('follows markers being added and removed', (tester) async {
    await show(
      tester,
      GoogleMapPlus(initialCameraPosition: _camera, markers: _sample()),
    );
    await show(
      tester,
      GoogleMapPlus(
        initialCameraPosition: _camera,
        markers: <Marker>{_marker('a')},
      ),
    );

    expect(platform.markers.keys, <MarkerId>[const MarkerId('a')]);
  });

  testWidgets('notices a set that was mutated in place', (tester) async {
    final markers = <Marker>{_marker('a')};
    Widget map() =>
        GoogleMapPlus(initialCameraPosition: _camera, markers: markers);
    await show(tester, map());

    markers.add(_marker('far', lat: 51.45, lng: -0.25));
    await show(tester, map());

    expect(platform.markers, hasLength(2));
  });

  testWidgets('always uses the latest callbacks of a lone marker', (
    tester,
  ) async {
    var tapped = '';
    Widget map(String value) => GoogleMapPlus(
      initialCameraPosition: _camera,
      markers: <Marker>{
        _marker('a').copyWith(onTapParam: () => tapped = value),
      },
    );
    await show(tester, map('old'));
    await show(tester, map('new'));

    final drawn = tester.widget<GoogleMap>(find.byType(GoogleMap)).markers;
    drawn.single.onTap!();
    expect(tapped, 'new');
  });

  testWidgets('never clusters draggable markers', (tester) async {
    await show(
      tester,
      GoogleMapPlus(
        initialCameraPosition: _camera,
        markers: <Marker>{
          _marker('a').copyWith(draggableParam: true),
          _marker('b').copyWith(draggableParam: true),
        },
      ),
    );

    expect(clusters(), isEmpty);
    expect(platform.markers, hasLength(2));
  });

  testWidgets('tapping a cluster zooms in', (tester) async {
    await show(
      tester,
      GoogleMapPlus(initialCameraPosition: _camera, markers: _sample()),
    );

    clusters().single.onTap!();
    await tester.pump();

    expect(platform.animations, hasLength(1));
  });

  testWidgets('onClusterTap replaces the zoom and receives the markers', (
    tester,
  ) async {
    var received = <String>[];
    await show(
      tester,
      GoogleMapPlus(
        initialCameraPosition: _camera,
        markers: _sample(),
        onClusterTap: (_, markers) =>
            received = markers.map((m) => m.markerId.value).toList()..sort(),
      ),
    );

    clusters().single.onTap!();

    expect(received, <String>['a', 'b']);
    expect(platform.animations, isEmpty);
  });

  testWidgets('applies a new clustering configuration', (tester) async {
    Widget map(ClusteringConfiguration clustering) => GoogleMapPlus(
      initialCameraPosition: _camera,
      markers: _sample(),
      clustering: clustering,
    );
    await show(tester, map(const ClusteringConfiguration()));
    await show(
      tester,
      map(const ClusteringConfiguration(maximumClusterZoom: 10)),
    );

    expect(clusters(), isEmpty);
    expect(platform.markers, hasLength(3));
  });

  testWidgets('draws once a map that started unlaid out is ready', (
    tester,
  ) async {
    final ready = platform.region;
    platform.region = LatLngBounds(
      southwest: const LatLng(0, 0),
      northeast: const LatLng(0, 0),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GoogleMapPlus(
          initialCameraPosition: _camera,
          markers: _sample(),
        ),
      ),
    );
    await tester.pump();
    expect(platform.markers, isEmpty);

    platform.region = ready;
    await settle(tester);

    expect(platform.markers, hasLength(2));
  });

  testWidgets('forwards camera idle to the caller', (tester) async {
    var idles = 0;
    await show(
      tester,
      GoogleMapPlus(
        initialCameraPosition: _camera,
        onCameraIdle: () => idles++,
      ),
    );

    platform.sendCameraIdle();
    await tester.pump();

    expect(idles, 1);
  });

  testWidgets('attaches a controller swapped in later', (tester) async {
    MapClusterController<Object?> controller(String id) =>
        MapClusterController<Object?>(
          points: <ClusterPoint<Object?>>[
            ClusterPoint<Object?>(id: id, latitude: 51.5, longitude: -0.1),
          ],
        );
    final first = controller('first');
    final second = controller('second');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    Widget map(MapClusterController<Object?> c) =>
        GoogleMapPlus.controlled(controller: c, initialCameraPosition: _camera);

    await show(tester, map(first));
    await show(tester, map(second));

    expect(platform.markers.keys, <MarkerId>[const MarkerId('p:second')]);
  });

  testWidgets('forwards point of interest taps', (tester) async {
    void onTap(PointOfInterestId id) {}
    await show(
      tester,
      GoogleMapPlus(
        initialCameraPosition: _camera,
        onPointOfInterestTap: onTap,
      ),
    );

    final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
    expect(map.onPointOfInterestTap, onTap);
  });

  group('markers on one spot', () {
    Set<Marker> stack() => <Marker>{_marker('a'), _marker('b'), _marker('c')};

    Set<Marker> drawn(WidgetTester tester) =>
        tester.widget<GoogleMap>(find.byType(GoogleMap)).markers;

    Future<void> spread(WidgetTester tester) async {
      drawn(tester).single.onTap!();
      await settle(tester);
    }

    testWidgets('spread out when their bubble is tapped', (tester) async {
      await show(
        tester,
        GoogleMapPlus(initialCameraPosition: _camera, markers: stack()),
      );
      await spread(tester);

      expect(platform.animations, isEmpty);
      expect(
        drawn(tester).map((m) => m.markerId.value),
        unorderedEquals(<String>['a', 'b', 'c']),
      );
      expect(drawn(tester).map((m) => m.position).toSet(), hasLength(3));
      final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
      expect(map.polylines, hasLength(3));
    });

    testWidgets('collapse when the map is tapped', (tester) async {
      var taps = 0;
      await show(
        tester,
        GoogleMapPlus(
          initialCameraPosition: _camera,
          markers: stack(),
          onTap: (_) => taps++,
        ),
      );
      await spread(tester);

      final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
      map.onTap!(const LatLng(0, 0));
      await settle(tester);

      expect(taps, 1);
      expect(clusters(), hasLength(1));
      expect(drawn(tester), hasLength(1));
    });

    testWidgets('collapse when the zoom changes', (tester) async {
      await show(
        tester,
        GoogleMapPlus(initialCameraPosition: _camera, markers: stack()),
      );
      await spread(tester);

      final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
      map.onCameraMove!(
        const CameraPosition(target: LatLng(51.5, -0.1), zoom: 13),
      );
      await settle(tester);

      expect(drawn(tester), hasLength(1));
    });

    testWidgets('keep a bubble where clustering has stopped', (tester) async {
      await show(
        tester,
        GoogleMapPlus(
          initialCameraPosition: _camera,
          markers: stack(),
          clustering: const ClusteringConfiguration(maximumClusterZoom: 10),
        ),
      );

      expect(clusters(), hasLength(1));
      await spread(tester);
      expect(drawn(tester), hasLength(3));
    });

    testWidgets('go to onClusterTap when it is given', (tester) async {
      var received = 0;
      await show(
        tester,
        GoogleMapPlus(
          initialCameraPosition: _camera,
          markers: stack(),
          onClusterTap: (_, markers) => received = markers.length,
        ),
      );
      await spread(tester);

      expect(received, 3);
      expect(drawn(tester), hasLength(1));
    });
  });

  group('splitting and merging', () {
    // Two markers about 300 m apart: one bubble at zoom 11, two pins at 16.
    Set<Marker> pair() => <Marker>{_marker('a'), _marker('b', lat: 51.503)};

    Set<Marker> drawn(WidgetTester tester) =>
        tester.widget<GoogleMap>(find.byType(GoogleMap)).markers;

    /// Changes zoom and stops part of the way through any slide.
    Future<void> zoomTo(WidgetTester tester, double zoom) async {
      final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
      map.onCameraMove!(
        CameraPosition(target: const LatLng(51.5, -0.1), zoom: zoom),
      );
      map.onCameraIdle!();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }

    double latitudeOf(WidgetTester tester, String id) => drawn(
      tester,
    ).singleWhere((m) => m.markerId.value == id).position.latitude;

    testWidgets('slides pins out of a splitting cluster', (tester) async {
      await show(
        tester,
        GoogleMapPlus(initialCameraPosition: _camera, markers: pair()),
      );

      await zoomTo(tester, 16);
      expect(latitudeOf(tester, 'b'), inExclusiveRange(51.5015, 51.503));

      await tester.pumpAndSettle();
      expect(latitudeOf(tester, 'b'), 51.503);
    });

    testWidgets('slides pins into a new cluster, then drops them', (
      tester,
    ) async {
      await show(
        tester,
        GoogleMapPlus(initialCameraPosition: _camera, markers: pair()),
      );
      await zoomTo(tester, 16);
      await tester.pumpAndSettle();

      await zoomTo(tester, 11);
      expect(drawn(tester), hasLength(3));
      expect(latitudeOf(tester, 'b'), inExclusiveRange(51.5015, 51.503));

      await tester.pumpAndSettle();
      expect(drawn(tester), hasLength(1));
    });

    testWidgets('can be turned off', (tester) async {
      await show(
        tester,
        GoogleMapPlus(
          initialCameraPosition: _camera,
          markers: pair(),
          animateClusters: false,
        ),
      );

      await zoomTo(tester, 16);
      expect(latitudeOf(tester, 'b'), 51.503);
    });

    testWidgets('respects reduced motion', (tester) async {
      await show(
        tester,
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: GoogleMapPlus(initialCameraPosition: _camera, markers: pair()),
        ),
      );

      await zoomTo(tester, 16);
      expect(latitudeOf(tester, 'b'), 51.503);
    });
  });
}
