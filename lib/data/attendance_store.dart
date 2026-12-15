import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../domain/attendance_entry.dart';
import '../domain/attendance_log.dart';
import '../domain/audit_export.dart';
import '../domain/marking.dart';
import '../domain/session.dart';
import 'capture_devices.dart';
import 'local_files.dart';

/// What an export produced, including whether it is still a draft.
class ExportOutcome {
  const ExportOutcome({
    required this.file,
    required this.fileName,
    required this.recordCount,
    required this.draftReason,
    required this.error,
  });

  final File? file;
  final String fileName;
  final int recordCount;

  /// Non-null while the parameter set is unconfirmed: the file is stamped
  /// DRAFT and must not be filed.
  final String? draftReason;

  final String? error;

  bool get isWritten => file != null && error == null;
}

/// Holds the one attendance document the app is showing, and is the only door
/// into it.
///
/// Every change goes through here and straight to the phone. The document is
/// append-only: this class has no method that edits or deletes a record, and
/// the only way a record's effect can change is a correction, which is itself
/// a new record.
class AttendanceStore extends ChangeNotifier {
  /// [files] is `null` when the phone would give the app no storage of its
  /// own. The app still opens and still says so, rather than refusing to start.
  AttendanceStore(this._files);

  final LocalFiles? _files;

  AttendanceLog _log = AttendanceLog.empty;
  AttendanceLog get log => _log;

  /// Set when the phone would not store the last change, so the UI can say so
  /// rather than implying the record is safe.
  String? _saveError;
  String? get saveError => _saveError;

  /// Set when the document on disk could not be fully read. Loudly surfaced:
  /// a log that quietly loses records is the failure this tool exists to make
  /// impossible.
  String? _loadProblem;
  String? get loadProblem => _loadProblem;

  bool _loaded = false;
  bool get isLoaded => _loaded;

  int _sequence = 0;

