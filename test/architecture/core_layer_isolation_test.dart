// Reads the source files, which needs dart:io.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The guardrail for decision D1.
///
/// The clustering core is pure Dart on purpose: that is what lets it be unit
/// tested without a map, benchmarked without a device, and moved onto a
/// background isolate later without a redesign. A single stray
/// `import 'package:flutter/material.dart'` added for convenience would quietly
/// destroy all three properties, and nothing else in the build would notice.
///
/// So the boundary is asserted mechanically rather than left to discipline.
void main() {
  const forbiddenPackages = <String>[
    'package:flutter/',
    'package:flutter_test/',
    'package:google_maps_flutter',
  ];

  test('lib/src/core never imports Flutter or Google Maps', () {
    final coreDirectory = Directory('lib/src/core');
    expect(
      coreDirectory.existsSync(),
      isTrue,
      reason: 'The core directory is missing. Has the layout moved?',
    );

    final dartFiles = coreDirectory
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();

    expect(
      dartFiles,
      isNotEmpty,
      reason: 'Found no Dart files to check, so this test proves nothing.',
    );

    final violations = <String>[];
    for (final file in dartFiles) {
      final lines = file.readAsLinesSync();
      for (var index = 0; index < lines.length; index++) {
        final directive = lines[index].trim();
        if (!directive.startsWith('import ') &&
            !directive.startsWith('export ')) {
          continue;
        }
        for (final forbidden in forbiddenPackages) {
          if (directive.contains(forbidden)) {
            violations.add('${file.path}:${index + 1}  $directive');
          }
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'The clustering core must stay free of Flutter and Google Maps.\n'
          'Move the offending code into lib/src/maps instead.\n'
          '${violations.join('\n')}',
    );
  });

  test('the core barrel exports only core libraries', () {
    final barrel = File('lib/google_map_plus_core.dart');
    expect(barrel.existsSync(), isTrue);

    final exportedPaths = barrel
        .readAsLinesSync()
        .map((line) => line.trim())
        .where((line) => line.startsWith('export '))
        .toList();

    expect(exportedPaths, isNotEmpty);
    for (final directive in exportedPaths) {
      expect(
        directive.contains("'src/core/"),
        isTrue,
        reason:
            'The core barrel must not reach outside lib/src/core: '
            '$directive',
      );
    }
  });
}
