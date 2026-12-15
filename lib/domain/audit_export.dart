/// The audit export layout — the ONLY place in this tool where it is defined.
///
/// **This layout is this tool's own working layout. It is not a prescribed
/// scheme format.** No published PMKVY, state skilling-mission or TESDA
/// attendance file layout is reproduced here, because none could be quoted
/// with confidence; the columns below are what this tool needs in order to
/// hand over a log that can be re-checked. Before anything is filed, the
/// layout has to be compared with the requirement actually in force. That
/// notice is printed at the top of every file this code writes, shown in the
/// app beside the export button, and repeated in the README and the explainer
/// site.
///
/// The export is also the whole of this tool's "sync": there is no server.
/// [buildAuditCsv] writes one file on the phone; [parseAuditCsv] reads one
/// back and re-verifies the chain, so a log can be moved to another device or
/// to an auditor and checked there. Until somebody receives the file, nothing
/// has left the phone, and the app never calls that synced.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'attendance_entry.dart';
import 'attendance_log.dart';
import 'chain.dart';
import 'evidence_claim.dart';
import 'geo.dart';
import 'session.dart';

/// Version stamp of the layout, written into every file and checked on import.
const String auditCsvLayoutVersion = 'att-csv.v1';

/// The columns, in order. Column names are what the importer matches on, so
/// the order here can change without breaking a file written earlier.
const List<String> auditCsvColumns = <String>[
  'row_no',
  'entry_id',
  'session_id',
  'batch_code',
  'centre_name',
  'trainee_code',
  'status',
  'exception_reason',
  'session_scheduled_start_utc',
  'recorded_at_utc',
  'latitude',
  'longitude',
  'accuracy_m',
  'distance_from_centre_m',
  'geofence_radius_m',
  'photo_sha256',
  'qr_payload',
  'supersedes_entry_id',
  'note',
  'previous_hash',
  'entry_hash',
  'what_this_record_means',
];

/// Columns the importer derives rather than reads, listed so it is obvious
/// which cells carry the record and which are there for a human.
const Set<String> auditCsvDerivedColumns = <String>{
  'row_no',
  'batch_code',
  'centre_name',
  'what_this_record_means',
};

/// The export file's name. It carries this tool's own session id and a
/// time-stamp and **never a trainee code, a name or any other identifier**,
/// because a file name is read by every system it passes through.
String auditCsvFileName(String sessionId, DateTime exportedAt) {
  final stamp = exportedAt.toUtc().toIso8601String().replaceAll(
    RegExp(r'[:.]'),
    '-',
  );
  final safeSession = sessionId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  return 'attendance-$safeSession-$stamp.csv';
}

String _csvField(String raw) {
  if (raw.contains(',') ||
      raw.contains('"') ||
      raw.contains('\n') ||
      raw.contains('\r')) {
    return '"${raw.replaceAll('"', '""')}"';
  }
  return raw;
}

String _csvRow(List<String> cells) => cells.map(_csvField).join(',');

/// Splits one CSV line, honouring quotes and doubled quotes.
List<String> splitCsvLine(String line) {
  final out = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buffer.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      out.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  out.add(buffer.toString());
  return out;
}

String _human(AttendanceEntry e) => switch (e.status) {
  MarkStatus.present =>
    'Recorded as present: a roster code was scanned, a photograph was taken '
        'and the fix was inside the geofence. Recorded evidence, not proof of '
        'who held the phone.',
  MarkStatus.exception =>
    'NOT attendance. ${e.reason?.explanation ?? 'A check did not pass.'}',
  MarkStatus.correction =>
    'Correction superseding record ${e.supersedesEntryId ?? ''}. The record it '
        'supersedes stays in this file above.',
};

