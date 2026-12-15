/// A training session: when it is, where it is, and which QR codes belong to
/// the batch sitting in it.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'geo.dart';

/// One session of one batch at one centre.
///
/// A session is configuration, not evidence: it can be corrected before or
/// after marking. Anything a record is *judged against* — the scheduled start,
/// the radius, the distance the fix actually was — is copied into the record
/// and hashed there, so correcting a session later can never quietly rewrite
/// what an existing record says.
class Session {
  const Session({
    required this.id,
    required this.batchCode,
    required this.centreName,
    required this.scheduledStart,
    required this.scheduledEnd,
    required this.centre,
    required this.radiusMetres,
    required this.enrolledQrCodes,
  });

  final String id;

  /// The batch code the scheme knows this group by.
  final String batchCode;

  final String centreName;

  /// The session's own times, asserted by the coordinator. Kept apart from the
  /// moment a mark is recorded, which the device clock supplies.
  final DateTime scheduledStart;
  final DateTime scheduledEnd;

  /// The centre of the geofence. `null` until the coordinator stands at the
  /// centre and captures it; a session without one cannot be geofenced and so
  /// cannot produce a present mark.
  final GeoPoint? centre;

  /// Radius of the geofence in whole metres.
  final int radiusMetres;

  /// The QR codes enrolled in this batch — the roster. A scan that is not in
  /// this list is somebody else's code, or a code from another batch, and is
  /// never recorded as present.
  final List<String> enrolledQrCodes;

  /// How a scanned code is compared with the roster: trimmed, case-folded and
  /// stripped of the spacing a printed card sometimes carries.
  static String normaliseQrCode(String raw) =>
      raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');

  bool get hasRoster => enrolledQrCodes.isNotEmpty;

  bool get hasCentre => centre?.isPlausible ?? false;

  /// The trainee code a scan stands for, or `null` when the scan is not on
  /// this session's roster.
  String? traineeCodeFor(String scannedPayload) {
    final needle = normaliseQrCode(scannedPayload);
    for (final code in enrolledQrCodes) {
      if (normaliseQrCode(code) == needle) return code;
    }
    return null;
  }

  /// The window in which a mark counts as being at this session, widened by
  /// the coordinator's grace period at both ends.
  bool isWithinWindow(DateTime moment, int graceMinutes) {
    final grace = Duration(minutes: graceMinutes);
    return !moment.isBefore(scheduledStart.subtract(grace)) &&
        !moment.isAfter(scheduledEnd.add(grace));
  }

  Session copyWith({
    String? batchCode,
    String? centreName,
    DateTime? scheduledStart,
    DateTime? scheduledEnd,
    GeoPoint? centre,
    int? radiusMetres,
    List<String>? enrolledQrCodes,
  }) => Session(
    id: id,
    batchCode: batchCode ?? this.batchCode,
    centreName: centreName ?? this.centreName,
    scheduledStart: scheduledStart ?? this.scheduledStart,
    scheduledEnd: scheduledEnd ?? this.scheduledEnd,
    centre: centre ?? this.centre,
    radiusMetres: radiusMetres ?? this.radiusMetres,
    enrolledQrCodes: enrolledQrCodes ?? this.enrolledQrCodes,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'batchCode': batchCode,
    'centreName': centreName,
    'scheduledStart': scheduledStart.toUtc().toIso8601String(),
    'scheduledEnd': scheduledEnd.toUtc().toIso8601String(),
    'centreLatitude': centre?.latitude,
    'centreLongitude': centre?.longitude,
    'radiusMetres': radiusMetres,
    'enrolledQrCodes': enrolledQrCodes,
  };

  static Session? fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final start = DateTime.tryParse('${json['scheduledStart']}');
    final end = DateTime.tryParse('${json['scheduledEnd']}');
    if (id is! String || id.isEmpty || start == null || end == null) {
      return null;
    }
    final lat = json['centreLatitude'];
    final lon = json['centreLongitude'];
    final codes = json['enrolledQrCodes'];
    return Session(
      id: id,
      batchCode: '${json['batchCode'] ?? ''}',
      centreName: '${json['centreName'] ?? ''}',
      scheduledStart: start.toUtc(),
      scheduledEnd: end.toUtc(),
      centre: (lat is num && lon is num)
          ? GeoPoint(lat.toDouble(), lon.toDouble())
          : null,
      radiusMetres: json['radiusMetres'] is int
          ? json['radiusMetres']! as int
          : 100,
      enrolledQrCodes: codes is List
          ? codes.map((e) => '$e').where((e) => e.isNotEmpty).toList()
          : const <String>[],
    );
  }
}
