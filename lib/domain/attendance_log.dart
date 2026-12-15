/// The whole document this app holds: the sessions, the append-only record
/// chain, and the coordinator's parameter set.
///
/// Nothing here stores a total. Every count, every percentage and every roster
/// status is derived by replaying the records, so there is no stored number
/// that can disagree with the chain it came from.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'attendance_entry.dart';
import 'chain.dart';
import 'scheme_parameters.dart';
import 'session.dart';

/// A record whose recorded time is earlier than the record in front of it.
/// Not a chain break — the chain says nothing about clocks — but a real
/// spoofing signal, so it is surfaced on its own.
class ClockAnomaly {
  const ClockAnomaly({
    required this.index,
    required this.entryId,
    required this.recordedAt,
    required this.previousRecordedAt,
  });

  final int index;
  final String entryId;
  final DateTime recordedAt;
  final DateTime previousRecordedAt;

  String get explanation =>
      'Record ${index + 1} ($entryId) is stamped '
      '${recordedAt.toIso8601String()}, which is before the record in front of '
      'it (${previousRecordedAt.toIso8601String()}). The device clock was '
      'moved back.';
}

/// How one trainee stands in one batch, derived from the records.
class AttendanceTally {
  const AttendanceTally({
    required this.traineeCode,
    required this.sessionsCounted,
    required this.sessionsPresent,
    required this.thresholdPercent,
  });

  final String traineeCode;

  /// Sessions of this batch that the tally looked at.
  final int sessionsCounted;

  /// Of those, the ones with a present record for this trainee.
  final int sessionsPresent;

  /// The coordinator-entered minimum, or `null` when none has been entered.
  final int? thresholdPercent;

  /// Rounded **down** to a whole percent for display. The threshold test below
  /// does not use this figure; it compares the exact ratio, so a trainee is
  /// never failed by a rounding step.
  int get percentFloor =>
      sessionsCounted == 0 ? 0 : (sessionsPresent * 100) ~/ sessionsCounted;

  /// `null` when no threshold has been supplied — in which case this tool
  /// states the percentage and refuses to call anyone eligible or ineligible.
  bool? get meetsThreshold {
    final t = thresholdPercent;
    if (t == null || sessionsCounted == 0) return null;
    return sessionsPresent * 100 >= t * sessionsCounted;
  }

  /// The rule behind the read-out, shown with it — never a bare yes or no.
  String get ruleText => thresholdPercent == null
      ? 'No minimum attendance has been entered in this tool, so there is no '
            'verdict here: $sessionsPresent of $sessionsCounted sessions were '
            'recorded as present. Read the current PMKVY, state skilling '
            'mission or TESDA scholarship terms and enter the figure they '
            'state.'
      : 'Measured against a minimum of $thresholdPercent%, entered by the '
            'coordinator and NOT verified by this tool against any published '
            'scheme document: $sessionsPresent of $sessionsCounted sessions '
            'recorded as present. This tool does not make anyone eligible, '
            'compliant or certified.';
}

/// The document.
class AttendanceLog {
  const AttendanceLog({
    required this.sessions,
    required this.entries,
    required this.parameters,
    required this.lastExportedAt,
  });

  static final AttendanceLog empty = AttendanceLog(
    sessions: const <Session>[],
    entries: const <AttendanceEntry>[],
    parameters: SchemeParameters.initial(),
    lastExportedAt: const <String, DateTime>{},
  );

  final List<Session> sessions;

  /// Append-only, in the order the records were written. The chain is taken
  /// over exactly this order.
  final List<AttendanceEntry> entries;

  final SchemeParameters parameters;

  /// When each session was last written to an export file. An export is a file
  /// on this phone that you then hand over; it is not a sync, and this map is
  /// never described as one.
  final Map<String, DateTime> lastExportedAt;

  /// The hash of the last record, which the next record must point at.
  String get headHash => entries.isEmpty ? genesisHash : entries.last.hash;

