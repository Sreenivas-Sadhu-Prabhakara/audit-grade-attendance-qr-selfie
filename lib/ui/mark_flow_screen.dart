import 'package:flutter/material.dart';

import '../data/capture_devices.dart';
import '../domain/attendance_entry.dart';
import '../domain/evidence_claim.dart';
import '../domain/session.dart';
import 'app_scope.dart';
import 'banner_card.dart';
import 'labels.dart';
import 'theme.dart';

/// Marking one trainee: scan, selfie, fix, then record.
///
/// Every step reports what happened, including what did not happen. The record
/// button is always live and always writes a record — a refused camera or a
/// fix outside the fence becomes an exception naming the reason, and the
/// screen says so **before** the coordinator presses it, so nobody is told a
/// mark succeeded when it did not.
class MarkFlowScreen extends StatefulWidget {
  const MarkFlowScreen({required this.sessionId, super.key});

  final String sessionId;

  @override
  State<MarkFlowScreen> createState() => _MarkFlowScreenState();
}

class _MarkFlowScreenState extends State<MarkFlowScreen> {
  String? _qrPayload;
  String? _scanProblem;
  SelfieResult? _selfie;
  LocationResult? _fix;
  bool _busy = false;
  AttendanceEntry? _recorded;

  Future<void> _scan() async {
    final scanner = DeviceScope.of(context).scanner;
    setState(() => _busy = true);
    final result = await scanner.scan(context);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _qrPayload = result.payload;
      _scanProblem = result.payload == null
          ? (result.problem ?? 'the camera was closed without reading a code')
          : null;
    });
  }

  Future<void> _takeSelfie() async {
    final camera = DeviceScope.of(context).camera;
    setState(() => _busy = true);
    final result = await camera.capture();
    if (!mounted) return;
    setState(() {
      _selfie = result;
      _busy = false;
    });
  }

  Future<void> _takeFix() async {
    final location = DeviceScope.of(context).location;
    setState(() => _busy = true);
    final result = await location.currentFix();
    if (!mounted) return;
    setState(() {
      _fix = result;
      _busy = false;
    });
  }

  Future<void> _record(Session session) async {
    final store = StoreScope.read(context);
    setState(() => _busy = true);
    final entry = await store.recordMark(
      session: session,
      qrPayload: _qrPayload,
      selfie: _selfie ?? const SelfieResult.failed('no photograph was taken'),
      location: _fix ?? const LocationResult.failed('no fix was asked for'),
    );
    if (!mounted) return;
    setState(() {
      _recorded = entry;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final session = store.log.sessionById(widget.sessionId);
    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Mark attendance')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: BannerCard(
            tone: BannerTone.danger,
            title: 'That session is not in this phone’s file',
            body: 'Nothing was recorded. Go back and pick a session.',
          ),
        ),
      );
    }

    final recorded = _recorded;
    return Scaffold(
      appBar: AppBar(title: Text('Mark · ${session.batchCode}')),
      body: recorded == null
          ? _captureBody(session)
          : _outcomeBody(session, recorded),
    );
  }

  Widget _captureBody(Session session) {
    final theme = Theme.of(context);
    final selfie = _selfie;
    final fix = _fix;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: <Widget>[
        const EvidenceNoticeDense(),
        const SizedBox(height: 12),
        if (!session.hasRoster || !session.hasCentre)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: BannerCard(
              tone: BannerTone.danger,
              title: 'This session is not configured',
              body: !session.hasRoster
                  ? 'No roster is loaded, so a scan cannot be checked against '
                        'anything. Anything recorded now will be an exception, '
                        'not attendance.'
                  : 'No centre is captured, so the geofence cannot be checked. '
                        'Anything recorded now will be an exception, not '
                        'attendance.',
            ),
          ),
        Text(
          '1 · Scan the trainee’s QR code',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (_qrPayload != null)
          _StepResult(
            ok: session.traineeCodeFor(_qrPayload!) != null,
            text: session.traineeCodeFor(_qrPayload!) != null
                ? 'Code read: ${session.traineeCodeFor(_qrPayload!)}'
                : 'Code read — but "$_qrPayload" is not on this roster.',
          ),
        if (_scanProblem != null)
          _StepResult(ok: false, text: 'No code: $_scanProblem'),
        OutlinedButton.icon(
          onPressed: _busy ? null : _scan,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(
            _qrPayload == null ? 'Open the scanner' : 'Scan a different code',
          ),
        ),

        const SizedBox(height: 20),
        Text('2 · Take the selfie', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (selfie != null)
          _StepResult(
            ok: selfie.isCaptured,
            text: selfie.isCaptured
                ? 'Photograph taken (${selfie.bytes!.length} bytes). It is kept '
                      'on this phone only, under the hash of its own bytes.'
                : 'No photograph: ${selfie.failure}',
          ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _takeSelfie,
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(selfie == null ? 'Open the camera' : 'Take it again'),
        ),

        const SizedBox(height: 20),
        Text('3 · Read the location', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (fix != null)
          _StepResult(
            ok: fix.isFixed,
            text: fix.isFixed
                ? 'Fix: ${fix.point} (the phone reports '
                      '±${fix.accuracyMetres?.toStringAsFixed(0) ?? '?'} m)'
                : 'No fix: ${fix.failure}',
          ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _takeFix,
          icon: const Icon(Icons.my_location),
          label: Text(fix == null ? 'Read the position' : 'Read it again'),
        ),

        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy ? null : () => _record(session),
          icon: const Icon(Icons.save_outlined),
          label: const Text('Record this attempt'),
        ),
        const SizedBox(height: 10),
        Text(
          'Recording always writes a record. If any of the three checks did '
          'not pass, the record is an exception naming the reason — it is '
          'never counted as attendance, and it is never left blank.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _outcomeBody(Session session, AttendanceEntry entry) {
    final theme = Theme.of(context);
    final present = entry.countsAsPresent;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: <Widget>[
        BannerCard(
          tone: present ? BannerTone.ok : BannerTone.danger,
          title: present
              ? 'Recorded as present · ${entry.traineeCode}'
              : 'NOT attendance · ${entry.reason?.label ?? 'exception'}',
          body: present
              ? 'Every check passed and the record is in the chain. '
                    '${EvidenceClaim.headline}'
              : (entry.reason?.explanation ??
                    'A check did not pass. The attempt is in the log as an '
                        'exception.'),
        ),
        const SizedBox(height: 16),
        _Field('Trainee code', entry.traineeCode),
        _Field('Recorded at', '${dayLabel(entry.recordedAt)} (device clock)'),
        _Field(
          'Session asserted to start',
          dayLabel(entry.sessionScheduledStart),
        ),
        if (entry.distanceFromCentreMetres != null)
          _Field(
            'Distance from the centre',
            '${entry.distanceFromCentreMetres!.toStringAsFixed(1)} m '
                '(radius ${entry.radiusMetres} m)',
          ),
        if (entry.accuracyMetres != null)
          _Field(
            'Fix accuracy the phone reported',
            '±${entry.accuracyMetres!.toStringAsFixed(1)} m',
          ),
        _Field(
          'Selfie',
          entry.photoSha256 == null ? 'none' : 'kept on this phone',
        ),
        _Field('Record hash', entry.hash),
        if (entry.note.isNotEmpty)
          _Field('What the device reported', entry.note),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () {
            setState(() {
              _recorded = null;
              _qrPayload = null;
              _selfie = null;
              _fix = null;
              _scanProblem = null;
            });
          },
          child: const Text('Mark the next trainee'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Back to the session'),
        ),
        const SizedBox(height: 16),
        Text(
          'Present ${StoreScope.of(context).log.presentCount(session.id)} · '
          'exceptions ${StoreScope.of(context).log.exceptionCount(session.id)} · '
          'not marked ${StoreScope.of(context).log.unmarkedRoster(session).length}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// A one-line restatement of the claim, at the top of the capture screen.
class EvidenceNoticeDense extends StatelessWidget {
  const EvidenceNoticeDense({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Text(
        '${EvidenceClaim.headline} A selfie does not identify anyone and a GPS '
        'fix can be spoofed.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _StepResult extends StatelessWidget {
  const _StepResult({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = AppTheme.statusInk(ok, theme.colorScheme);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            ok ? Icons.check_circle_outline : Icons.cancel_outlined,
            color: ink,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
