import 'package:flutter/material.dart';
import 'package:google_map_plus/google_map_plus.dart';

import 'cluster_demo_screen.dart';

void main() => runApp(
  const MaterialApp(
    title: 'google_map_plus',
    debugShowCheckedModeBanner: false,
    home: SimpleMapScreen(),
  ),
);

/// Everything needed to cluster a map: `GoogleMap`, renamed to `GoogleMapPlus`.
class SimpleMapScreen extends StatelessWidget {
  const SimpleMapScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('google_map_plus'),
      actions: <Widget>[
        IconButton(
          tooltip: 'Performance test bench',
          icon: const Icon(Icons.speed),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ClusterDemoScreen()),
          ),
        ),
      ],
    ),
    body: GoogleMapPlus(
      initialCameraPosition: const CameraPosition(
        target: LatLng(51.5074, -0.1278),
        zoom: 11,
      ),
      markers: <Marker>{
        for (var i = 0; i < 500; i++)
          Marker(
            markerId: MarkerId('place-$i'),
            position: LatLng(
              51.42 + (i * 37 % 500) / 3000,
              -0.28 + (i * 91 % 500) / 1700,
            ),
            infoWindow: InfoWindow(title: 'Place $i'),
          ),
      },
    ),
  );
}