  /// The newest recording time in the log, used to catch a clock moved back.
  DateTime? get lastRecordedAt =>
      entries.isEmpty ? null : entries.last.recordedAt;

  /// Re-walks the chain and names the first record that does not add up.
  ChainVerdict verify() => verifyChain(entries);

  /// Records whose stamp is earlier than their predecessor's.
  List<ClockAnomaly> get clockAnomalies {
    final out = <ClockAnomaly>[];
    for (var i = 1; i < entries.length; i++) {
      final previous = entries[i - 1].recordedAt;
      final current = entries[i].recordedAt;
      if (current.isBefore(previous)) {
        out.add(
          ClockAnomaly(
            index: i,
            entryId: entries[i].id,
            recordedAt: current,
            previousRecordedAt: previous,
          ),
        );
      }
    }
    return out;
  }

  /// Ids of records that a later correction supersedes. They stay in the file
  /// and in the export; they just stop counting.
  Set<String> get supersededIds => <String>{
    for (final e in entries)
      if (e.supersedesEntryId != null) e.supersedesEntryId!,
  };

  List<AttendanceEntry> entriesForSession(String sessionId) =>
      entries.where((e) => e.sessionId == sessionId).toList(growable: false);

  /// Records for a session that have not been superseded.
  List<AttendanceEntry> effectiveEntriesForSession(String sessionId) {
    final dead = supersededIds;
    return entries
        .where((e) => e.sessionId == sessionId && !dead.contains(e.id))
        .toList(growable: false);
  }

  List<AttendanceEntry> presentEntriesForSession(String sessionId) =>
      effectiveEntriesForSession(
        sessionId,
      ).where((e) => e.countsAsPresent).toList(growable: false);

  int presentCount(String sessionId) =>
      presentEntriesForSession(sessionId).length;

  int exceptionCount(String sessionId) => effectiveEntriesForSession(
    sessionId,
  ).where((e) => e.status == MarkStatus.exception).length;

  /// Roster codes in a session with no effective record at all. Shown as
  /// "not marked", which is its own state — never folded into present and
  /// never left blank.
  List<String> unmarkedRoster(Session session) {
    final seen = effectiveEntriesForSession(
      session.id,
    ).map((e) => Session.normaliseQrCode(e.traineeCode)).toSet();
    return session.enrolledQrCodes
        .where((c) => !seen.contains(Session.normaliseQrCode(c)))
        .toList(growable: false);
  }

  Session? sessionById(String id) =>
      sessions.where((s) => s.id == id).firstOrNull;

  List<Session> sessionsForBatch(String batchCode) =>
      sessions.where((s) => s.batchCode == batchCode).toList(growable: false);

  /// Replays the records to work out where one trainee stands in one batch.
  AttendanceTally tallyFor({
    required String traineeCode,
    required String batchCode,
  }) {
    final batch = sessionsForBatch(batchCode);
    final needle = Session.normaliseQrCode(traineeCode);
    var present = 0;
    for (final session in batch) {
      final marked = presentEntriesForSession(
        session.id,
      ).any((e) => Session.normaliseQrCode(e.traineeCode) == needle);
      if (marked) present++;
    }
    return AttendanceTally(
      traineeCode: traineeCode,
      sessionsCounted: batch.length,
      sessionsPresent: present,
      thresholdPercent: parameters.minimumAttendancePercent.value,
    );
  }

  /// Selfie content addresses belonging to records older than the retention
  /// window, so the data layer can delete those files. The records keep their
  /// hashes, so the chain still verifies after a purge.
  List<String> photoHashesToPurge(DateTime now, int? retentionDays) {
    if (retentionDays == null || retentionDays <= 0) return const <String>[];
    final cutoff = now.toUtc().subtract(Duration(days: retentionDays));
    return <String>{
      for (final e in entries)
        if (e.photoSha256 != null && e.recordedAt.isBefore(cutoff))
          e.photoSha256!,
    }.toList(growable: false);
  }

