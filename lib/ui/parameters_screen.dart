import 'package:flutter/material.dart';

import '../domain/scheme_parameters.dart';
import 'app_scope.dart';
import 'banner_card.dart';

/// The coordinator-set figures, each shown with where its value is supposed to
/// come from and whether it has been supplied.
///
/// Nothing on this screen is seeded from a published figure. The minimum
/// attendance percentage in particular is left empty on purpose: the app
/// reports percentages and refuses to call anyone eligible until somebody who
/// has read the current rule types the number in.
class ParametersScreen extends StatelessWidget {
  const ParametersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final parameters = store.log.parameters;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Scheme parameters')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          BannerCard(
            tone: parameters.isReadyToFile ? BannerTone.ok : BannerTone.warn,
            title: parameters.isReadyToFile
                ? 'Confirmed — exports are stamped FINAL'
                : 'Unconfirmed — exports are stamped DRAFT',
            body:
                parameters.draftReason ??
                'You have confirmed that these figures match the rules in '
                    'force. Changing any of them withdraws that confirmation.',
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'None of these numbers comes from a published scheme document. '
              'This tool will not guess a statutory figure, so each one is '
              'yours to read off the current PMKVY guidelines, your state '
              'skilling mission’s circular or the TESDA scholarship terms '
              'and type in here.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          for (final parameter in parameters.all)
            _ParameterField(
              parameter: parameter,
              key: ValueKey<String>(parameter.key),
            ),
          const SizedBox(height: 8),
          SwitchListTile(
            value: parameters.confirmed,
            onChanged: parameters.unset.isEmpty
                ? (value) => store.confirmParameters(confirmed: value)
                : null,
            title: const Text(
              'I have checked every figure above against the '
              'rule in force',
            ),
            subtitle: Text(
              parameters.unset.isEmpty
                  ? 'Exports are stamped FINAL only while this is on.'
                  : 'Supply every figure first.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _ParameterField extends StatefulWidget {
  const _ParameterField({required this.parameter, super.key});

  final SchemeParameter<int> parameter;

  @override
  State<_ParameterField> createState() => _ParameterFieldState();
}

class _ParameterFieldState extends State<_ParameterField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.parameter.value?.toString() ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parameter = widget.parameter;
    final store = StoreScope.read(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  parameter.label,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(parameter.isSet ? 'unverified' : 'not set'),
                backgroundColor: parameter.isSet
                    ? theme.colorScheme.tertiaryContainer
                    : theme.colorScheme.errorContainer,
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: parameter.unit.isEmpty
                  ? 'Value'
                  : 'Value (${parameter.unit})',
              helperMaxLines: 6,
            ),
            onSubmitted: (raw) {
              final trimmed = raw.trim();
              store.setParameter(
                parameter.key,
                trimmed.isEmpty ? null : int.tryParse(trimmed),
              );
            },
            onTapOutside: (_) {
              FocusManager.instance.primaryFocus?.unfocus();
              final trimmed = _controller.text.trim();
              store.setParameter(
                parameter.key,
                trimmed.isEmpty ? null : int.tryParse(trimmed),
              );
            },
          ),
          const SizedBox(height: 6),
          Text(parameter.whereToCheck, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
