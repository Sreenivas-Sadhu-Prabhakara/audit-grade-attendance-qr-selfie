import 'package:flutter/material.dart';

import '../domain/session.dart';
import 'app_scope.dart';
import 'banner_card.dart';
import 'labels.dart';

/// Creating or correcting a session.
///
/// A session is configuration, not evidence, so it can be edited — but editing
/// it never changes a record already written, because every record pins the
/// scheduled start and the radius it was judged against.
Future<void> showSessionFormSheet(BuildContext context, {Session? existing}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SessionForm(existing: existing),
    );

class _SessionForm extends StatefulWidget {
  const _SessionForm({this.existing});

  final Session? existing;

  @override
  State<_SessionForm> createState() => _SessionFormState();
}

class _SessionFormState extends State<_SessionForm> {
  late final TextEditingController _batch = TextEditingController(
    text: widget.existing?.batchCode ?? '',
  );
  late final TextEditingController _centreName = TextEditingController(
    text: widget.existing?.centreName ?? '',
  );
  late final TextEditingController _roster = TextEditingController(
    text: widget.existing?.enrolledQrCodes.join('\n') ?? '',
  );
  late final TextEditingController _radius = TextEditingController(
    text: '${widget.existing?.radiusMetres ?? 100}',
  );

  late DateTime _start =
      widget.existing?.scheduledStart.toLocal() ??
      DateTime.now().copyWith(
        minute: 0,
        second: 0,
        millisecond: 0,
        microsecond: 0,
      );
  late DateTime _end =
      widget.existing?.scheduledEnd.toLocal() ??
      DateTime.now()
          .add(const Duration(hours: 3))
          .copyWith(minute: 0, second: 0, millisecond: 0, microsecond: 0);

  late var _centre = widget.existing?.centre;
  String? _centreProblem;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    final radius = widget.existing?.radiusMetres;
    if (radius == null) {
      // Falls back to the coordinator's own default radius, not a fixed one.
      final fromParameters = StoreScope.read(
        context,
      ).log.parameters.geofenceRadiusMetres.value;
      if (fromParameters != null) _radius.text = '$fromParameters';
    }
  }

  @override
  void dispose() {
    _batch.dispose();
    _centreName.dispose();
    _roster.dispose();
    _radius.dispose();
    super.dispose();
  }

  Future<void> _captureCentre() async {
    final location = DeviceScope.of(context).location;
    setState(() => _capturing = true);
    final fix = await location.currentFix();
    if (!mounted) return;
    setState(() {
      _capturing = false;
      if (fix.isFixed && fix.point!.isPlausible) {
        _centre = fix.point;
        _centreProblem = null;
      } else {
        _centreProblem =
            fix.failure ?? 'the phone reported a fix that is not a real place';
      }
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final initial = isStart ? _start : _end;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year - 2),
      lastDate: DateTime(initial.year + 2),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    setState(() {
      final picked = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      if (isStart) {
        _start = picked;
        if (!_end.isAfter(_start)) _end = _start.add(const Duration(hours: 3));
      } else {
        _end = picked;
      }
    });
  }

  List<String> get _rosterCodes => _roster.text
      .split(RegExp(r'[\n,;]'))
      .map((c) => c.trim())
      .where((c) => c.isNotEmpty)
      .toSet()
      .toList(growable: false);

  Future<void> _save() async {
    final store = StoreScope.read(context);
    final navigator = Navigator.of(context);
    final radius = int.tryParse(_radius.text.trim()) ?? 100;
    final session = Session(
      id: widget.existing?.id ?? 's-${DateTime.now().microsecondsSinceEpoch}',
      batchCode: _batch.text.trim(),
      centreName: _centreName.text.trim(),
      scheduledStart: _start.toUtc(),
      scheduledEnd: _end.toUtc(),
      centre: _centre,
      radiusMetres: radius <= 0 ? 1 : radius,
      enrolledQrCodes: _rosterCodes,
    );
    await store.saveSession(session);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final centre = _centre;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: <Widget>[
          Text(
            widget.existing == null ? 'New session' : 'Correct this session',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _batch,
            decoration: const InputDecoration(
              labelText: 'Batch code, as the scheme knows it',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _centreName,
            decoration: const InputDecoration(labelText: 'Centre name'),
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Scheduled start'),
            subtitle: Text(dayLabel(_start)),
            trailing: const Icon(Icons.edit_calendar_outlined),
            onTap: () => _pickTime(isStart: true),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Scheduled end'),
            subtitle: Text(dayLabel(_end)),
            trailing: const Icon(Icons.edit_calendar_outlined),
            onTap: () => _pickTime(isStart: false),
          ),
          const SizedBox(height: 8),
          Text(
            'These are the times you assert the session runs. They are kept '
            'apart from the moment each mark is recorded, which comes from the '
            'device clock.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          Text('Geofence', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (centre == null)
            const BannerCard(
              tone: BannerTone.warn,
              title: 'No centre captured yet',
              body:
                  'Stand inside the centre and capture the point. Until then '
                  'no mark on this session can be recorded as present.',
            )
          else
            Text('Centre: $centre', style: theme.textTheme.bodyMedium),
          if (_centreProblem != null) ...<Widget>[
            const SizedBox(height: 8),
            BannerCard(
              tone: BannerTone.danger,
              title: 'The centre could not be captured',
              body: _centreProblem!,
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _capturing ? null : _captureCentre,
            icon: const Icon(Icons.my_location),
            label: Text(
              _capturing
                  ? 'Asking the phone…'
                  : centre == null
                  ? 'Capture this spot as the centre'
                  : 'Capture again from where I am standing',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _radius,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Radius (metres)'),
          ),
          const SizedBox(height: 20),
          Text('Roster', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            'The QR codes enrolled in this batch, one per line. A scan that is '
            'not on this list is never recorded as present. The codes are the '
            'scheme’s own enrolment codes — do not paste names, phone '
            'numbers, Aadhaar or PhilSys numbers in here.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _roster,
            minLines: 4,
            maxLines: 10,
            decoration: InputDecoration(
              labelText: 'Enrolled QR codes',
              helperText: '${_rosterCodes.length} code(s)',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _save,
            child: Text(widget.existing == null ? 'Create session' : 'Save'),
          ),
        ],
      ),
    );
  }
}
