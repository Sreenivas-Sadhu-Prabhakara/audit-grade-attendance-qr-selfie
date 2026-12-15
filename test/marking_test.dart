import 'package:audit_grade_attendance/domain/attendance_entry.dart';
import 'package:audit_grade_attendance/domain/geo.dart';
import 'package:audit_grade_attendance/domain/marking.dart';
import 'package:audit_grade_attendance/domain/session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// One row of the decision table.
class _Case {
  const _Case(this.name, {required this.expect, this.reason, this.build});

  final String name;
  final MarkStatus expect;
  final ExceptionReason? reason;

  /// Mutates the baseline inputs for this row.
  final _Inputs Function(_Inputs base)? build;
}

class _Inputs {
  const _Inputs({
    required this.session,
    required this.attempt,
    required this.deviceNow,
    required this.lastRecordedAt,
    required this.present,
    required this.graceMinutes,
    required this.maxAccuracyMetres,
  });

  final Session session;
  final CaptureAttempt attempt;
  final DateTime deviceNow;
  final DateTime? lastRecordedAt;
  final List<AttendanceEntry> present;
  final int graceMinutes;
  final int? maxAccuracyMetres;

  _Inputs copyWith({
    Session? session,
    CaptureAttempt? attempt,
    DateTime? deviceNow,
    DateTime? lastRecordedAt,
    List<AttendanceEntry>? present,
    int? graceMinutes,
    Object? maxAccuracyMetres = _unset,
  }) => _Inputs(
    session: session ?? this.session,
    attempt: attempt ?? this.attempt,
    deviceNow: deviceNow ?? this.deviceNow,
    lastRecordedAt: lastRecordedAt ?? this.lastRecordedAt,
    present: present ?? this.present,
    graceMinutes: graceMinutes ?? this.graceMinutes,
    maxAccuracyMetres: identical(maxAccuracyMetres, _unset)
        ? this.maxAccuracyMetres
        : maxAccuracyMetres as int?,
  );

  static const Object _unset = Object();
}

/// Everything passing: a roster code, a selfie, a tight fix at the centre,
/// inside the session window.
final _Inputs _baseline = _Inputs(
  session: testSession(),
  attempt: const CaptureAttempt(
    qrPayload: 'TR-002',
    selfieSha256: photoA,
    location: centre,
    accuracyMetres: 8.0,
  ),
  deviceNow: DateTime.utc(2026, 7, 14, 10, 20),
  lastRecordedAt: DateTime.utc(2026, 7, 14, 10, 5),
  present: const <AttendanceEntry>[],
  graceMinutes: 15,
  maxAccuracyMetres: 100,
);

/// A point about 480 m north of the centre.
const GeoPoint _wayOut = GeoPoint(12.975899, 77.594566);

