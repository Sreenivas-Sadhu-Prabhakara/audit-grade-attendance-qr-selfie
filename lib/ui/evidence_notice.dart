import 'package:flutter/material.dart';

import '../domain/evidence_claim.dart';

/// The claim, stated wherever this tool's output is shown.
///
/// The wording comes from [EvidenceClaim] in the domain, which the README, the
/// explainer site and every export file also quote, so the app cannot end up
/// claiming something the code does not do.
class EvidenceNotice extends StatelessWidget {
  const EvidenceNotice({this.dense = false, super.key});

  /// A one-line version for the top of a busy screen.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (dense) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
        ),
        child: Text(
          EvidenceClaim.headline,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        initiallyExpanded: false,
        leading: const Icon(Icons.verified_outlined),
        title: Text(EvidenceClaim.headline, style: theme.textTheme.titleMedium),
        subtitle: const Text('What this is evidence of, and what it is not'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: <Widget>[
          _Para('What it does show', EvidenceClaim.supports),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'What it does NOT show',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 6),
          for (final limit in EvidenceClaim.doesNotSupport)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text('·  '),
                  Expanded(
                    child: Text(limit, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          _Para('Exports', EvidenceClaim.exportIsNotSync),
          const SizedBox(height: 12),
          _Para('Whose data this is', EvidenceClaim.surveillanceNotice),
          const SizedBox(height: 12),
          _Para('The export layout', EvidenceClaim.layoutIsOurs),
        ],
      ),
    );
  }
}

class _Para extends StatelessWidget {
  const _Para(this.heading, this.body);

  final String heading;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(heading, style: theme.textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(body, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