  AttendanceLog withEntry(AttendanceEntry entry) => AttendanceLog(
    sessions: sessions,
    entries: <AttendanceEntry>[...entries, entry],
    parameters: parameters,
    lastExportedAt: lastExportedAt,
  );

  AttendanceLog withSession(Session session) {
    final next = <Session>[
      for (final s in sessions)
        if (s.id == session.id) session else s,
    ];
    if (!next.any((s) => s.id == session.id)) next.add(session);
    next.sort((a, b) => b.scheduledStart.compareTo(a.scheduledStart));
    return AttendanceLog(
      sessions: next,
      entries: entries,
      parameters: parameters,
      lastExportedAt: lastExportedAt,
    );
  }

  AttendanceLog withParameters(SchemeParameters next) => AttendanceLog(
    sessions: sessions,
    entries: entries,
    parameters: next,
    lastExportedAt: lastExportedAt,
  );

  AttendanceLog withExportAt(String sessionId, DateTime at) => AttendanceLog(
    sessions: sessions,
    entries: entries,
    parameters: parameters,
    lastExportedAt: <String, DateTime>{
      ...lastExportedAt,
      sessionId: at.toUtc(),
    },
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'format': 'openmsme.audit-grade-attendance.v1',
    'sessions': sessions.map((s) => s.toJson()).toList(),
    'entries': entries.map((e) => e.toJson()).toList(),
    'parameters': parameters.toJson(),
    'lastExportedAt': lastExportedAt.map(
      (k, v) => MapEntry(k, v.toUtc().toIso8601String()),
    ),
  };

  /// Reads the document back. A record that cannot be parsed is reported in
  /// [LoadedLog.damagedRecords] rather than skipped quietly, because a log
  /// that silently loses records is exactly the failure this tool exists to
  /// make impossible.
  static LoadedLog fromJson(Map<String, Object?> json) {
    final rawSessions = json['sessions'];
    final rawEntries = json['entries'];
    final sessions = <Session>[];
    var damagedSessions = 0;
    if (rawSessions is List) {
      for (final raw in rawSessions) {
        final parsed = raw is Map<String, Object?>
            ? Session.fromJson(raw)
            : null;
        if (parsed == null) {
          damagedSessions++;
        } else {
          sessions.add(parsed);
        }
      }
    }
    final entries = <AttendanceEntry>[];
    var damagedRecords = 0;
    if (rawEntries is List) {
      for (final raw in rawEntries) {
        final parsed = raw is Map<String, Object?>
            ? AttendanceEntry.fromJson(raw)
            : null;
        if (parsed == null) {
          damagedRecords++;
        } else {
          entries.add(parsed);
        }
      }
    }
    final rawParams = json['parameters'];
    final rawExports = json['lastExportedAt'];
    final exports = <String, DateTime>{};
    if (rawExports is Map) {
      rawExports.forEach((k, v) {
        final at = DateTime.tryParse('$v');
        if (at != null) exports['$k'] = at.toUtc();
      });
    }
    sessions.sort((a, b) => b.scheduledStart.compareTo(a.scheduledStart));
    return LoadedLog(
      log: AttendanceLog(
        sessions: sessions,
        entries: entries,
        parameters: rawParams is Map<String, Object?>
            ? SchemeParameters.fromJson(rawParams)
            : SchemeParameters.initial(),
        lastExportedAt: exports,
      ),
      damagedRecords: damagedRecords,
      damagedSessions: damagedSessions,
    );
  }
}

/// A document read from storage, with anything that would not parse counted
/// rather than hidden.
class LoadedLog {
  const LoadedLog({
    required this.log,
    required this.damagedRecords,
    required this.damagedSessions,
  });

  final AttendanceLog log;
  final int damagedRecords;
  final int damagedSessions;

  bool get isClean => damagedRecords == 0 && damagedSessions == 0;
}
