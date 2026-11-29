import 'package:flutter/material.dart';

import 'cluster_demo_screen.dart';

void main() => runApp(const GoogleMapPlusExampleApp());

/// A live test bench for `google_map_plus`.
class GoogleMapPlusExampleApp extends StatelessWidget {
  const GoogleMapPlusExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'google_map_plus',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF0E6C89),
          ),
          useMaterial3: true,
        ),
        home: const ClusterDemoScreen(),
      );
}
