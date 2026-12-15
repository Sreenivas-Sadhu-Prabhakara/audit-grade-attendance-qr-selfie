/// One record in the attendance log.
///
/// The log is append-only. There is no edit path and no delete path anywhere
/// in this app: a correction is a NEW record naming the one it supersedes, and
/// both stay in the file and in the export. Counts and percentages are always
/// derived by replaying the records; no running total is ever stored.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'chain.dart';
import 'geo.dart';

/// What a mark attempt ended up as. There are exactly two outcomes, and a
/// check that did not pass can only ever be the second one.
enum MarkStatus {
  /// Every check passed.
  present,

  /// A check did not pass, and the record says which. Never counted as
  /// attendance, anywhere, by anything.
  exception,

  /// A coordinator's written correction to an earlier record, carrying the
  /// reason in its note. It supersedes but never erases.
  correction,
}

/// Why a mark attempt became an exception.
///
/// Every one of these is recorded as a record in the chain. None of them is
/// ever silently dropped, and none of them leaves a blank that a later export
/// could read as attended.
enum ExceptionReason {
  sessionRosterNotConfigured(
    'No roster on this session',
    'This session has no enrolled QR codes, so a scan cannot be checked '
        'against anything. Load the batch roster first.',
  ),
  sessionCentreNotConfigured(
    'No centre on this session',
    'This session has no captured centre point, so the geofence cannot be '
        'checked. Stand at the centre and capture it first.',
  ),
  clockBehindLastRecord(
    'Device clock is behind the last record',
    'The phone says this mark happened before a record already in the log. '
        'That is a clock that has been moved back — a known way to forge a '
        'time-stamp — so the mark is refused and this refusal is recorded.',
  ),
  qrUnreadable(
    'QR code unreadable',
    'The camera did not read a code. Nothing was identified, so nothing can '
        'be marked present.',
  ),
  qrNotOnRoster(
    'QR code is not on this roster',
    'A code was read but it is not enrolled in this batch. It may belong to '
        'another batch, or to nobody.',
  ),
  alreadyMarked(
    'Already marked for this session',
    'This trainee already has a record for this session. A second mark is '
        'kept as an exception so that the duplicate attempt itself is visible, '
        'and the attendance count does not move.',
  ),
  outsideSessionWindow(
    'Outside the session window',
    'The mark was made outside the session times plus the coordinator’s '
        'grace period.',
  ),
  selfieMissing(
    'No selfie captured',
    'The camera returned no photograph. Without it there is no image evidence '
        'at all, so this is not recorded as present.',
  ),
  locationUnavailable(
    'Location unavailable',
    'The phone gave no usable fix — location switched off, permission refused, '
        'or no signal indoors. Being unable to check the geofence is not the '
        'same as passing it.',
  ),
  locationTooImprecise(
    'Location fix too coarse to place the phone',
    'The fix arrived, but the phone’s own reported accuracy is wider than '
        'the geofence, so it cannot show the phone was inside. A coarse fix is '
        'not a pass.',
  ),
  outsideGeofence(
    'Outside the geofence',
    'The fix places the phone further from the centre than the radius allows.',
  );

  const ExceptionReason(this.label, this.explanation);

  /// Short wording for a list or a column.
  final String label;

  /// The sentence shown to the coordinator and written into the export.
  final String explanation;

  static ExceptionReason? byName(String raw) {
    for (final r in ExceptionReason.values) {
      if (r.name == raw) return r;
    }
    return null;
  }
}

/// Placeholder trainee code used when the scan produced nothing to identify.
/// Never blank, so no export cell can be mistaken for a missing value.
const String unidentifiedTraineeCode = 'UNIDENTIFIED';

/// Collapses a note onto one line before it is hashed.
///
/// A record is one line in the audit file, and the note is the only free-text
/// field in it. Folding line breaks here — **before** the hash is taken, not
/// while writing the file — means the exported row and the stored record hash
/// identically, so a legitimate export always re-verifies.
String singleLineNote(String raw) =>
    raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

String _fixed(double? value, int places) =>
    value == null ? '' : value.toStringAsFixed(places);

double? _parseDouble(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String && raw.isNotEmpty) return double.tryParse(raw);
  return null;
}

