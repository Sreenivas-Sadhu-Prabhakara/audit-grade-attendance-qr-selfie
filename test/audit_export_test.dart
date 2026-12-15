import 'package:audit_grade_attendance/domain/attendance_entry.dart';
import 'package:audit_grade_attendance/domain/attendance_log.dart';
import 'package:audit_grade_attendance/domain/audit_export.dart';
import 'package:audit_grade_attendance/domain/chain.dart';
import 'package:audit_grade_attendance/domain/scheme_parameters.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final DateTime _exportedAt = DateTime.utc(2026, 7, 14, 15, 30);

String _exportWholeLog(AttendanceLog log) =>
    buildAuditCsv(log: log, sessionId: null, exportedAt: _exportedAt);

void main() {
  group('the layout notice', () {
    test(
      'every file says the layout is this tool’s own, not a scheme format',
      () {
        final csv = _exportWholeLog(threeRecordLog());
        expect(csv, contains('LAYOUT NOTICE'));
        expect(csv, contains("this tool’s own working layout"));
        expect(csv, contains('PMKVY'));
        expect(csv, contains('TESDA'));
        expect(csv, contains('layout $auditCsvLayoutVersion'));
      },
    );

    test('every file states what the evidence does and does not support', () {
      final csv = _exportWholeLog(threeRecordLog());
      expect(csv, contains('not proof of attendance'));
      expect(csv, contains('does not prove the selfie is of the right person'));
      expect(csv, contains('Mock-location apps exist'));
      expect(csv, contains('EXPORT IS NOT SYNC'));
    });

    test('the chain verdict is printed, and says it covers the whole log', () {
      expect(
        _exportWholeLog(threeRecordLog()),
        contains('intact — all 3 records verified'),
      );
    });

    test('a broken chain is printed as BROKEN with the record named', () {
      final log = threeRecordLog();
      final doctored = AttendanceLog(
        sessions: log.sessions,
        entries: <AttendanceEntry>[log.entries[0], log.entries[2]],
        parameters: log.parameters,
        lastExportedAt: const <String, DateTime>{},
      );
      final csv = _exportWholeLog(doctored);
      expect(csv, contains('CHAIN'));
      expect(csv, contains('BROKEN'));
      expect(csv, contains('e3'));
    });

    test('a clock anomaly is printed in the header', () {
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
      expect(_exportWholeLog(log), contains('CLOCK ANOMALY'));
    });
  });

  group('the DRAFT stamp', () {
    test('an export is DRAFT while any figure is unsupplied', () {
      expect(_exportWholeLog(threeRecordLog()), contains('STATUS: DRAFT'));
    });

    test('it becomes FINAL only once the coordinator confirms the set', () {
      final log = threeRecordLog().withParameters(
        SchemeParameters.initial()
            .withParameter('minimumAttendancePercent', 70)
            .withConfirmed(true),
      );
      final csv = _exportWholeLog(log);
      expect(csv, contains('STATUS: FINAL'));
      expect(csv, isNot(contains('STATUS: DRAFT')));
    });
  });

  group('the rows', () {
    test('hold every column, in the declared order', () {
      final csv = _exportWholeLog(threeRecordLog());
      final header = csv
          .split('\n')
          .firstWhere((l) => !l.startsWith('#') && l.isNotEmpty);
      expect(splitCsvLine(header), auditCsvColumns);
    });

    test('an exception row says NOT attendance and names the reason', () {
      final csv = _exportWholeLog(threeRecordLog());
      final row = csv
          .split('\n')
          .firstWhere((l) => l.contains('outsideGeofence'));
      final cells = splitCsvLine(row);
      final header = splitCsvLine(
        csv.split('\n').firstWhere((l) => !l.startsWith('#') && l.isNotEmpty),
      );
      final map = <String, String>{
        for (var i = 0; i < header.length; i++) header[i]: cells[i],
      };
      expect(map['status'], 'exception');
      expect(map['exception_reason'], 'outsideGeofence');
      expect(map['what_this_record_means'], startsWith('NOT attendance.'));
      expect(map['trainee_code'], 'TR-003');
      expect(map['distance_from_centre_m'], '480.0');
    });

    test(
      'no cell of a record is ever blank in a way that reads as attended',
      () {
        final csv = _exportWholeLog(threeRecordLog());
        final lines = csv
            .split('\n')
            .where((l) => l.isNotEmpty && !l.startsWith('#'))
            .toList();
        final header = splitCsvLine(lines.first);
        for (final line in lines.skip(1)) {
          final cells = splitCsvLine(line);
          final map = <String, String>{
            for (var i = 0; i < header.length; i++) header[i]: cells[i],
          };
          for (final key in <String>[
            'status',
            'trainee_code',
            'entry_hash',
            'previous_hash',
            'what_this_record_means',
          ]) {
            expect(map[key], isNotEmpty, reason: '$key was blank');
          }
        }
      },
    );

    test('a note containing commas, quotes and a line break round-trips', () {
      var log = AttendanceLog.empty.withSession(testSession());
      log = appendEntry(
        log,
        id: 'e1',
        status: MarkStatus.exception,
        reason: ExceptionReason.selfieMissing,
        note: 'camera "closed", twice\nthen refused',
      );
      // A record is one line in the audit file, so the note is folded onto one
      // line BEFORE it is hashed — never while writing the file, which would
      // make a legitimate export fail its own verification.
      expect(log.entries.single.note, 'camera "closed", twice then refused');
      final back = parseAuditCsv(_exportWholeLog(log));
      expect(back.problems, isEmpty);
      expect(back.entries.single.note, 'camera "closed", twice then refused');
      expect(back.verdict.isIntact, isTrue);
    });
  });

  group('reading an export back', () {
    test('round-trips the records and re-verifies the chain', () {
      final log = threeRecordLog();
      final back = parseAuditCsv(_exportWholeLog(log));
      expect(back.problems, isEmpty);
      expect(back.entries.length, 3);
      expect(back.verdict.isIntact, isTrue);
      expect(back.layoutVersion, auditCsvLayoutVersion);
      for (var i = 0; i < 3; i++) {
        expect(back.entries[i].hash, log.entries[i].hash);
        expect(back.entries[i].canonicalFields, log.entries[i].canonicalFields);
      }
    });

    test(
      'a cell edited in the exported file is caught, with the record named',
      () {
        final csv = _exportWholeLog(threeRecordLog());
        final tampered = csv.replaceFirst(
          ',exception,outsideGeofence,',
          ',present,,',
        );
        final back = parseAuditCsv(tampered);
        expect(back.problems, isEmpty); // it parses fine...
        final broken =
            back.verdict as ChainBroken; // ...and still does not verify
        expect(broken.index, 2);
        expect(broken.entryId, 'e3');
        expect(broken.breakKind, ChainBreak.contentAltered);
      },
    );

    test(
      'a single-session selection says it cannot be chain-verified alone',
      () {
        var log = threeRecordLog().withSession(testSession(id: 's2'));
        log = appendEntry(
          log,
          id: 'e4',
          sessionId: 's2',
          traineeCode: 'TR-002',
        );
        final csv = buildAuditCsv(
          log: log,
          sessionId: 's2',
          exportedAt: _exportedAt,
        );
        expect(csv, contains('SELECTION: session s2 only (1 of 4 records)'));
        expect(csv, contains('cannot be chain-verified on its own'));
        // And reading it back does report a break, which is correct.
        expect(parseAuditCsv(csv).verdict, isA<ChainBroken>());
      },
    );

    test('a file with a missing column is refused, not half-read', () {
      final csv = _exportWholeLog(
        threeRecordLog(),
      ).replaceFirst('entry_hash,', '');
      final back = parseAuditCsv(csv);
      expect(back.entries, isEmpty);
      expect(back.problems.single, contains('missing these columns'));
      expect(back.isUsable, isFalse);
    });

    test('a row with the wrong number of cells is reported, not skipped', () {
      final lines = _exportWholeLog(threeRecordLog()).split('\n');
      final i = lines.indexWhere((l) => l.contains('outsideGeofence'));
      lines[i] = '${lines[i]},extra';
      final back = parseAuditCsv(lines.join('\n'));
      expect(back.entries.length, 2);
      expect(back.problems.single, contains('cells where the header has'));
      expect(back.isUsable, isFalse);
    });

    test('a row that is not a record at all is reported', () {
      final lines = _exportWholeLog(threeRecordLog()).split('\n');
      final i = lines.indexWhere((l) => l.contains('outsideGeofence'));
      lines[i] = List<String>.filled(auditCsvColumns.length, '').join(',');
      final back = parseAuditCsv(lines.join('\n'));
      expect(back.problems.single, contains('could not be read as a record'));
    });

    test('something that is not an export of this tool is refused', () {
      final back = parseAuditCsv('name,present\nRamu,yes\n');
      expect(back.entries, isEmpty);
      expect(back.problems, isNotEmpty);
      expect(back.isUsable, isFalse);
    });

    test('an empty file yields nothing and is not called a clean import', () {
      final back = parseAuditCsv('');
      expect(back.entries, isEmpty);
      expect(back.isUsable, isFalse);
      expect(back.problems, isNotEmpty);
    });

    test('a file written by a different layout version is flagged', () {
      final csv = _exportWholeLog(
        threeRecordLog(),
      ).replaceFirst('layout $auditCsvLayoutVersion', 'layout att-csv.v99');
      final back = parseAuditCsv(csv);
      expect(back.layoutVersion, 'att-csv.v99');
      expect(back.problems.single, contains('columns may have moved'));
    });
  });

  group('the file name', () {
    test('carries no trainee identifier', () {
      final name = auditCsvFileName('s1', _exportedAt);
      expect(name, 'attendance-s1-2026-07-14T15-30-00-000Z.csv');
      expect(name.contains('TR-'), isFalse);
    });

    test('strips anything a file system would choke on', () {
      expect(
        auditCsvFileName('s1/../etc', _exportedAt),
        startsWith('attendance-s1etc-'),
      );
    });
  });

  group('the plain-text summary', () {
    test(
      'reports present, exceptions and not-marked as three separate states',
      () {
        final log = threeRecordLog().withSession(
          testSession(
            roster: const <String>['TR-001', 'TR-002', 'TR-003', 'TR-004'],
          ),
        );
        final text = buildSessionSummary(
          log: log,
          session: log.sessionById('s1')!,
        );
        expect(text, contains('Roster 4'));
        expect(text, contains('Recorded present 2'));
        expect(text, contains('Exceptions 1'));
        expect(text, contains('Not marked 1'));
        expect(text, contains('not marked · TR-004'));
        expect(text, contains('exception · TR-003 · Outside the geofence'));
        expect(text, contains('not proof of attendance'));
      },
    );
  });
}
