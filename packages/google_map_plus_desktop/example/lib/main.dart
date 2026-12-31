import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_map_plus/google_map_plus.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

/// `--dart-define=BENCH=true` times marker updates once the map is up.
const bool _bench = bool.fromEnvironment('BENCH');

void main() => runApp(const MaterialApp(home: DemoScreen()));

class DemoScreen extends StatefulWidget {
  const DemoScreen({super.key});

  @override
  State<DemoScreen> createState() => _DemoScreenState();
}

class _DemoScreenState extends State<DemoScreen> {
  static const LatLng _centre = LatLng(51.5074, -0.1278);

  late final Set<Marker> _markers = <Marker>{
    for (var i = 0; i < 5000; i++)
      Marker(
        markerId: MarkerId('m$i'),
        position: _near(Random(i)),
        infoWindow: InfoWindow(title: 'Marker $i'),
      ),
    for (var i = 0; i < 5; i++)
      Marker(
        markerId: MarkerId('spot$i'),
        position: _centre,
        infoWindow: InfoWindow(title: 'Same spot $i'),
      ),
  };

  static LatLng _near(Random random) => LatLng(
    _centre.latitude + (random.nextDouble() - 0.5) * 0.3,
    _centre.longitude + (random.nextDouble() - 0.5) * 0.5,
  );

  Future<void> _onMapCreated(GoogleMapController controller) async {
    debugPrint('map created; zoom ${await controller.getZoomLevel()}');
    if (!_bench) return;
    await Future<void>.delayed(const Duration(seconds: 3));
    final platform = GoogleMapsFlutterPlatform.instance;
    final mapId = controller.mapId;
    for (final count in <int>[50, 300, 1000, 3000]) {
      final first = <Marker>{
        for (var i = 0; i < count; i++)
          Marker(markerId: MarkerId('b$i'), position: _near(Random(i))),
      };
      final moved = <Marker>{
        for (final marker in first)
          marker.copyWith(
            positionParam: LatLng(
              marker.position.latitude + 0.001,
              marker.position.longitude,
            ),
          ),
      };
      Future<double> time(Set<Marker> from, Set<Marker> to) async {
        final watch = Stopwatch()..start();
        await platform.updateMarkers(
          MarkerUpdates.from(from, to),
          mapId: mapId,
        );
        return watch.elapsedMicroseconds / 1000;
      }

      final add = await time(<Marker>{}, first);
      final moves = <double>[];
      for (var i = 0; i < 20; i++) {
        moves.add(await time(i.isEven ? first : moved, i.isEven ? moved : first));
      }
      moves.sort();
      final remove = await time(first, <Marker>{});
      debugPrint(
        'BENCH $count markers: add ${add.toStringAsFixed(1)} ms, '
        'move median ${moves[10].toStringAsFixed(1)} ms '
        '(worst ${moves.last.toStringAsFixed(1)}), '
        'remove ${remove.toStringAsFixed(1)} ms',
      );
    }
    debugPrint('BENCH done');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: GoogleMapPlus(
      initialCameraPosition: const CameraPosition(target: _centre, zoom: 11),
      markers: _markers,
      onMapCreated: _onMapCreated,
    ),
  );
}