  /// Ids only have to be unique inside one phone's document, so the clock plus
  /// a counter is enough and keeps the app free of another dependency. They
  /// carry no trainee information.
  String _newId(String prefix) {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  Future<void> load() async {
    if (_files == null) {
      _loadProblem =
          'This phone would not give the app its own storage, so nothing can '
          'be recorded. Records made now would be lost.';
      _loaded = true;
      notifyListeners();
      return;
    }
    try {
      final raw = await _files.loadDocument();
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, Object?>) {
          final loaded = AttendanceLog.fromJson(decoded);
          _log = loaded.log;
          if (!loaded.isClean) {
            _loadProblem =
                'The attendance file is damaged: ${loaded.damagedRecords} '
                'record(s) and ${loaded.damagedSessions} session(s) could not '
                'be read. They are NOT in the counts below. Do not file an '
                'export from this phone until the file has been looked at.';
          }
        } else {
          _loadProblem = 'The attendance file is not in this tool’s format.';
        }
      }
    } on Exception catch (error) {
      _loadProblem = 'The attendance file could not be read: $error';
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _commit(AttendanceLog next) async {
    _log = next;
    notifyListeners();
    if (_files == null) {
      _saveError =
          'There is no storage on this phone: the change was NOT kept.';
      notifyListeners();
      return;
    }
    String? error;
    try {
      await _files.saveDocument(jsonEncode(next.toJson()));
    } on Exception catch (e) {
      error = 'This phone would not store the last change: $e';
    }
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  Future<void> saveSession(Session session) =>
      _commit(_log.withSession(session));

  Future<void> setParameter(String key, int? value) =>
      _commit(_log.withParameters(_log.parameters.withParameter(key, value)));

  Future<void> confirmParameters({required bool confirmed}) =>
      _commit(_log.withParameters(_log.parameters.withConfirmed(confirmed)));

  /// Records one mark attempt, whatever the device managed to capture.
  ///
  /// This is the only path that writes an attendance record, and it always
  /// writes one: a refused permission, an unreadable code or a fix outside the
  /// fence becomes an exception record naming the reason. Nothing is ever
  /// dropped, and nothing passes a check it did not pass.
  Future<AttendanceEntry> recordMark({
    required Session session,
    required String? qrPayload,
    required SelfieResult selfie,
    required LocationResult location,
    DateTime? now,
  }) async {
    final notes = <String>[
      if (selfie.failure != null) 'selfie: ${selfie.failure}',
      if (location.failure != null) 'location: ${location.failure}',
    ];

    String? photoHash;
    if (selfie.isCaptured) {
      if (_files == null) {
        notes.add('selfie: there is no storage on this phone to keep it in');
      } else {
        try {
          photoHash = await _files.saveSelfie(selfie.bytes!);
        } on Exception catch (error) {
          // A photograph that could not be stored is not a photograph. The
          // mark becomes an exception rather than a present with no evidence.
          notes.add('selfie: it could not be written to this phone ($error)');
        }
      }
    }

    final at = (now ?? DateTime.now()).toUtc();
    final decision = decideMark(
      session: session,
      attempt: CaptureAttempt(
        qrPayload: qrPayload,
        selfieSha256: photoHash,
        location: location.point,
        accuracyMetres: location.accuracyMetres,
        captureNote: notes.join('; '),
      ),
      deviceNow: at,
      lastRecordedAt: _log.lastRecordedAt,
      presentEntriesForSession: _log.presentEntriesForSession(session.id),
      graceMinutes: _log.parameters.graceMinutes.value ?? 0,
      maxAccuracyMetres: _log.parameters.maxLocationAccuracyMetres.value,
    );

    final entry = AttendanceEntry.link(
      id: _newId('r'),
      sessionId: session.id,
      traineeCode: decision.traineeCode,
      status: decision.status,
      reason: decision.reason,
      sessionScheduledStart: session.scheduledStart,
      recordedAt: at,
      location: location.point,
      accuracyMetres: location.accuracyMetres,
      distanceFromCentreMetres: decision.distanceFromCentreMetres,
      radiusMetres: session.radiusMetres,
      photoSha256: photoHash,
      qrPayload: qrPayload,
      supersedesEntryId: null,
      note: decision.note,
      previousHash: _log.headHash,
    );
    await _commit(_log.withEntry(entry));
    return entry;
  }

  /// Writes a correction: a NEW record superseding an earlier one. The earlier
  /// record stays in the file and in every export.
  Future<AttendanceEntry?> recordCorrection({
    required AttendanceEntry supersedes,
    required String reason,
    DateTime? now,
  }) async {
    final text = singleLineNote(reason);
    if (text.isEmpty) return null;
    final session = _log.sessionById(supersedes.sessionId);
    if (session == null) return null;
    final at = (now ?? DateTime.now()).toUtc();
    final entry = AttendanceEntry.link(
      id: _newId('c'),
      sessionId: supersedes.sessionId,
      traineeCode: supersedes.traineeCode,
      status: MarkStatus.correction,
      reason: null,
      sessionScheduledStart: session.scheduledStart,
      recordedAt: at,
      location: null,
      accuracyMetres: null,
      distanceFromCentreMetres: null,
      radiusMetres: session.radiusMetres,
      photoSha256: null,
      qrPayload: null,
      supersedesEntryId: supersedes.id,
      note: text,
      previousHash: _log.headHash,
    );
    await _commit(_log.withEntry(entry));
    return entry;
  }

  /// Writes one export file to the phone. This is the whole of this tool's
  /// "sync": there is no server, and until somebody receives the file, nothing
  /// has left the device.
  Future<ExportOutcome> exportSession({
    String? sessionId,
    DateTime? now,
  }) async {
    final at = (now ?? DateTime.now()).toUtc();
    final csv = buildAuditCsv(log: _log, sessionId: sessionId, exportedAt: at);
    final fileName = auditCsvFileName(sessionId ?? 'all', at);
    final count = sessionId == null
        ? _log.entries.length
        : _log.entriesForSession(sessionId).length;
    if (_files == null) {
      return ExportOutcome(
        file: null,
        fileName: fileName,
        recordCount: count,
        draftReason: _log.parameters.draftReason,
        error: 'There is no storage on this phone to write the export to.',
      );
    }
    try {
      final file = await _files.writeExport(fileName, csv);
      if (sessionId != null) {
        await _commit(_log.withExportAt(sessionId, at));
      }
      return ExportOutcome(
        file: file,
        fileName: fileName,
        recordCount: count,
        draftReason: _log.parameters.draftReason,
        error: null,
      );
    } on Exception catch (error) {
      return ExportOutcome(
        file: null,
        fileName: fileName,
        recordCount: count,
        draftReason: _log.parameters.draftReason,
        error: 'The export could not be written: $error',
      );
    }
  }

  Future<void> handOver(File file) =>
      _files?.handOver(
        file,
        subject:
            'Attendance export (draft layout) — ${file.uri.pathSegments.last}',
      ) ??
      Future<void>.value();

  /// Reads an export back and re-verifies its chain, so a log can be checked
  /// on another device. Nothing is merged into this phone's document: the
  /// imported records are shown, not adopted, because adopting them would
  /// break the one chain this device is the author of.
  Future<ImportedLog?> inspectExport(String path) async {
    final text = await _files?.readText(path);
    if (text == null) return null;
    return parseAuditCsv(text);
  }

  /// Deletes selfies older than the retention window and reports how many.
  Future<int> purgeOldSelfies({DateTime? now}) async {
    if (_files == null) return 0;
    final hashes = _log.photoHashesToPurge(
      now ?? DateTime.now(),
      _log.parameters.photoRetentionDays.value,
    );
    if (hashes.isEmpty) return 0;
    final gone = await _files.purgeSelfies(hashes);
    notifyListeners();
    return gone;
  }

  File? selfieFile(String? sha256) =>
      (sha256 == null || _files == null) ? null : _files.selfieFile(sha256);

  Future<int> evidenceBytes() async => await _files?.evidenceBytes() ?? 0;
}