void main() {
  final cases = <_Case>[
    const _Case('every check passes', expect: MarkStatus.present),

    _Case(
      'session with no QR roster configured',
      expect: MarkStatus.exception,
      reason: ExceptionReason.sessionRosterNotConfigured,
      build: (b) => b.copyWith(session: testSession(roster: const <String>[])),
    ),
    _Case(
      'session with no centre captured',
      expect: MarkStatus.exception,
      reason: ExceptionReason.sessionCentreNotConfigured,
      build: (b) => b.copyWith(
        session: Session(
          id: 's1',
          batchCode: 'B',
          centreName: 'C',
          scheduledStart: DateTime.utc(2026, 7, 14, 10),
          scheduledEnd: DateTime.utc(2026, 7, 14, 13),
          centre: null,
          radiusMetres: 100,
          enrolledQrCodes: const <String>['TR-002'],
        ),
      ),
    ),
    _Case(
      'device clock behind the last record',
      expect: MarkStatus.exception,
      reason: ExceptionReason.clockBehindLastRecord,
      build: (b) => b.copyWith(deviceNow: DateTime.utc(2026, 7, 14, 10, 1)),
    ),
    _Case(
      'QR unreadable',
      expect: MarkStatus.exception,
      reason: ExceptionReason.qrUnreadable,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: null,
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
          captureNote: 'camera closed without reading a code',
        ),
      ),
    ),
    _Case(
      'QR read but blank',
      expect: MarkStatus.exception,
      reason: ExceptionReason.qrUnreadable,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: '   ',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
        ),
      ),
    ),
    _Case(
      'QR not on this roster',
      expect: MarkStatus.exception,
      reason: ExceptionReason.qrNotOnRoster,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-999',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
        ),
      ),
    ),
    _Case(
      'marked twice for one session',
      expect: MarkStatus.exception,
      reason: ExceptionReason.alreadyMarked,
      build: (b) => b.copyWith(
        present: threeRecordLog().presentEntriesForSession('s1'),
        attempt: const CaptureAttempt(
          qrPayload: 'TR-001',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
        ),
      ),
    ),
    _Case(
      'outside the session window even with grace',
      expect: MarkStatus.exception,
      reason: ExceptionReason.outsideSessionWindow,
      build: (b) => b.copyWith(
        deviceNow: DateTime.utc(2026, 7, 14, 13, 16),
        lastRecordedAt: DateTime.utc(2026, 7, 14, 10, 5),
      ),
    ),
    _Case(
      'no selfie captured',
      expect: MarkStatus.exception,
      reason: ExceptionReason.selfieMissing,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: null,
          location: centre,
          accuracyMetres: 8.0,
          captureNote: 'camera dismissed',
        ),
      ),
    ),
    _Case(
      'selfie reference is empty text',
      expect: MarkStatus.exception,
      reason: ExceptionReason.selfieMissing,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: '',
          location: centre,
          accuracyMetres: 8.0,
        ),
      ),
    ),
    _Case(
      'location unavailable',
      expect: MarkStatus.exception,
      reason: ExceptionReason.locationUnavailable,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: null,
          accuracyMetres: null,
          captureNote: 'location permission refused',
        ),
      ),
    ),
    _Case(
      'location service reported 0,0',
      expect: MarkStatus.exception,
      reason: ExceptionReason.locationUnavailable,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: GeoPoint(0, 0),
          accuracyMetres: 5.0,
        ),
      ),
    ),
    _Case(
      'fix arrived but is coarser than the fence',
      expect: MarkStatus.exception,
      reason: ExceptionReason.locationTooImprecise,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 650.0,
        ),
      ),
    ),
    _Case(
      'fix arrived with no accuracy figure at all',
      expect: MarkStatus.exception,
      reason: ExceptionReason.locationTooImprecise,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: null,
        ),
      ),
    ),
    _Case(
      'outside the geofence',
      expect: MarkStatus.exception,
      reason: ExceptionReason.outsideGeofence,
      build: (b) => b.copyWith(
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: _wayOut,
          accuracyMetres: 8.0,
        ),
      ),
    ),
  ];

  group('the decision table', () {
    for (final c in cases) {
      test(c.name, () {
        final inputs = c.build == null ? _baseline : c.build!(_baseline);
        final decision = decideMark(
          session: inputs.session,
          attempt: inputs.attempt,
          deviceNow: inputs.deviceNow,
          lastRecordedAt: inputs.lastRecordedAt,
          presentEntriesForSession: inputs.present,
          graceMinutes: inputs.graceMinutes,
          maxAccuracyMetres: inputs.maxAccuracyMetres,
        );
        expect(decision.status, c.expect, reason: c.name);
        expect(decision.reason, c.reason, reason: c.name);
        // Whatever happened, the decision explains itself and names somebody.
        expect(decision.explanation, isNotEmpty);
        expect(decision.traineeCode, isNotEmpty);
      });
    }
  });

  group('a failed check never becomes attendance', () {
    test('no row in the table yields present with a reason attached', () {
      for (final c in cases) {
        final isPresent = c.expect == MarkStatus.present;
        expect(isPresent, c.reason == null, reason: c.name);
      }
    });

    test('every exception reason in the enum has a row in the table', () {
      final covered = cases
          .map((c) => c.reason)
          .whereType<ExceptionReason>()
          .toSet();
      expect(covered, ExceptionReason.values.toSet());
    });

    test('an unreadable code still names somebody, never a blank cell', () {
      final decision = decideMark(
        session: testSession(),
        attempt: const CaptureAttempt(
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
        ),
        deviceNow: DateTime.utc(2026, 7, 14, 10, 20),
        lastRecordedAt: null,
        presentEntriesForSession: const <AttendanceEntry>[],
        graceMinutes: 15,
        maxAccuracyMetres: 100,
      );
      expect(decision.traineeCode, unidentifiedTraineeCode);
      expect(decision.isPresent, isFalse);
    });
  });

  group('details of the checks', () {
    test('a previous EXCEPTION does not block a retry', () {
      // TR-003 failed the fence in the fixture log. Walking inside and
      // scanning again has to be allowed to succeed.
      final log = threeRecordLog();
      final decision = decideMark(
        session: testSession(),
        attempt: const CaptureAttempt(
          qrPayload: 'TR-003',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
        ),
        deviceNow: DateTime.utc(2026, 7, 14, 10, 20),
        lastRecordedAt: log.lastRecordedAt,
        presentEntriesForSession: log.presentEntriesForSession('s1'),
        graceMinutes: 15,
        maxAccuracyMetres: 100,
      );
      expect(decision.status, MarkStatus.present);
    });

    test('the roster is matched case- and space-insensitively', () {
      final decision = decideMark(
        session: testSession(roster: const <String>['TR-001']),
        attempt: const CaptureAttempt(
          qrPayload: ' tr-001 ',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
        ),
        deviceNow: DateTime.utc(2026, 7, 14, 10, 20),
        lastRecordedAt: null,
        presentEntriesForSession: const <AttendanceEntry>[],
        graceMinutes: 15,
        maxAccuracyMetres: 100,
      );
      expect(decision.status, MarkStatus.present);
      // The roster's own spelling is recorded, not the scanner's.
      expect(decision.traineeCode, 'TR-001');
    });

    test('grace widens the window at both ends and no further', () {
      MarkStatus at(DateTime moment, int grace) => decideMark(
        session: testSession(),
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: 8.0,
        ),
        deviceNow: moment,
        lastRecordedAt: null,
        presentEntriesForSession: const <AttendanceEntry>[],
        graceMinutes: grace,
        maxAccuracyMetres: 100,
      ).status;

      expect(at(DateTime.utc(2026, 7, 14, 9, 45), 15), MarkStatus.present);
      expect(
        at(DateTime.utc(2026, 7, 14, 9, 44, 59), 15),
        MarkStatus.exception,
      );
      expect(at(DateTime.utc(2026, 7, 14, 13, 15), 15), MarkStatus.present);
      expect(
        at(DateTime.utc(2026, 7, 14, 13, 15, 1), 15),
        MarkStatus.exception,
      );
      expect(at(DateTime.utc(2026, 7, 14, 9, 59, 59), 0), MarkStatus.exception);
    });

    test('with no accuracy ceiling set, the fence radius is the ceiling', () {
      MarkStatus withAccuracy(double accuracy) => decideMark(
        session: testSession(radiusMetres: 50),
        attempt: CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: centre,
          accuracyMetres: accuracy,
        ),
        deviceNow: DateTime.utc(2026, 7, 14, 10, 20),
        lastRecordedAt: null,
        presentEntriesForSession: const <AttendanceEntry>[],
        graceMinutes: 15,
        maxAccuracyMetres: null,
      ).status;

      expect(withAccuracy(50.0), MarkStatus.present);
      expect(withAccuracy(50.1), MarkStatus.exception);
    });

    test('the distance is recorded even when the fence was failed', () {
      final decision = decideMark(
        session: testSession(),
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          location: _wayOut,
          accuracyMetres: 8.0,
        ),
        deviceNow: DateTime.utc(2026, 7, 14, 10, 20),
        lastRecordedAt: null,
        presentEntriesForSession: const <AttendanceEntry>[],
        graceMinutes: 15,
        maxAccuracyMetres: 100,
      );
      expect(decision.reason, ExceptionReason.outsideGeofence);
      expect(decision.distanceFromCentreMetres, closeTo(478, 6));
    });

    test('the device capture note is carried into the decision', () {
      final decision = decideMark(
        session: testSession(),
        attempt: const CaptureAttempt(
          qrPayload: 'TR-002',
          selfieSha256: photoA,
          captureNote: 'location services are switched off',
        ),
        deviceNow: DateTime.utc(2026, 7, 14, 10, 20),
        lastRecordedAt: null,
        presentEntriesForSession: const <AttendanceEntry>[],
        graceMinutes: 15,
        maxAccuracyMetres: 100,
      );
      expect(decision.reason, ExceptionReason.locationUnavailable);
      expect(decision.note, 'location services are switched off');
    });
  });
}
