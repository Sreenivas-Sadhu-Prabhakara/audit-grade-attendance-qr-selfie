import 'package:flutter/material.dart';

import '../data/attendance_store.dart';
import '../domain/attendance_entry.dart';
import 'app_scope.dart';
import 'banner_card.dart';
import 'export_screen.dart';
import 'labels.dart';
import 'mark_flow_screen.dart';
import 'session_form_sheet.dart';
import 'theme.dart';

/// One session: who was recorded present, who produced an exception, who was
/// never marked at all, and every record in the order it was written.
///
/// The three states are kept apart everywhere on this screen. "Not marked" is
/// never folded into either of the others, and an exception is never shown in
/// the colour of a present mark.
class SessionScreen extends StatelessWidget {
  const SessionScreen({required this.sessionId, super.key});

  final String sessionId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final log = store.log;
    final session = log.sessionById(sessionId);
    final theme = Theme.of(context);

    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Session')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: BannerCard(
            tone: BannerTone.danger,
            title: 'That session is not in this phone’s file',
            body:
                'It may have been on another device, or the file may be '
                'damaged. Nothing has been changed.',
          ),
        ),
      );
    }

    final records = log.entriesForSession(sessionId);
    final superseded = log.supersededIds;
    final unmarked = log.unmarkedRoster(session);
    final tallyThreshold = log.parameters.minimumAttendancePercent.value;

    return Scaffold(
      appBar: AppBar(
        title: Text(session.batchCode.isEmpty ? 'Session' : session.batchCode),
        actions: <Widget>[
          IconButton(
            tooltip: 'Correct this session',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showSessionFormSheet(context, existing: session),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MarkFlowScreen(sessionId: sessionId),
          ),
        ),
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Mark attendance'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          Text(
            session.centreName.isEmpty ? 'No centre name' : session.centreName,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            '${dayLabel(session.scheduledStart)} → '
            '${timeLabel(session.scheduledEnd)} · asserted by the coordinator',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            session.hasCentre
                ? 'Geofence ${session.radiusMetres} m around ${session.centre}'
                : 'No geofence centre captured',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              _Stat(
                'present',
                log.presentCount(sessionId),
                AppTheme.statusInk(true, theme.colorScheme),
              ),
              _Stat(
                'exceptions',
                log.exceptionCount(sessionId),
                AppTheme.statusInk(false, theme.colorScheme),
              ),
              _Stat(
                'not marked',
                unmarked.length,
                theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ExportScreen(sessionId: sessionId),
              ),
            ),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Export this session for audit'),
          ),
          const SizedBox(height: 20),

          if (unmarked.isNotEmpty) ...<Widget>[
            Text('Not marked', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'On the roster with no record at all for this session. This is '
              'its own state: it is not attendance, and it is not an exception '
              'either.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final code in unmarked)
                  Chip(
                    label: Text(code),
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
              ],
            ),
            const SizedBox(height: 20),
          ],

          Text('Records', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Append-only, in the order they were written. Nothing here can be '
            'edited or deleted; a correction is a new record naming the one it '
            'supersedes, and both stay.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (records.isEmpty)
            Text('No records yet.', style: theme.textTheme.bodyMedium)
          else
            for (final entry in records.reversed)
              _RecordTile(
                entry: entry,
                isSuperseded: superseded.contains(entry.id),
                batchCode: session.batchCode,
                thresholdPercent: tallyThreshold,
                key: ValueKey<String>(entry.id),
              ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.ink);

  final String label;
  final int value;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$value',
            style: theme.textTheme.headlineMedium?.copyWith(color: ink),
          ),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.entry,
    required this.isSuperseded,
    required this.batchCode,
    required this.thresholdPercent,
    super.key,
  });

  final AttendanceEntry entry;
  final bool isSuperseded;
  final String batchCode;
  final int? thresholdPercent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final present = entry.countsAsPresent;
    final ink = isSuperseded
        ? theme.colorScheme.onSurfaceVariant
        : AppTheme.statusInk(present, theme.colorScheme);

    final title = switch (entry.status) {
      MarkStatus.present => 'present',
      MarkStatus.exception => entry.reason?.label ?? 'exception',
      MarkStatus.correction => 'correction',
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        title: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                entry.traineeCode,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text(
              isSuperseded ? '$title · superseded' : title,
              style: theme.textTheme.bodySmall?.copyWith(
                color: ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Text(
              'Recorded ${stampLabel(entry.recordedAt)} by the device clock',
            ),
            if (entry.distanceFromCentreMetres != null)
              Text(
                '${entry.distanceFromCentreMetres!.toStringAsFixed(1)} m from '
                'the centre, radius ${entry.radiusMetres} m',
              ),
            if (entry.note.isNotEmpty)
              Text(entry.note, style: theme.textTheme.bodySmall),
            if (entry.supersedesEntryId != null)
              Text(
                'supersedes ${entry.supersedesEntryId}',
                style: theme.textTheme.bodySmall,
              ),
            Text(
              'hash ${entry.hash.substring(0, 16)}…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        onTap: () => _showRecord(context, entry),
      ),
    );
  }

  void _showRecord(BuildContext context, AttendanceEntry entry) {
    final store = StoreScope.read(context);
    final tally = store.log.tallyFor(
      traineeCode: entry.traineeCode,
      batchCode: batchCode,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
        children: <Widget>[
          Text(
            entry.traineeCode,
            style: Theme.of(sheetContext).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Text(
            tally.ruleText,
            style: Theme.of(sheetContext).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Attendance in this batch: ${tally.sessionsPresent} of '
            '${tally.sessionsCounted} sessions (${tally.percentFloor}%, '
            'rounded down).',
            style: Theme.of(sheetContext).textTheme.bodyMedium,
          ),
          if (tally.meetsThreshold != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tally.meetsThreshold!
                    ? 'At or above the minimum you entered.'
                    : 'Below the minimum you entered.',
                style: Theme.of(sheetContext).textTheme.bodyMedium,
              ),
            ),
          const Divider(height: 32),
          if (!isSuperseded && entry.status != MarkStatus.correction)
            FilledButton.icon(
              onPressed: () => _correct(sheetContext, store, entry),
              icon: const Icon(Icons.edit_note),
              label: const Text('Write a correction'),
            )
          else
            Text(
              isSuperseded
                  ? 'This record has already been superseded by a later '
                        'correction. It stays in the file and in every export.'
                  : 'This is itself a correction.',
              style: Theme.of(sheetContext).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Future<void> _correct(
    BuildContext context,
    AttendanceStore store,
    AttendanceEntry entry,
  ) async {
    final controller = TextEditingController();
    final navigator = Navigator.of(context);
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Write a correction'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text(
              'The original record is NOT removed. A new record is written '
              'that names it and supersedes it, and both appear in every '
              'export. Say why.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Reason'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Write it'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.isEmpty) return;
    await store.recordCorrection(supersedes: entry, reason: reason);
    navigator.pop();
  }
}