/// One immutable record. Once written it is never modified.
class AttendanceEntry implements ChainLink {
  const AttendanceEntry({
    required this.id,
    required this.sessionId,
    required this.traineeCode,
    required this.status,
    required this.reason,
    required this.sessionScheduledStart,
    required this.recordedAt,
    required this.location,
    required this.accuracyMetres,
    required this.distanceFromCentreMetres,
    required this.radiusMetres,
    required this.photoSha256,
    required this.qrPayload,
    required this.supersedesEntryId,
    required this.note,
    required this.previousHash,
    required this.hash,
  });

  /// Builds a record, computing its hash from [previousHash] and its own
  /// content. This is the only constructor the app uses when recording; the
  /// unnamed one exists so that a record read back from a file keeps the hash
  /// that was stored with it, which is what makes tampering detectable.
  factory AttendanceEntry.link({
    required String id,
    required String sessionId,
    required String traineeCode,
    required MarkStatus status,
    required ExceptionReason? reason,
    required DateTime sessionScheduledStart,
    required DateTime recordedAt,
    required GeoPoint? location,
    required double? accuracyMetres,
    required double? distanceFromCentreMetres,
    required int radiusMetres,
    required String? photoSha256,
    required String? qrPayload,
    required String? supersedesEntryId,
    required String note,
    required String previousHash,
  }) {
    final fields = canonicalFieldsOf(
      id: id,
      sessionId: sessionId,
      traineeCode: traineeCode,
      status: status,
      reason: reason,
      sessionScheduledStart: sessionScheduledStart,
      recordedAt: recordedAt,
      location: location,
      accuracyMetres: accuracyMetres,
      distanceFromCentreMetres: distanceFromCentreMetres,
      radiusMetres: radiusMetres,
      photoSha256: photoSha256,
      qrPayload: qrPayload,
      supersedesEntryId: supersedesEntryId,
      note: singleLineNote(note),
    );
    return AttendanceEntry(
      id: id,
      sessionId: sessionId,
      traineeCode: traineeCode,
      status: status,
      reason: reason,
      sessionScheduledStart: sessionScheduledStart.toUtc(),
      recordedAt: recordedAt.toUtc(),
      location: location,
      accuracyMetres: accuracyMetres,
      distanceFromCentreMetres: distanceFromCentreMetres,
      radiusMetres: radiusMetres,
      photoSha256: photoSha256,
      qrPayload: qrPayload,
      supersedesEntryId: supersedesEntryId,
      note: singleLineNote(note),
      previousHash: previousHash,
      hash: hashRecord(previousHash, fields),
    );
  }

  @override
  final String id;

  final String sessionId;

  /// The scheme's own code for the trainee, taken from the scanned QR. Never a
  /// name, never a phone number, never an Aadhaar or PhilSys number.
  final String traineeCode;

  final MarkStatus status;

  /// Set exactly when [status] is [MarkStatus.exception].
  final ExceptionReason? reason;

  /// The session time the coordinator asserted, copied in at recording time.
  final DateTime sessionScheduledStart;

  /// When the device clock said this record was written. A recording time, not
  /// a claim about when the trainee arrived.
  final DateTime recordedAt;

  final GeoPoint? location;
  final double? accuracyMetres;
  final double? distanceFromCentreMetres;

  /// The radius this record was judged against, pinned so a later change to
  /// the session cannot rewrite the judgement.
  final int radiusMetres;

  /// Content address of the selfie file: the hash of its bytes. The photo can
  /// be deleted under the retention policy and the chain still verifies,
  /// because only this hash was ever part of it.
  final String? photoSha256;

  final String? qrPayload;

  /// Set on a correction, naming the record it supersedes.
  final String? supersedesEntryId;

  final String note;

  @override
  final String previousHash;

  @override
  final String hash;

  /// True when this record counts towards attendance. Only ever
  /// [MarkStatus.present]; being unable to run a check never counts.
  bool get countsAsPresent => status == MarkStatus.present;

  /// The field order the hash is taken over. Changing this list invalidates
  /// every chain ever written by this tool, so it is versioned.
  static const String formatVersion = 'att.v1';