/// Writes one export file.
///
/// [sessionId] limits the file to one session; pass `null` for the whole log.
/// The chain verdict is taken over the WHOLE log, not the selection, because a
/// subset of a chain cannot be verified on its own — and the file says so.
String buildAuditCsv({
  required AttendanceLog log,
  required String? sessionId,
  required DateTime exportedAt,
}) {
  final selected = sessionId == null
      ? log.entries
      : log.entriesForSession(sessionId);
  final verdict = log.verify();
  final draft = log.parameters.draftReason;

  final lines = <String>[
    '# Open MSME · audit-grade-attendance · layout $auditCsvLayoutVersion',
    '# LAYOUT NOTICE: ${EvidenceClaim.layoutIsOurs}',
    '# STATUS: ${draft ?? 'FINAL — the coordinator has confirmed the parameter set matches the current scheme rules.'}',
    '# EVIDENCE: ${EvidenceClaim.headline}',
    '# SUPPORTS: ${EvidenceClaim.supports}',
    for (final limit in EvidenceClaim.doesNotSupport)
      '# DOES NOT SUPPORT: $limit',
    '# EXPORT IS NOT SYNC: ${EvidenceClaim.exportIsNotSync}',
    '# CHAIN (whole log, ${log.entries.length} records): ${switch (verdict) {
      ChainIntact(:final recordCount) => 'intact — all $recordCount records verified on this device at export time',
      ChainBroken(:final explanation) => 'BROKEN — $explanation',
    }}',
    if (sessionId != null)
      '# SELECTION: session $sessionId only (${selected.length} of ${log.entries.length} records). A selection cannot be chain-verified on its own; export the whole log to let a third party re-walk it.',
    for (final anomaly in log.clockAnomalies)
      '# CLOCK ANOMALY: ${anomaly.explanation}',
    '# Exported at ${exportedAt.toUtc().toIso8601String()} by the device clock.',
    _csvRow(auditCsvColumns),
  ];

  for (var i = 0; i < selected.length; i++) {
    final e = selected[i];
    final session = log.sessionById(e.sessionId);
    lines.add(
      _csvRow(<String>[
        '${i + 1}',
        e.id,
        e.sessionId,
        session?.batchCode ?? '',
        session?.centreName ?? '',
        e.traineeCode,
        e.status.name,
        e.reason?.name ?? '',
        e.sessionScheduledStart.toUtc().toIso8601String(),
        e.recordedAt.toUtc().toIso8601String(),
        e.location?.canonicalLatitude ?? '',
        e.location?.canonicalLongitude ?? '',
        e.accuracyMetres?.toStringAsFixed(1) ?? '',
        e.distanceFromCentreMetres?.toStringAsFixed(1) ?? '',
        '${e.radiusMetres}',
        e.photoSha256 ?? '',
        e.qrPayload ?? '',
        e.supersedesEntryId ?? '',
        e.note,
        e.previousHash,
        e.hash,
        _human(e),
      ]),
    );
  }

  return '${lines.join('\n')}\n';
}

/// A file read back in.
class ImportedLog {
  const ImportedLog({
    required this.entries,
    required this.verdict,
    required this.problems,
    required this.layoutVersion,
  });

  final List<AttendanceEntry> entries;

  /// The chain re-walked over the imported records. A file exported as a
  /// single-session selection will usually report [ChainBroken] because the
  /// records in between are missing — that is correct, not a bug, and the
  /// export file says so.
  final ChainVerdict verdict;

  /// Anything that could not be read. Never empty-and-silent: a file that
  /// yields no records and no problems is reported by the caller as an empty
  /// file, not as a clean import.
  final List<String> problems;

  /// The layout version found in the file, or `null` when the file carried
  /// none — which means it was not written by this tool.
  final String? layoutVersion;

  bool get isUsable => entries.isNotEmpty && problems.isEmpty;
}

/// Reads an export file back and re-verifies it.
ImportedLog parseAuditCsv(String text) {
  final problems = <String>[];
  String? layoutVersion;
  List<String>? header;
  final entries = <AttendanceEntry>[];
  var dataRows = 0;

  final lines = text.split(RegExp(r'\r?\n'));
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    if (line.startsWith('#')) {
      final marker = RegExp(r'layout\s+(\S+)').firstMatch(line);
      if (marker != null && layoutVersion == null) {
        layoutVersion = marker.group(1);
      }
      continue;
    }
    final cells = splitCsvLine(line);
    if (header == null) {
      header = cells.map((c) => c.trim()).toList();
      final missing = auditCsvColumns
          .where((c) => !auditCsvDerivedColumns.contains(c))
          .where((c) => !header!.contains(c))
          .toList();
      if (missing.isNotEmpty) {
        problems.add(
          'The file is missing these columns: ${missing.join(', ')}.',
        );
        return ImportedLog(
          entries: const <AttendanceEntry>[],
          verdict: const ChainIntact(0),
          problems: problems,
          layoutVersion: layoutVersion,
        );
      }
      continue;
    }

    dataRows++;
    if (cells.length != header.length) {
      problems.add(
        'Row $dataRows has ${cells.length} cells where the header has '
        '${header.length}.',
      );
      continue;
    }
    final map = <String, String>{
      for (var i = 0; i < header.length; i++) header[i]: cells[i],
    };
    final entry = _entryFromRow(map);
    if (entry == null) {
      problems.add(
        'Row $dataRows could not be read as a record '
        '(entry_id "${map['entry_id'] ?? ''}").',
      );
      continue;
    }
    entries.add(entry);
  }

  if (header == null) {
    problems.add(
      'No column header was found: this is not an export from this tool.',
    );
  }
  if (layoutVersion != null && layoutVersion != auditCsvLayoutVersion) {
    problems.add(
      'The file says layout $layoutVersion; this build writes '
      '$auditCsvLayoutVersion. The columns may have moved.',
    );
  }

  return ImportedLog(
    entries: entries,
    verdict: verifyChain(entries),
    problems: problems,
    layoutVersion: layoutVersion,
  );
}

