import 'dart:io';

import 'package:flutter/material.dart';

import '../data/attendance_store.dart';
import '../domain/audit_export.dart';
import '../domain/chain.dart';
import '../domain/evidence_claim.dart';
import 'app_scope.dart';
import 'banner_card.dart';
import 'labels.dart';

/// Writing the audit file, and saying plainly what that is.
///
/// There is no server anywhere in this app. An export writes one file into the
/// app's own folder; handing it over is a separate act the coordinator takes
/// through the system share sheet. The word "synced" appears nowhere, because
/// nothing here syncs.
class ExportScreen extends StatefulWidget {
  const ExportScreen({required this.sessionId, super.key});

  /// `null` exports the whole log, which is the only form a third party can
  /// chain-verify end to end.
  final String? sessionId;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  ExportOutcome? _outcome;
  ImportedLog? _recheck;
  bool _busy = false;

  Future<void> _write() async {
    final store = StoreScope.read(context);
    setState(() => _busy = true);
    final outcome = await store.exportSession(sessionId: widget.sessionId);
    if (!mounted) return;
    setState(() {
      _outcome = outcome;
      _recheck = null;
      _busy = false;
    });
  }

  Future<void> _recheckFile(File file) async {
    final store = StoreScope.read(context);
    setState(() => _busy = true);
    final imported = await store.inspectExport(file.path);
    if (!mounted) return;
    setState(() {
      _recheck = imported;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final log = store.log;
    final theme = Theme.of(context);
    final outcome = _outcome;
    final lastExport = widget.sessionId == null
        ? null
        : log.lastExportedAt[widget.sessionId];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.sessionId == null
              ? 'Export the whole log'
              : 'Export this session',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          BannerCard(
            tone: BannerTone.warn,
            title: 'An export is a file, not a sync',
            body: EvidenceClaim.exportIsNotSync,
          ),
          const SizedBox(height: 12),
          BannerCard(
            tone: BannerTone.warn,
            title: 'The layout is this tool’s own',
            body: EvidenceClaim.layoutIsOurs,
          ),
          const SizedBox(height: 12),
          if (log.parameters.draftReason != null)
            BannerCard(
              tone: BannerTone.danger,
              title: 'This file will be stamped DRAFT',
              body: log.parameters.draftReason!,
            )
          else
            const BannerCard(
              tone: BannerTone.ok,
              title: 'This file will be stamped FINAL',
              body:
                  'Every parameter has been supplied and confirmed. The '
                  'figures are still yours, not this tool’s.',
            ),
          const SizedBox(height: 12),
          if (widget.sessionId != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'A single-session file carries only part of the chain, so a '
                'third party cannot re-walk it on its own — the file says so '
                'at the top. Export the whole log when somebody needs to '
                'verify it.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (lastExport != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Last written to a file: ${dayLabel(lastExport)}. Whether '
                'anybody received it is not something this app can know.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          FilledButton.icon(
            onPressed: _busy ? null : _write,
            icon: const Icon(Icons.description_outlined),
            label: const Text('Write the export file'),
          ),
          if (outcome != null) ...<Widget>[
            const SizedBox(height: 16),
            if (!outcome.isWritten)
              BannerCard(
                tone: BannerTone.danger,
                title: 'The file was not written',
                body: outcome.error ?? 'Unknown reason.',
              )
            else ...<Widget>[
              BannerCard(
                tone: BannerTone.ok,
                title: '${outcome.recordCount} record(s) written',
                body:
                    'Saved on this phone as ${outcome.fileName}. Nothing has '
                    'left the device: hand the file over yourself.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => store.handOver(outcome.file!),
                icon: const Icon(Icons.ios_share),
                label: const Text('Hand the file over'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _recheckFile(outcome.file!),
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Read the file back and re-check the chain'),
              ),
            ],
          ],
          if (_recheck != null) ...<Widget>[
            const SizedBox(height: 16),
            _RecheckResult(
              imported: _recheck!,
              whole: widget.sessionId == null,
            ),
          ],
        ],
      ),
    );
  }
}

class _RecheckResult extends StatelessWidget {
  const _RecheckResult({required this.imported, required this.whole});

  final ImportedLog imported;
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final verdict = imported.verdict;
    final problems = imported.problems;
    if (problems.isNotEmpty) {
      return BannerCard(
        tone: BannerTone.danger,
        title: 'The file could not be read cleanly',
        body: problems.join('\n'),
      );
    }
    if (imported.entries.isEmpty) {
      return const BannerCard(
        tone: BannerTone.danger,
        title: 'The file holds no records',
        body: 'An empty file is not a clean export. Write it again.',
      );
    }
    return BannerCard(
      tone: verdict.isIntact ? BannerTone.ok : BannerTone.danger,
      title: switch (verdict) {
        ChainIntact(:final recordCount) =>
          'Read back: $recordCount record(s), chain verified',
        ChainBroken() => 'Read back: the chain does NOT verify',
      },
      body: switch (verdict) {
        ChainIntact() =>
          'The file on disk re-hashes to the same chain, so what you hand over '
              'is what was recorded.',
        ChainBroken(:final explanation) =>
          whole
              ? explanation
              : '$explanation\n\nFor a single-session file this is expected: the '
                    'records in between are not in it.',
      },
    );
  }
}
