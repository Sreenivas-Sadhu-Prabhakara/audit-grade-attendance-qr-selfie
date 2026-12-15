/// The hash chain that the words "tamper-evident" in this app rest on.
///
/// Every attendance record is hashed together with the hash of the record
/// before it, so changing, removing, reordering or inserting a record anywhere
/// in the file changes that record's hash and breaks the link to the next one.
/// [verifyChain] re-walks the whole file and names the **exact record** where
/// it first stops adding up.
///
/// What this proves, precisely: that the log has not been altered **after it
/// was recorded on this device**. Nothing more. It does not prove the selfie
/// is of the right person, it does not prove the GPS fix was genuine, and it
/// does not stop someone who controls the device from deleting the file and
/// starting a fresh chain. See [EvidenceClaim].
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The previous-hash of the first record in a chain: 64 zeroes.
const String genesisHash =
    '0000000000000000000000000000000000000000000000000000000000000000';

/// Hashes one record's canonical fields onto [previousHash].
///
/// [fields] is the record's content in a fixed order — see
/// `AttendanceEntry.canonicalFields`. It is JSON-encoded before hashing so
/// that a value containing a separator, a quote or a newline cannot be made
/// to look like a different set of fields.
String hashRecord(String previousHash, List<String> fields) {
  final payload = jsonEncode(<String>[previousHash, ...fields]);
  return sha256.convert(utf8.encode(payload)).toString();
}

/// Hashes arbitrary bytes, used for the content address of a selfie file.
String hashBytes(List<int> bytes) => sha256.convert(bytes).toString();

/// What a record has to expose for the chain to be checked.
abstract interface class ChainLink {
  /// Stable identifier of the record, quoted when the chain breaks.
  String get id;

  /// The hash this record claims its predecessor had.
  String get previousHash;

  /// The hash stored with this record.
  String get hash;

  /// The record's content, in the fixed order it was hashed in.
  List<String> get canonicalFields;
}

/// Why a chain stopped adding up.
enum ChainBreak {
  /// The record's stored hash is not the hash of its own content: the record
  /// itself was altered after it was written.
  contentAltered,

  /// The record points at a different predecessor than the one in front of
  /// it: a record was removed, inserted or reordered.
  linkBroken,
}

/// The outcome of re-walking a chain.
sealed class ChainVerdict {
  const ChainVerdict();

  /// True only when every record in the file verified.
  bool get isIntact => this is ChainIntact;
}

/// Every record verified.
final class ChainIntact extends ChainVerdict {
  const ChainIntact(this.recordCount);

  /// How many records were checked. Zero is intact — an empty log is not a
  /// broken one, but it is also not evidence of anything.
  final int recordCount;

  @override
  String toString() => 'intact ($recordCount records)';
}

/// The chain broke, and here is exactly where.
final class ChainBroken extends ChainVerdict {
  const ChainBroken({
    required this.index,
    required this.entryId,
    required this.breakKind,
    required this.expectedHash,
    required this.foundHash,
  });

  /// Zero-based position of the first record that did not verify.
  final int index;

  /// That record's id.
  final String entryId;

  final ChainBreak breakKind;

  /// The hash the chain requires at this point.
  final String expectedHash;

  /// The hash actually found there.
  final String foundHash;

  /// A sentence an auditor or a coordinator can read.
  String get explanation => switch (breakKind) {
    ChainBreak.contentAltered =>
      'Record ${index + 1} ($entryId) was changed after it was recorded: '
          'its contents hash to ${_short(expectedHash)} but the file stores '
          '${_short(foundHash)}.',
    ChainBreak.linkBroken =>
      'The chain is broken at record ${index + 1} ($entryId): it follows '
          '${_short(expectedHash)} but names ${_short(foundHash)} as the record '
          'before it, so a record was removed, inserted or reordered.',
  };

  static String _short(String hash) =>
      hash.length <= 12 ? hash : '${hash.substring(0, 12)}…';

  @override
  String toString() => 'broken at $index ($entryId, ${breakKind.name})';
}

/// Re-walks [records] in order and reports the first record that does not
/// verify, or [ChainIntact] when all of them do.
///
/// Both failure modes are checked for every record: the record's own content
/// against its stored hash, and its stored previous-hash against the record in
/// front of it.
ChainVerdict verifyChain(List<ChainLink> records) {
  var expectedPrevious = genesisHash;
  for (var i = 0; i < records.length; i++) {
    final record = records[i];
    if (record.previousHash != expectedPrevious) {
      return ChainBroken(
        index: i,
        entryId: record.id,
        breakKind: ChainBreak.linkBroken,
        expectedHash: expectedPrevious,
        foundHash: record.previousHash,
      );
    }
    final recomputed = hashRecord(record.previousHash, record.canonicalFields);
    if (recomputed != record.hash) {
      return ChainBroken(
        index: i,
        entryId: record.id,
        breakKind: ChainBreak.contentAltered,
        expectedHash: recomputed,
        foundHash: record.hash,
      );
    }
    expectedPrevious = record.hash;
  }
  return ChainIntact(records.length);
}
