import 'dart:io';

import 'package:audit_grade_attendance/data/attendance_store.dart';
import 'package:audit_grade_attendance/data/capture_devices.dart';
import 'package:audit_grade_attendance/data/local_files.dart';
import 'package:audit_grade_attendance/domain/geo.dart';
import 'package:audit_grade_attendance/domain/session.dart';
import 'package:audit_grade_attendance/main.dart';
import 'package:audit_grade_attendance/ui/qr_scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives the real app with the camera, the scanner and the GPS replaced.
///
/// The point of these tests is the gate: a mark with everything in order is
/// recorded as present, and a mark with anything out of order is recorded as
/// an exception that says so on screen — never as a quiet success.
class _FakeScanner implements QrScanner {
  _FakeScanner(this.payload, {this.problem});

  final String? payload;
  final String? problem;

  @override
  Future<QrScanResult> scan(BuildContext context) async => payload == null
      ? QrScanResult.failed(problem)
      : QrScanResult.read(payload!);
}

class _FakeCamera implements SelfieCamera {
  _FakeCamera({this.bytes});

  final List<int>? bytes;

  @override
  Future<SelfieResult> capture() async => bytes == null
      ? const SelfieResult.failed('the camera was closed without a photograph')
      : SelfieResult.captured(bytes!);
}

class _FakeLocation implements LocationSource {
  _FakeLocation({this.point});

  final GeoPoint? point;

  /// Tight enough to pass the precision check, as a phone outdoors would be.
  static const double accuracyMetres = 8.0;

  @override
  Future<LocationResult> currentFix() async => point == null
      ? const LocationResult.failed('location services are switched off')
      : LocationResult.fixed(point!, accuracyMetres);
}