  static List<String> canonicalFieldsOf({
    required String id,
    required String sessionId,
    required String traineeCode,
    required MarkStatus status,
    required ExceptionReason? reason,
    required DateTime sessionScheduledStart,
    required DateTime recordedAt,
    required GeoPoint? location,
    required double? accuracyMetres,
    required double? distanceFromCentreMetres,
    required int radiusMetres,
    required String? photoSha256,
    required String? qrPayload,
    required String? supersedesEntryId,
    required String note,
  }) => <String>[
    formatVersion,
    id,
    sessionId,
    traineeCode,
    status.name,
    reason?.name ?? '',
    sessionScheduledStart.toUtc().toIso8601String(),
    recordedAt.toUtc().toIso8601String(),
    location?.canonicalLatitude ?? '',
    location?.canonicalLongitude ?? '',
    _fixed(accuracyMetres, 1),
    _fixed(distanceFromCentreMetres, 1),
    '$radiusMetres',
    photoSha256 ?? '',
    qrPayload ?? '',
    supersedesEntryId ?? '',
    note,
  ];

  @override
  List<String> get canonicalFields => canonicalFieldsOf(
    id: id,
    sessionId: sessionId,
    traineeCode: traineeCode,
    status: status,
    reason: reason,
    sessionScheduledStart: sessionScheduledStart,
    recordedAt: recordedAt,
    location: location,
    accuracyMetres: accuracyMetres,
    distanceFromCentreMetres: distanceFromCentreMetres,
    radiusMetres: radiusMetres,
    photoSha256: photoSha256,
    qrPayload: qrPayload,
    supersedesEntryId: supersedesEntryId,
    note: note,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'sessionId': sessionId,
    'traineeCode': traineeCode,
    'status': status.name,
    'reason': reason?.name,
    'sessionScheduledStart': sessionScheduledStart.toUtc().toIso8601String(),
    'recordedAt': recordedAt.toUtc().toIso8601String(),
    'latitude': location?.canonicalLatitude,
    'longitude': location?.canonicalLongitude,
    'accuracyMetres': _fixed(accuracyMetres, 1),
    'distanceFromCentreMetres': _fixed(distanceFromCentreMetres, 1),
    'radiusMetres': radiusMetres,
    'photoSha256': photoSha256,
    'qrPayload': qrPayload,
    'supersedesEntryId': supersedesEntryId,
    'note': note,
    'previousHash': previousHash,
    'hash': hash,
  };

  /// Reads a record back exactly as it was stored, hash included. A record
  /// that cannot be read at all is reported by the caller as a damaged file —
  /// never skipped quietly.
  static AttendanceEntry? fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final recordedAt = DateTime.tryParse('${json['recordedAt']}');
    final scheduled = DateTime.tryParse('${json['sessionScheduledStart']}');
    final hash = json['hash'];
    final previousHash = json['previousHash'];
    if (id is! String ||
        id.isEmpty ||
        recordedAt == null ||
        scheduled == null ||
        hash is! String ||
        previousHash is! String) {
      return null;
    }
    final lat = _parseDouble(json['latitude']);
    final lon = _parseDouble(json['longitude']);
    final statusName = '${json['status']}';
    final status = MarkStatus.values
        .where((s) => s.name == statusName)
        .firstOrNull;
    if (status == null) return null;
    return AttendanceEntry(
      id: id,
      sessionId: '${json['sessionId'] ?? ''}',
      traineeCode: '${json['traineeCode'] ?? ''}',
      status: status,
      reason: ExceptionReason.byName('${json['reason']}'),
      sessionScheduledStart: scheduled.toUtc(),
      recordedAt: recordedAt.toUtc(),
      location: (lat != null && lon != null) ? GeoPoint(lat, lon) : null,
      accuracyMetres: _parseDouble(json['accuracyMetres']),
      distanceFromCentreMetres: _parseDouble(json['distanceFromCentreMetres']),
      radiusMetres: json['radiusMetres'] is int
          ? json['radiusMetres']! as int
          : 0,
      photoSha256: _nullableString(json['photoSha256']),
      qrPayload: _nullableString(json['qrPayload']),
      supersedesEntryId: _nullableString(json['supersedesEntryId']),
      note: '${json['note'] ?? ''}',
      previousHash: previousHash,
      hash: hash,
    );
  }

  static String? _nullableString(Object? raw) {
    if (raw == null) return null;
    final s = '$raw';
    return s.isEmpty ? null : s;
  }
}