double? _num(String? raw) =>
    (raw == null || raw.isEmpty) ? null : double.tryParse(raw);

String? _orNull(String? raw) => (raw == null || raw.isEmpty) ? null : raw;

AttendanceEntry? _entryFromRow(Map<String, String> row) {
  final id = row['entry_id'] ?? '';
  final recordedAt = DateTime.tryParse(row['recorded_at_utc'] ?? '');
  final scheduled = DateTime.tryParse(row['session_scheduled_start_utc'] ?? '');
  final hash = row['entry_hash'] ?? '';
  final previousHash = row['previous_hash'] ?? '';
  final status = MarkStatus.values
      .where((s) => s.name == (row['status'] ?? ''))
      .firstOrNull;
  if (id.isEmpty ||
      recordedAt == null ||
      scheduled == null ||
      hash.isEmpty ||
      previousHash.isEmpty ||
      status == null) {
    return null;
  }
  final lat = _num(row['latitude']);
  final lon = _num(row['longitude']);
  final radius = int.tryParse(row['geofence_radius_m'] ?? '');
  if (radius == null) return null;
  return AttendanceEntry(
    id: id,
    sessionId: row['session_id'] ?? '',
    traineeCode: row['trainee_code'] ?? '',
    status: status,
    reason: ExceptionReason.byName(row['exception_reason'] ?? ''),
    sessionScheduledStart: scheduled.toUtc(),
    recordedAt: recordedAt.toUtc(),
    location: (lat != null && lon != null) ? GeoPoint(lat, lon) : null,
    accuracyMetres: _num(row['accuracy_m']),
    distanceFromCentreMetres: _num(row['distance_from_centre_m']),
    radiusMetres: radius,
    photoSha256: _orNull(row['photo_sha256']),
    qrPayload: _orNull(row['qr_payload']),
    supersedesEntryId: _orNull(row['supersedes_entry_id']),
    note: row['note'] ?? '',
    previousHash: previousHash,
    hash: hash,
  );
}

/// A plain-text roster summary for a session, for a coordinator who wants to
/// read the state rather than open a spreadsheet. Derived entirely from the
/// records; the unmarked roster is its own line and is never folded into
/// either of the other two.
String buildSessionSummary({
  required AttendanceLog log,
  required Session session,
}) {
  final present = log.presentEntriesForSession(session.id);
  final exceptions = log
      .effectiveEntriesForSession(session.id)
      .where((e) => e.status == MarkStatus.exception)
      .toList();
  final unmarked = log.unmarkedRoster(session);
  final buffer = StringBuffer()
    ..writeln('${session.batchCode} · ${session.centreName}')
    ..writeln(
      'Session ${session.scheduledStart.toUtc().toIso8601String()} '
      '— ${session.scheduledEnd.toUtc().toIso8601String()} (UTC)',
    )
    ..writeln('Roster ${session.enrolledQrCodes.length}')
    ..writeln('Recorded present ${present.length}')
    ..writeln('Exceptions ${exceptions.length}')
    ..writeln('Not marked ${unmarked.length}')
    ..writeln('')
    ..writeln(EvidenceClaim.headline);
  for (final e in exceptions) {
    buffer.writeln('  exception · ${e.traineeCode} · ${e.reason?.label ?? ''}');
  }
  for (final code in unmarked) {
    buffer.writeln('  not marked · $code');
  }
  return buffer.toString();
}