const GeoPoint _centre = GeoPoint(12.971599, 77.594566);
const GeoPoint _farAway = GeoPoint(12.985899, 77.594566);

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('attendance-test');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  /// Rebuilds until the frames stop, with a bounded wait.
  Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 20),
  );

  /// Taps, on the real event loop, then rebuilds.
  ///
  /// `testWidgets` runs its body on a fake clock, so a future waiting on an
  /// actual disk write never completes inside it. This app writes every record
  /// to the phone *before* it shows the outcome — which is the point of it — so
  /// the taps that write have to run where the disk is real.
  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(text));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await settle(tester);
  }

  /// A store with a session that is running right now, so the window check
  /// passes without the test having to fake a clock.
  Future<AttendanceStore> storeWithLiveSession(
    WidgetTester tester, {
    List<String> roster = const <String>['TR-001', 'TR-002'],
    String batchCode = 'PMKVY-BATCH-7',
  }) async {
    late AttendanceStore store;
    await tester.runAsync(() async {
      store = AttendanceStore(LocalFiles(temp));
      await store.load();
      final now = DateTime.now().toUtc();
      await store.saveSession(
        Session(
          id: 's1',
          batchCode: batchCode,
          centreName: 'Rajajinagar Skill Centre',
          scheduledStart: now.subtract(const Duration(minutes: 30)),
          scheduledEnd: now.add(const Duration(hours: 2)),
          centre: _centre,
          radiusMetres: 100,
          enrolledQrCodes: roster,
        ),
      );
    });
    return store;
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    required AttendanceStore store,
    required QrScanner scanner,
    required SelfieCamera camera,
    required LocationSource location,
  }) async {
    // A tall surface so that a whole screen is laid out at once: this app's
    // screens are deliberately long and every one of them ends in a plain
    // statement of what the evidence is worth.
    tester.view.physicalSize = const Size(1000, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      AttendanceApp(
        store: store,
        scanner: scanner,
        camera: camera,
        location: location,
      ),
    );
    await settle(tester);
  }

  /// Walks the three capture steps and presses record.
  Future<void> captureAndRecord(WidgetTester tester) async {
    await tapText(tester, 'Open the scanner');
    await tapText(tester, 'Open the camera');
    await tapText(tester, 'Read the position');
    await tapText(tester, 'Record this attempt');
  }

  Future<void> markOnce(WidgetTester tester) async {
    await tapText(tester, 'Mark attendance');
    await captureAndRecord(tester);
  }

  testWidgets(
    'the home screen opens, verifies the chain and warns about DRAFT',
    (tester) async {
      final store = await storeWithLiveSession(tester);
      await pumpApp(
        tester,
        store: store,
        scanner: _FakeScanner('TR-001'),
        camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
        location: _FakeLocation(point: _centre),
      );

      expect(find.text('Audit-grade attendance'), findsOneWidget);
      expect(find.text('No records yet'), findsOneWidget);
      expect(find.text('Exports are stamped DRAFT'), findsOneWidget);
      expect(find.textContaining('not proof of attendance'), findsWidgets);
      expect(find.text('PMKVY-BATCH-7'), findsOneWidget);
    },
  );

  testWidgets('everything in order records a present mark', (tester) async {
    final store = await storeWithLiveSession(tester);
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner('TR-001'),
      camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
      location: _FakeLocation(point: _centre),
    );

    await tapText(tester, 'PMKVY-BATCH-7');
    await markOnce(tester);

    expect(find.textContaining('Recorded as present'), findsOneWidget);
    expect(store.log.presentCount('s1'), 1);
    expect(store.log.verify().isIntact, isTrue);
    // And it is on the phone, not only in memory.
    expect(File('${temp.path}/attendance-log.v1.json').existsSync(), isTrue);
  });

  testWidgets('a fix outside the fence records an exception, not a present', (
    tester,
  ) async {
    final store = await storeWithLiveSession(tester);
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner('TR-001'),
      camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
      location: _FakeLocation(point: _farAway),
    );

    await tapText(tester, 'PMKVY-BATCH-7');
    await markOnce(tester);

    expect(find.textContaining('NOT attendance'), findsOneWidget);
    expect(find.textContaining('Outside the geofence'), findsOneWidget);
    expect(store.log.presentCount('s1'), 0);
    expect(store.log.exceptionCount('s1'), 1);
  });

  testWidgets('a refused camera records an exception, not a present', (
    tester,
  ) async {
    final store = await storeWithLiveSession(tester);
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner('TR-001'),
      camera: _FakeCamera(),
      location: _FakeLocation(point: _centre),
    );

    await tapText(tester, 'PMKVY-BATCH-7');
    await markOnce(tester);

    expect(find.textContaining('No selfie captured'), findsOneWidget);
    expect(store.log.presentCount('s1'), 0);
  });

  testWidgets('no location at all records an exception, not a present', (
    tester,
  ) async {
    final store = await storeWithLiveSession(tester);
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner('TR-001'),
      camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
      location: _FakeLocation(),
    );

    await tapText(tester, 'PMKVY-BATCH-7');
    await markOnce(tester);

    expect(find.textContaining('Location unavailable'), findsOneWidget);
    expect(store.log.presentCount('s1'), 0);
  });

  testWidgets('an unreadable code records an exception naming nobody', (
    tester,
  ) async {
    final store = await storeWithLiveSession(tester);
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner(null, problem: 'the camera is not available'),
      camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
      location: _FakeLocation(point: _centre),
    );

    await tapText(tester, 'PMKVY-BATCH-7');
    await markOnce(tester);

    expect(find.textContaining('QR code unreadable'), findsOneWidget);
    expect(find.textContaining('UNIDENTIFIED'), findsWidgets);
    expect(store.log.presentCount('s1'), 0);
  });

  testWidgets('marking the same trainee twice records the duplicate attempt', (
    tester,
  ) async {
    final store = await storeWithLiveSession(tester);
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner('TR-001'),
      camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
      location: _FakeLocation(point: _centre),
    );

    await tapText(tester, 'PMKVY-BATCH-7');
    await markOnce(tester);
    expect(find.textContaining('Recorded as present'), findsOneWidget);

    await tapText(tester, 'Mark the next trainee');
    await captureAndRecord(tester);

    expect(
      find.textContaining('Already marked for this session'),
      findsOneWidget,
    );
    expect(store.log.presentCount('s1'), 1);
    expect(store.log.exceptionCount('s1'), 1);
  });

  testWidgets('a session with no roster cannot produce a present mark', (
    tester,
  ) async {
    final store = await storeWithLiveSession(
      tester,
      roster: const <String>[],
      batchCode: 'UNCONFIGURED',
    );
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner('TR-001'),
      camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
      location: _FakeLocation(point: _centre),
    );

    expect(find.textContaining('No roster loaded'), findsOneWidget);
    await tapText(tester, 'UNCONFIGURED');
    await markOnce(tester);

    expect(find.textContaining('No roster on this session'), findsOneWidget);
    expect(store.log.presentCount('s1'), 0);
  });

  testWidgets('the export screen writes a DRAFT file and re-checks it', (
    tester,
  ) async {
    final store = await storeWithLiveSession(tester);
    await pumpApp(
      tester,
      store: store,
      scanner: _FakeScanner('TR-001'),
      camera: _FakeCamera(bytes: const <int>[1, 2, 3]),
      location: _FakeLocation(point: _centre),
    );

    await tapText(tester, 'PMKVY-BATCH-7');
    await markOnce(tester);
    await tapText(tester, 'Back to the session');

    await tapText(tester, 'Export this session for audit');
    expect(find.text('An export is a file, not a sync'), findsOneWidget);
    expect(find.text('This file will be stamped DRAFT'), findsOneWidget);

    await tapText(tester, 'Write the export file');
    expect(find.textContaining('record(s) written'), findsOneWidget);

    await tapText(tester, 'Read the file back and re-check the chain');
    expect(find.textContaining('chain verified'), findsOneWidget);
  });
}
