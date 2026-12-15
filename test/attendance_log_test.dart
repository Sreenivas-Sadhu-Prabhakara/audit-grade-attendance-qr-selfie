import 'dart:convert';

import 'package:audit_grade_attendance/domain/attendance_entry.dart';
import 'package:audit_grade_attendance/domain/attendance_log.dart';
import 'package:audit_grade_attendance/domain/scheme_parameters.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  group('counts are derived, never stored', () {
    test('present and exception counts come from replaying the records', () {
      final log = threeRecordLog();
      expect(log.presentCount('s1'), 2);
      expect(log.exceptionCount('s1'), 1);
      expect(log.entriesForSession('s1').length, 3);
    });

    test('an exception is never counted as present', () {
      var log = AttendanceLog.empty.withSession(testSession());
      for (final reason in ExceptionReason.values) {
        log = appendEntry(
          log,
          id: 'x-${reason.name}',
          traineeCode: 'TR-001',
          status: MarkStatus.exception,
          reason: reason,
        );
      }
      expect(log.presentCount('s1'), 0);
      expect(log.exceptionCount('s1'), ExceptionReason.values.length);
    });

    test('roster codes with no record at all are their own state', () {
      final log = threeRecordLog().withSession(
        testSession(
          roster: const <String>['TR-001', 'TR-002', 'TR-003', 'TR-004'],
        ),
      );
      expect(log.unmarkedRoster(log.sessionById('s1')!), <String>['TR-004']);
      // Not marked is not present, and not an exception either.
      expect(log.presentCount('s1'), 2);
    });
  });

  group('corrections supersede, they never erase', () {
    test('a superseded record stays in the file but stops counting', () {
      var log = threeRecordLog();
      log = appendEntry(
        log,
        id: 'e4',
        traineeCode: 'TR-001',
        status: MarkStatus.correction,
        supersedesEntryId: 'e1',
        note: 'Marked in error: TR-001 left before the session started.',
        recordedAt: DateTime.utc(2026, 7, 14, 14),
      );
      expect(log.entries.length, 4);
      expect(log.entriesForSession('s1').length, 4);
      expect(log.entries.any((e) => e.id == 'e1'), isTrue);
      expect(log.presentCount('s1'), 1);
      expect(log.supersededIds, <String>{'e1'});
      expect(log.verify().isIntact, isTrue);
    });

    test('a correction is not itself counted as attendance', () {
      var log = AttendanceLog.empty.withSession(testSession());
      log = appendEntry(log, id: 'e1');
      log = appendEntry(
        log,
        id: 'e2',
        status: MarkStatus.correction,
        supersedesEntryId: 'e1',
      );
      expect(log.presentCount('s1'), 0);
    });
  });

  group('clock anomalies', () {
    test('a record stamped before its predecessor is surfaced', () {
      var log = AttendanceLog.empty.withSession(testSession());
      log = appendEntry(
        log,
        id: 'e1',
        recordedAt: DateTime.utc(2026, 7, 14, 10, 30),
      );
      log = appendEntry(
        log,
        id: 'e2',
        traineeCode: 'TR-002',
        recordedAt: DateTime.utc(2026, 7, 14, 10, 5),
      );
      final anomalies = log.clockAnomalies;
      expect(anomalies, hasLength(1));
      expect(anomalies.single.index, 1);
      expect(anomalies.single.entryId, 'e2');
      expect(anomalies.single.explanation, contains('moved back'));
      // The chain itself says nothing about clocks and stays intact.
      expect(log.verify().isIntact, isTrue);
    });

    test('an orderly log reports none', () {
      expect(threeRecordLog().clockAnomalies, isEmpty);
    });
  });

  group('attendance tally', () {
    AttendanceLog batchOfThree() {
      var log = AttendanceLog.empty;
      for (var day = 1; day <= 3; day++) {
        log = log.withSession(testSession(id: 's$day'));
      }
      // TR-001 present on two of the three days, absent on the third.
      log = appendEntry(log, id: 'a1', sessionId: 's1');
      log = appendEntry(log, id: 'a2', sessionId: 's2');
      return log;
    }

    test('percentage is floored for display', () {
      final tally = batchOfThree().tallyFor(
        traineeCode: 'TR-001',
        batchCode: 'PMKVY-BATCH-7',
      );
      expect(tally.sessionsCounted, 3);
      expect(tally.sessionsPresent, 2);
      expect(tally.percentFloor, 66);
    });

    test('with no threshold entered there is no verdict at all', () {
      final tally = batchOfThree().tallyFor(
        traineeCode: 'TR-001',
        batchCode: 'PMKVY-BATCH-7',
      );
      expect(tally.thresholdPercent, isNull);
      expect(tally.meetsThreshold, isNull);
      expect(
        tally.ruleText,
        contains('No minimum attendance has been entered'),
      );
    });

    test(
      'the threshold test uses the exact ratio, not the floored percent',
      () {
        // 2 of 3 is 66.66%; the floor is 66. A threshold of 66 must pass, and
        // the trainee must not be failed by the rounding step.
        final log = batchOfThree().withParameters(
          SchemeParameters.initial().withParameter(
            'minimumAttendancePercent',
            66,
          ),
        );
        final tally = log.tallyFor(
          traineeCode: 'TR-001',
          batchCode: 'PMKVY-BATCH-7',
        );
        expect(tally.percentFloor, 66);
        expect(tally.meetsThreshold, isTrue);
        expect(tally.ruleText, contains('NOT verified by this tool'));
      },
    );

    test('a threshold above the exact ratio fails', () {
      final log = batchOfThree().withParameters(
        SchemeParameters.initial().withParameter(
          'minimumAttendancePercent',
          67,
        ),
      );
      expect(
        log
            .tallyFor(traineeCode: 'TR-001', batchCode: 'PMKVY-BATCH-7')
            .meetsThreshold,
        isFalse,
      );
    });

    test('a trainee with no sessions at all gets no verdict', () {
      final tally = AttendanceLog.empty.tallyFor(
        traineeCode: 'TR-001',
        batchCode: 'nothing',
      );
      expect(tally.sessionsCounted, 0);
      expect(tally.meetsThreshold, isNull);
    });
  });

  group('photo retention', () {
    test('selects the selfies of records older than the window', () {
      var log = AttendanceLog.empty.withSession(testSession());
      log = appendEntry(
        log,
        id: 'old',
        recordedAt: DateTime.utc(2026, 1, 1),
        photoSha256: 'old-photo',
      );
      log = appendEntry(
        log,
        id: 'new',
        traineeCode: 'TR-002',
        recordedAt: DateTime.utc(2026, 7, 14),
        photoSha256: 'new-photo',
      );
      final purge = log.photoHashesToPurge(DateTime.utc(2026, 7, 20), 30);
      expect(purge, <String>['old-photo']);
    });

    test(
      'purging the photo leaves the chain intact, because only the hash was in it',
      () {
        final log = threeRecordLog();
        expect(log.photoHashesToPurge(DateTime.utc(2030), 1), isNotEmpty);
        expect(log.verify().isIntact, isTrue);
      },
    );

    test('no window set purges nothing', () {
      expect(
        threeRecordLog().photoHashesToPurge(DateTime.utc(2030), null),
        isEmpty,
      );
      expect(
        threeRecordLog().photoHashesToPurge(DateTime.utc(2030), 0),
        isEmpty,
      );
    });
  });

  group('reading a damaged file', () {
    test('a record that will not parse is counted, never dropped quietly', () {
      final doc =
          jsonDecode(jsonEncode(threeRecordLog().toJson()))
              as Map<String, Object?>;
      (doc['entries']! as List)[1] = <String, Object?>{'id': 'e2'};
      final loaded = AttendanceLog.fromJson(doc);
      expect(loaded.damagedRecords, 1);
      expect(loaded.isClean, isFalse);
      expect(loaded.log.entries.length, 2);
    });

    test('an empty document loads clean and empty', () {
      final loaded = AttendanceLog.fromJson(<String, Object?>{});
      expect(loaded.isClean, isTrue);
      expect(loaded.log.entries, isEmpty);
      expect(loaded.log.parameters.minimumAttendancePercent.value, isNull);
    });
  });

  group('scheme parameters', () {
    test('the minimum attendance figure is not seeded with a guess', () {
      final p = SchemeParameters.initial();
      expect(p.minimumAttendancePercent.value, isNull);
      expect(p.minimumAttendancePercent.whereToCheck, contains('NOT SET'));
      expect(p.unset.length, 1);
    });

    test('exports stay DRAFT until every figure is in and confirmed', () {
      var p = SchemeParameters.initial();
      expect(p.isReadyToFile, isFalse);
      expect(p.draftReason, contains('have not been supplied'));

      p = p.withParameter('minimumAttendancePercent', 70);
      expect(p.isReadyToFile, isFalse);
      expect(p.draftReason, contains('has not confirmed'));

      p = p.withConfirmed(true);
      expect(p.isReadyToFile, isTrue);
      expect(p.draftReason, isNull);
    });

    test('changing any figure withdraws the confirmation', () {
      final p = SchemeParameters.initial()
          .withParameter('minimumAttendancePercent', 70)
          .withConfirmed(true)
          .withParameter('geofenceRadiusMetres', 250);
      expect(p.confirmed, isFalse);
      expect(p.isReadyToFile, isFalse);
    });

    test('round-trips through the saved document', () {
      final p = SchemeParameters.initial()
          .withParameter('minimumAttendancePercent', 70)
          .withParameter('graceMinutes', 5)
          .withConfirmed(true);
      final back = SchemeParameters.fromJson(
        jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>,
      );
      expect(back.minimumAttendancePercent.value, 70);
      expect(back.graceMinutes.value, 5);
      expect(back.confirmed, isTrue);
    });
  });

  group('export bookkeeping', () {
    test(
      'records when a session was last exported, and calls it nothing else',
      () {
        final at = DateTime.utc(2026, 7, 14, 15);
        final log = threeRecordLog().withExportAt('s1', at);
        expect(log.lastExportedAt['s1'], at);
        expect(log.lastExportedAt.containsKey('s2'), isFalse);
      },
    );
  });
}
