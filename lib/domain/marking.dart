/// The decision: given what the device managed to capture, is this a present
/// mark or an exception, and which one?
///
/// The single rule of this file: **a check that did not pass can only ever
/// produce an exception.** There is no path through [decideMark] that returns
/// [MarkStatus.present] with a check skipped, and no path that returns nothing
/// at all — every attempt produces a decision, and every decision is written
/// into the log, so a failure is never a blank cell a later export could read
/// as attended.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'attendance_entry.dart';
import 'geo.dart';
import 'session.dart';

/// Everything the phone managed to collect for one mark attempt.
///
/// A `null` is always "the device could not get this", never "skip the check".
class CaptureAttempt {
  const CaptureAttempt({
    this.qrPayload,
    this.selfieSha256,
    this.location,
    this.accuracyMetres,
    this.captureNote = '',
  });

  /// The code the camera read, or `null` when it read nothing usable.
  final String? qrPayload;

  /// Content address of the selfie, or `null` when no photograph was taken.
  final String? selfieSha256;

  /// The position fix, or `null` when the phone gave none.
  final GeoPoint? location;

  /// The accuracy radius the phone itself reported for that fix, in metres.
  /// `null` alongside a fix means the phone would not say, which is treated as
  /// an unusable precision rather than a good one.
  final double? accuracyMetres;

  /// What the device reported while capturing — "location permission
  /// refused", "camera closed without a photo". Carried into the record.
  final String captureNote;
}

/// The decision, before it becomes a record.
class MarkDecision {
  const MarkDecision({
    required this.status,
    required this.reason,
    required this.traineeCode,
    required this.distanceFromCentreMetres,
    required this.note,
  });

  final MarkStatus status;

  /// Set exactly when [status] is [MarkStatus.exception].
  final ExceptionReason? reason;

  /// The roster code the scan resolved to, or [unidentifiedTraineeCode].
  final String traineeCode;

  final double? distanceFromCentreMetres;

  /// The capture note plus, for an exception, the rule that produced it.
  final String note;

  bool get isPresent => status == MarkStatus.present;

  /// The sentence shown on the decision screen.
  String get explanation =>
      reason?.explanation ??
      'Every check passed: a code on this roster, a photograph, and a fix '
          'inside the geofence. This is recorded evidence, not proof of who '
          'was holding the phone.';
}

/// Decides one mark attempt.
///
/// The checks run in this order, and the first one that fails is the recorded
/// reason:
///
/// 1. the session has a roster at all;
/// 2. the session has a captured centre at all;
/// 3. the device clock is not behind the last record already in the log;
/// 4. the camera read a code;
/// 5. that code is on this session's roster;
/// 6. this trainee is not already marked present for this session;
/// 7. the moment is inside the session window plus the grace period;
/// 8. a selfie was captured;
/// 9. a position fix arrived;
/// 10. that fix is precise enough to place the phone relative to the fence;
/// 11. the fix is inside the fence.
///
/// [presentEntriesForSession] must be the *effective* present records for this
/// session — superseded ones excluded. A previous **exception** never blocks a
/// retry: a trainee who failed the fence and then walked inside must be able to
/// mark again.
MarkDecision decideMark({
  required Session session,
  required CaptureAttempt attempt,
  required DateTime deviceNow,
  required DateTime? lastRecordedAt,
  required Iterable<AttendanceEntry> presentEntriesForSession,
  required int graceMinutes,
  required int? maxAccuracyMetres,
}) {
  final scanned = attempt.qrPayload?.trim();
  final resolved = (scanned == null || scanned.isEmpty)
      ? null
      : session.traineeCodeFor(scanned);
  final code = resolved ?? unidentifiedTraineeCode;

  MarkDecision fail(ExceptionReason reason, {double? distance}) => MarkDecision(
    status: MarkStatus.exception,
    reason: reason,
    traineeCode: code,
    distanceFromCentreMetres: distance,
    note: attempt.captureNote,
  );

  if (!session.hasRoster) {
    return fail(ExceptionReason.sessionRosterNotConfigured);
  }
  if (!session.hasCentre) {
    return fail(ExceptionReason.sessionCentreNotConfigured);
  }
  if (lastRecordedAt != null &&
      deviceNow.toUtc().isBefore(lastRecordedAt.toUtc())) {
    return fail(ExceptionReason.clockBehindLastRecord);
  }
  if (scanned == null || scanned.isEmpty) {
    return fail(ExceptionReason.qrUnreadable);
  }
  if (resolved == null) {
    return fail(ExceptionReason.qrNotOnRoster);
  }
  final alreadyPresent = presentEntriesForSession.any(
    (e) =>
        e.countsAsPresent &&
        Session.normaliseQrCode(e.traineeCode) ==
            Session.normaliseQrCode(resolved),
  );
  if (alreadyPresent) {
    return fail(ExceptionReason.alreadyMarked);
  }
  if (!session.isWithinWindow(deviceNow.toUtc(), graceMinutes)) {
    return fail(ExceptionReason.outsideSessionWindow);
  }
  if (attempt.selfieSha256 == null || attempt.selfieSha256!.isEmpty) {
    return fail(ExceptionReason.selfieMissing);
  }
  final fix = attempt.location;
  if (fix == null || !fix.isPlausible) {
    return fail(ExceptionReason.locationUnavailable);
  }

  final centre = session.centre!;
  final distance = distanceMetres(centre, fix);

  // A fix the phone cannot pin down more tightly than the fence is not a pass.
  // With no accuracy figure at all, the fence radius is the ceiling: the tool
  // will not treat silence as precision.
  final ceiling = maxAccuracyMetres ?? session.radiusMetres;
  final accuracy = attempt.accuracyMetres;
  if (accuracy == null || accuracy > ceiling) {
    return fail(ExceptionReason.locationTooImprecise, distance: distance);
  }
  if (distance > session.radiusMetres) {
    return fail(ExceptionReason.outsideGeofence, distance: distance);
  }

  return MarkDecision(
    status: MarkStatus.present,
    reason: null,
    traineeCode: resolved,
    distanceFromCentreMetres: distance,
    note: attempt.captureNote,
  );
}
