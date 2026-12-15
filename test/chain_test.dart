import 'dart:convert';

import 'package:audit_grade_attendance/domain/attendance_entry.dart';
import 'package:audit_grade_attendance/domain/attendance_log.dart';
import 'package:audit_grade_attendance/domain/chain.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// These tests are what the words "tamper-evident" in this app rest on. If any
/// of them fails, the claim comes out of the README, the UI and the export.
void main() {
  group('a chain that has not been touched', () {
    test('verifies, and the first record points at the genesis hash', () {
      final log = threeRecordLog();
      expect(log.entries.first.previousHash, genesisHash);
      expect(log.verify(), isA<ChainIntact>());
      expect((log.verify() as ChainIntact).recordCount, 3);
    });

    test('every record points at the hash of the one before it', () {
      final log = threeRecordLog();
      for (var i = 1; i < log.entries.length; i++) {
        expect(log.entries[i].previousHash, log.entries[i - 1].hash);
      }
    });

    test('an empty log is intact but holds nothing', () {
      final verdict = AttendanceLog.empty.verify();
      expect(verdict.isIntact, isTrue);
      expect((verdict as ChainIntact).recordCount, 0);
    });

    test('survives a save and a reload byte for byte', () {
      final log = threeRecordLog();
      final reloaded = AttendanceLog.fromJson(
        jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>,
      );
      expect(reloaded.isClean, isTrue);
      expect(reloaded.log.verify().isIntact, isTrue);
      expect(
        reloaded.log.entries.map((e) => e.hash),
        log.entries.map((e) => e.hash),
      );
    });
  });

  group('a stored record that somebody edited', () {
    /// Writes the log out, changes one cell in the stored JSON the way an
    /// operator with a file manager would, and reads it back.
    AttendanceLog mutateStored(
      AttendanceLog log,
      int index,
      String field,
      Object? value,
    ) {
      final doc = jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>;
      final rows = doc['entries']! as List;
      (rows[index] as Map<String, Object?>)[field] = value;
      return AttendanceLog.fromJson(doc).log;
    }

    test('an exception flipped to present is caught at that exact record', () {
      final tampered = mutateStored(threeRecordLog(), 2, 'status', 'present');
      final verdict = tampered.verify();
      expect(verdict, isA<ChainBroken>());
      final broken = verdict as ChainBroken;
      expect(broken.index, 2);
      expect(broken.entryId, 'e3');
      expect(broken.breakKind, ChainBreak.contentAltered);
      expect(broken.explanation, contains('e3'));
      expect(broken.explanation, contains('changed after it was recorded'));
    });

    test('a moved time-stamp is caught', () {
      final tampered = mutateStored(
        threeRecordLog(),
        1,
        'recordedAt',
        DateTime.utc(2026, 7, 14, 11, 30).toIso8601String(),
      );
      final broken = tampered.verify() as ChainBroken;
      expect(broken.index, 1);
      expect(broken.entryId, 'e2');
      expect(broken.breakKind, ChainBreak.contentAltered);
    });

    test('a swapped selfie hash is caught', () {
      final tampered = mutateStored(
        threeRecordLog(),
        0,
        'photoSha256',
        'b' * 64,
      );
      final broken = tampered.verify() as ChainBroken;
      expect(broken.index, 0);
      expect(broken.breakKind, ChainBreak.contentAltered);
    });

    test('a nudged co-ordinate is caught', () {
      final tampered = mutateStored(
        threeRecordLog(),
        2,
        'latitude',
        '12.971700',
      );
      final broken = tampered.verify() as ChainBroken;
      expect(broken.index, 2);
      expect(broken.breakKind, ChainBreak.contentAltered);
    });

    test('rewriting the hash to match the edit breaks the NEXT record', () {
      // The thorough forger recomputes the hash of the record they edited.
      // That makes the record itself consistent, and leaves the record after
      // it pointing at a hash nobody has any more.
      final log = threeRecordLog();
      final doc = jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>;
      final rows = doc['entries']! as List;
      final row = rows[0] as Map<String, Object?>;
      row['traineeCode'] = 'TR-009';
      final edited = AttendanceEntry.fromJson(row)!;
      row['hash'] = hashRecord(edited.previousHash, edited.canonicalFields);

      final tampered = AttendanceLog.fromJson(doc).log;
      final broken = tampered.verify() as ChainBroken;
      expect(broken.index, 1);
      expect(broken.entryId, 'e2');
      expect(broken.breakKind, ChainBreak.linkBroken);
      expect(broken.explanation, contains('removed, inserted or reordered'));
    });
  });

  group('records added, removed or reordered', () {
    test('a deleted middle record is caught at the one that followed it', () {
      final log = threeRecordLog();
      final doc = jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>;
      (doc['entries']! as List).removeAt(1);
      final broken = AttendanceLog.fromJson(doc).log.verify() as ChainBroken;
      expect(broken.index, 1);
      expect(broken.entryId, 'e3');
      expect(broken.breakKind, ChainBreak.linkBroken);
    });

    test('two records swapped round are caught at the first of them', () {
      final log = threeRecordLog();
      final doc = jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>;
      final rows = doc['entries']! as List;
      final first = rows[0];
      rows[0] = rows[1];
      rows[1] = first;
      final broken = AttendanceLog.fromJson(doc).log.verify() as ChainBroken;
      expect(broken.index, 0);
      expect(broken.breakKind, ChainBreak.linkBroken);
    });

    test('a record inserted at the front is caught at record one', () {
      final log = threeRecordLog();
      final doc = jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>;
      final rows = doc['entries']! as List;
      rows.insert(0, jsonDecode(jsonEncode(rows[0])));
      final broken = AttendanceLog.fromJson(doc).log.verify() as ChainBroken;
      // The duplicate is self-consistent and points at the genesis hash, so
      // the break shows up where the real first record follows it.
      expect(broken.index, 1);
      expect(broken.breakKind, ChainBreak.linkBroken);
    });
  });

  group('the hash itself', () {
    test('depends on the previous hash, not only on the content', () {
      final fields = threeRecordLog().entries.first.canonicalFields;
      expect(
        hashRecord(genesisHash, fields),
        isNot(hashRecord('f' * 64, fields)),
      );
    });

    test('cannot be forged by shifting text across field boundaries', () {
      // Without JSON-encoding the field list, ['a','b'] and ['a,b'] would hash
      // the same and a note could be made to look like a trainee code.
      expect(
        hashRecord(genesisHash, <String>['a', 'b']),
        isNot(hashRecord(genesisHash, <String>['a,b'])),
      );
      expect(
        hashRecord(genesisHash, <String>['a"', 'b']),
        isNot(hashRecord(genesisHash, <String>['a', '"b'])),
      );
    });

    test('is a 64-character hex sha-256 digest', () {
      final hash = threeRecordLog().entries.first.hash;
      expect(hash, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('hashBytes content-addresses a photo', () {
      expect(hashBytes(<int>[1, 2, 3]), hashBytes(<int>[1, 2, 3]));
      expect(hashBytes(<int>[1, 2, 3]), isNot(hashBytes(<int>[1, 2, 4])));
    });
  });
}
