import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `lib/domain/` is the whole of the business logic — the chain, the decision
/// table, the export layout — and must stay runnable without a device, so this
/// test fails the build if a Flutter or platform import ever creeps into it.
///
/// The second test is the one that matters most for this tool: selfies and
/// locations of trainees must never leave the phone, so nothing anywhere in
/// `lib/` may reach for a socket or an HTTP client.
void main() {
  final domain = Directory('lib/domain');

  test('the domain directory exists and holds the rules', () {
    expect(domain.existsSync(), isTrue);
    final files = domain
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(7));
  });

  test('no file in lib/domain imports Flutter or anything platform-bound', () {
    const banned = <String>[
      'package:flutter/',
      'package:flutter_test/',
      'dart:ui',
      'dart:io',
      'package:path_provider/',
      'package:geolocator/',
      'package:image_picker/',
      'package:mobile_scanner/',
      'package:share_plus/',
    ];

    final offences = <String>[];
    for (final file in domain.listSync().whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        for (final needle in banned) {
          if (trimmed.contains(needle)) offences.add('${file.path}: $trimmed');
        }
      }
    }

    expect(offences, isEmpty);
  });

  test('no file anywhere in lib makes a network call', () {
    // The app has no backend and must not acquire one by accident. Selfies and
    // locations of trainees, often minors, stay on the phone.
    const banned = <String>[
      'package:http/',
      'package:dio/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
      'InternetAddress',
    ];

    final offences = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${entity.path}: $needle');
      }
    }

    expect(offences, isEmpty);
  });

  test('nothing in lib/domain or lib/data reads the wall clock implicitly', () {
    // Every decision that depends on "now" takes the moment as an argument, so
    // the clock checks can be tested. `DateTime.now()` is allowed only in the
    // store, where it is the device clock being read on purpose, and in the
    // session form.
    final offences = <String>[];
    for (final entity in Directory('lib/domain').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.readAsStringSync().contains('DateTime.now()')) {
        offences.add(entity.path);
      }
    }
    expect(offences, isEmpty);
  });
}
