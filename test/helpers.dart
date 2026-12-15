/// Shared fixtures. Not a test file itself.
library;

import 'package:audit_grade_attendance/domain/attendance_entry.dart';
import 'package:audit_grade_attendance/domain/attendance_log.dart';
import 'package:audit_grade_attendance/domain/geo.dart';
import 'package:audit_grade_attendance/domain/session.dart';

/// A centre in Bengaluru, and a session running 10:00-13:00 UTC on a fixed day.
const GeoPoint centre = GeoPoint(12.971599, 77.594566);

/// A stand-in selfie content address.
const String photoA =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

Session testSession({
  String id = 's1',
  List<String> roster = const <String>['TR-001', 'TR-002', 'TR-003'],
  GeoPoint? at,
  int radiusMetres = 100,
}) => Session(
  id: id,
  batchCode: 'PMKVY-BATCH-7',
  centreName: 'Rajajinagar Skill Centre',
  scheduledStart: DateTime.utc(2026, 7, 14, 10),
  scheduledEnd: DateTime.utc(2026, 7, 14, 13),
  centre: at ?? centre,
  radiusMetres: radiusMetres,
  enrolledQrCodes: roster,
);

/// Appends a record onto [log], hashing it onto the current head.
AttendanceLog appendEntry(
  AttendanceLog log, {
  required String id,
  String sessionId = 's1',
  String traineeCode = 'TR-001',
  MarkStatus status = MarkStatus.present,
  ExceptionReason? reason,
  DateTime? recordedAt,
  GeoPoint? location,
  double? accuracyMetres = 8.0,
  double? distanceFromCentreMetres = 5.0,
  int radiusMetres = 100,
  String? photoSha256 = photoA,
  String? qrPayload = 'TR-001',
  String? supersedesEntryId,
  String note = '',
}) => log.withEntry(
  AttendanceEntry.link(
    id: id,
    sessionId: sessionId,
    traineeCode: traineeCode,
    status: status,
    reason: reason,
    sessionScheduledStart: DateTime.utc(2026, 7, 14, 10),
    recordedAt: recordedAt ?? DateTime.utc(2026, 7, 14, 10, 5),
    location: location ?? centre,
    accuracyMetres: accuracyMetres,
    distanceFromCentreMetres: distanceFromCentreMetres,
    radiusMetres: radiusMetres,
    photoSha256: photoSha256,
    qrPayload: qrPayload,
    supersedesEntryId: supersedesEntryId,
    note: note,
    previousHash: log.headHash,
  ),
);

/// A three-record log: two present marks and one geofence exception.
AttendanceLog threeRecordLog() {
  var log = AttendanceLog.empty.withSession(testSession());
  log = appendEntry(log, id: 'e1', traineeCode: 'TR-001', qrPayload: 'TR-001');
  log = appendEntry(
    log,
    id: 'e2',
    traineeCode: 'TR-002',
    qrPayload: 'TR-002',
    recordedAt: DateTime.utc(2026, 7, 14, 10, 7),
  );
  log = appendEntry(
    log,
    id: 'e3',
    traineeCode: 'TR-003',
    qrPayload: 'TR-003',
    status: MarkStatus.exception,
    reason: ExceptionReason.outsideGeofence,
    distanceFromCentreMetres: 480.0,
    recordedAt: DateTime.utc(2026, 7, 14, 10, 9),
  );
  return log;
}
