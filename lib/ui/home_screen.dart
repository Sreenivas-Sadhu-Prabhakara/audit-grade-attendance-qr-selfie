import 'package:flutter/material.dart';

import '../domain/chain.dart';
import '../domain/session.dart';
import 'app_scope.dart';
import 'banner_card.dart';
import 'evidence_notice.dart';
import 'export_screen.dart';
import 'labels.dart';
import 'parameters_screen.dart';
import 'session_form_sheet.dart';
import 'session_screen.dart';
import 'theme.dart';

/// The opening screen: is the log sound, is it ready to file, and which
/// sessions are there.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final log = store.log;
    final theme = Theme.of(context);
    final verdict = log.verify();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Audit-grade attendance'),
        actions: <Widget>[
          PopupMenuButton<String>(
            onSelected: (value) async {
              switch (value) {
                case 'parameters':
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ParametersScreen(),
                    ),
                  );
                case 'export':
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ExportScreen(sessionId: null),
                    ),
                  );
              }
            },
            itemBuilder: (_) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'parameters',
                child: Text('Scheme parameters'),
              ),
              PopupMenuItem<String>(
                value: 'export',
                child: Text('Export the whole log'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showSessionFormSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('New session'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: <Widget>[
          if (store.loadProblem != null) ...<Widget>[
            BannerCard(
              tone: BannerTone.danger,
              title: 'This phone’s attendance file has a problem',
              body: store.loadProblem!,
            ),
            const SizedBox(height: 12),
          ],
          if (store.saveError != null) ...<Widget>[
            BannerCard(
              tone: BannerTone.danger,
              title: 'The last change was not stored',
              body: store.saveError!,
            ),
            const SizedBox(height: 12),
          ],
          _ChainCard(verdict: verdict, anomalies: log.clockAnomalies.length),
          const SizedBox(height: 12),
          if (log.parameters.draftReason != null) ...<Widget>[
            BannerCard(
              tone: BannerTone.warn,
              title: 'Exports are stamped DRAFT',
              body: log.parameters.draftReason!,
              actionLabel: 'Open the parameters',
              action: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ParametersScreen(),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          const EvidenceNotice(),
          const SizedBox(height: 20),
          Text('Sessions', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          if (log.sessions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No sessions yet. Create one for the batch you are about to '
                'teach: its times, the centre you are standing in, and the QR '
                'codes enrolled in it.',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            for (final session in log.sessions)
              _SessionTile(session: session, key: ValueKey<String>(session.id)),
        ],
      ),
    );
  }
}

class _ChainCard extends StatelessWidget {
  const _ChainCard({required this.verdict, required this.anomalies});

  final ChainVerdict verdict;
  final int anomalies;

  @override
  Widget build(BuildContext context) {
    final broken = verdict is ChainBroken;
    return Column(
      children: <Widget>[
        BannerCard(
          tone: broken ? BannerTone.danger : BannerTone.ok,
          title: switch (verdict) {
            ChainIntact(:final recordCount) when recordCount == 0 =>
              'No records yet',
            ChainIntact(:final recordCount) =>
              'Chain verified · $recordCount records',
            ChainBroken() => 'THE CHAIN IS BROKEN',
          },
          body: switch (verdict) {
            ChainIntact(:final recordCount) when recordCount == 0 =>
              'An empty log is not a broken one, but it is not evidence of '
                  'anything either.',
            ChainIntact() =>
              'Every record was re-hashed just now and each one still points '
                  'at the record before it. That means this log has not been '
                  'altered since the records were written on this phone.',
            ChainBroken(:final explanation) => explanation,
          },
        ),
        if (anomalies > 0) ...<Widget>[
          const SizedBox(height: 12),
          BannerCard(
            tone: BannerTone.warn,
            title: '$anomalies record(s) stamped before the one in front',
            body:
                'The device clock was moved back at some point. The chain is '
                'unaffected — it says nothing about clocks — but a clock moved '
                'back is a known way to forge a time-stamp, so it is shown '
                'here and written into every export.',
          ),
        ],
      ],
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, super.key});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final log = store.log;
    final theme = Theme.of(context);
    final present = log.presentCount(session.id);
    final exceptions = log.exceptionCount(session.id);
    final unmarked = log.unmarkedRoster(session).length;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Text(
          session.batchCode.isEmpty ? 'Unnamed batch' : session.batchCode,
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Text(
              '${session.centreName.isEmpty ? 'No centre name' : session.centreName}'
              ' · ${dayLabel(session.scheduledStart)}',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              children: <Widget>[
                _Count(
                  'present',
                  present,
                  AppTheme.statusInk(true, theme.colorScheme),
                ),
                _Count(
                  'exceptions',
                  exceptions,
                  AppTheme.statusInk(false, theme.colorScheme),
                ),
                _Count(
                  'not marked',
                  unmarked,
                  theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
            if (!session.hasRoster || !session.hasCentre) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                !session.hasRoster
                    ? 'No roster loaded — no mark can be recorded as present.'
                    : 'No centre captured — no mark can be recorded as present.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SessionScreen(sessionId: session.id),
          ),
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value, this.ink);

  final String label;
  final int value;
  final Color ink;

  @override
  Widget build(BuildContext context) => Text(
    '$value $label',
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: ink, fontWeight: FontWeight.w600),
  );
}
