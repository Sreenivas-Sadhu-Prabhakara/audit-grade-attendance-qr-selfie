import 'package:flutter/material.dart';

/// How loud a banner is. A problem is never shown in the same colour as a
/// confirmation.
enum BannerTone { ok, warn, danger }

/// One plain-language banner. Used for everything the coordinator must not
/// miss: a broken chain, a damaged file, an unconfirmed parameter set, a write
/// that did not happen.
class BannerCard extends StatelessWidget {
  const BannerCard({
    required this.tone,
    required this.title,
    required this.body,
    this.action,
    this.actionLabel,
    super.key,
  });

  final BannerTone tone;
  final String title;
  final String body;
  final VoidCallback? action;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (Color background, Color ink, IconData icon) = switch (tone) {
      BannerTone.ok => (
        scheme.surfaceContainerHighest,
        scheme.onSurface,
        Icons.check_circle_outline,
      ),
      BannerTone.warn => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
        Icons.report_problem_outlined,
      ),
      BannerTone.danger => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.dangerous_outlined,
      ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, color: ink),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(color: ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(body, style: theme.textTheme.bodySmall?.copyWith(color: ink)),
          if (action != null && actionLabel != null) ...<Widget>[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: action, child: Text(actionLabel!)),
            ),
          ],
        ],
      ),
    );
  }
}
