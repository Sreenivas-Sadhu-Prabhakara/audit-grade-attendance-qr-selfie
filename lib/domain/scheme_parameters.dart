/// Every number in this tool that a scheme, a circular or a state mission
/// could set, in ONE file.
///
/// None of them is seeded from a published figure, because none could be
/// quoted here with confidence. Each one is therefore an **unverified**
/// coordinator-set parameter carrying the note that it must be checked against
/// the current rule, and the app says so on screen — not only in the README.
///
/// Until the coordinator confirms the set, every export this tool writes is
/// stamped DRAFT. That is deliberate: an attendance file that looks final but
/// was judged against a made-up threshold is worse than no file at all.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// One coordinator-set parameter and where its value is supposed to come from.
class SchemeParameter<T> {
  const SchemeParameter({
    required this.key,
    required this.label,
    required this.value,
    required this.whereToCheck,
    this.unit = '',
  });

  /// Stable key used in the saved document.
  final String key;

  /// Shown on the settings screen.
  final String label;

  /// The value in use. `null` means the coordinator has not supplied one and
  /// the tool must not substitute a guess.
  final T? value;

  /// The unit, shown next to the value so it is never ambiguous.
  final String unit;

  /// The document the coordinator has to read to fill this in.
  final String whereToCheck;

  bool get isSet => value != null;

  SchemeParameter<T> withValue(T? next) => SchemeParameter<T>(
    key: key,
    label: label,
    value: next,
    unit: unit,
    whereToCheck: whereToCheck,
  );
}

/// The parameter set, with this tool's own working defaults where a working
/// default is harmless, and `null` where a wrong number would mislead.
class SchemeParameters {
  const SchemeParameters({
    required this.geofenceRadiusMetres,
    required this.maxLocationAccuracyMetres,
    required this.graceMinutes,
    required this.photoRetentionDays,
    required this.minimumAttendancePercent,
    required this.confirmed,
  });

  /// The starting set. Operational knobs have a stated working default; the
  /// one figure that decides whether a trainee passes is left empty on purpose.
  factory SchemeParameters.initial() => const SchemeParameters(
    geofenceRadiusMetres: SchemeParameter<int>(
      key: 'geofenceRadiusMetres',
      label: 'Geofence radius around the centre',
      value: 100,
      unit: 'm',
      whereToCheck:
          'This tool’s working default, with no scheme basis. Measure your '
          'centre and set a radius that covers the building and no more.',
    ),
    maxLocationAccuracyMetres: SchemeParameter<int>(
      key: 'maxLocationAccuracyMetres',
      label: 'Worst GPS accuracy accepted',
      value: 100,
      unit: 'm',
      whereToCheck:
          'This tool’s working default, with no scheme basis. A fix whose '
          'own reported accuracy is coarser than this cannot show the phone was '
          'inside the fence, so the mark becomes an exception instead.',
    ),
    graceMinutes: SchemeParameter<int>(
      key: 'graceMinutes',
      label: 'Grace period around the session times',
      value: 15,
      unit: 'min',
      whereToCheck:
          'This tool’s working default, with no scheme basis. Set it to '
          'the late-marking allowance your scheme actually permits.',
    ),
    photoRetentionDays: SchemeParameter<int>(
      key: 'photoRetentionDays',
      label: 'Keep selfies for',
      value: 180,
      unit: 'days',
      whereToCheck:
          'This tool’s working default, with no scheme basis. Set it to '
          'the audit window your scheme requires and no longer — this is '
          'surveillance data about trainees, often minors.',
    ),
    minimumAttendancePercent: SchemeParameter<int>(
      key: 'minimumAttendancePercent',
      label: 'Minimum attendance the scheme requires',
      value: null,
      unit: '%',
      whereToCheck:
          'NOT SET, and this tool will not guess it. Read the current PMKVY '
          'guidelines, your state skilling mission’s circular or the TESDA '
          'scholarship terms and enter the figure they state. Until then the '
          'app reports attendance percentages and refuses to call anyone '
          'eligible or ineligible.',
    ),
    confirmed: false,
  );

  final SchemeParameter<int> geofenceRadiusMetres;
  final SchemeParameter<int> maxLocationAccuracyMetres;
  final SchemeParameter<int> graceMinutes;
  final SchemeParameter<int> photoRetentionDays;
  final SchemeParameter<int> minimumAttendancePercent;

  /// Set only when the coordinator has looked at every figure above and said
  /// so. Exports are stamped DRAFT until then.
  final bool confirmed;

  List<SchemeParameter<int>> get all => <SchemeParameter<int>>[
    geofenceRadiusMetres,
    maxLocationAccuracyMetres,
    graceMinutes,
    photoRetentionDays,
    minimumAttendancePercent,
  ];

  /// The parameters still waiting for a value.
  List<SchemeParameter<int>> get unset =>
      all.where((p) => !p.isSet).toList(growable: false);

  /// True when an export may be stamped final rather than DRAFT.
  bool get isReadyToFile => confirmed && unset.isEmpty;

  /// Why an export is still DRAFT, or `null` when it is not.
  String? get draftReason {
    if (unset.isNotEmpty) {
      final names = unset.map((p) => p.label).join('; ');
      return 'DRAFT — these figures have not been supplied: $names.';
    }
    if (!confirmed) {
      return 'DRAFT — the coordinator has not confirmed that the parameters '
          'match the current scheme rules.';
    }
    return null;
  }

  SchemeParameters withParameter(String key, int? value) => SchemeParameters(
    geofenceRadiusMetres: key == geofenceRadiusMetres.key
        ? geofenceRadiusMetres.withValue(value)
        : geofenceRadiusMetres,
    maxLocationAccuracyMetres: key == maxLocationAccuracyMetres.key
        ? maxLocationAccuracyMetres.withValue(value)
        : maxLocationAccuracyMetres,
    graceMinutes: key == graceMinutes.key
        ? graceMinutes.withValue(value)
        : graceMinutes,
    photoRetentionDays: key == photoRetentionDays.key
        ? photoRetentionDays.withValue(value)
        : photoRetentionDays,
    minimumAttendancePercent: key == minimumAttendancePercent.key
        ? minimumAttendancePercent.withValue(value)
        : minimumAttendancePercent,
    // Changing any figure withdraws the confirmation: it has to be looked at
    // again.
    confirmed: false,
  );

  SchemeParameters withConfirmed(bool next) => SchemeParameters(
    geofenceRadiusMetres: geofenceRadiusMetres,
    maxLocationAccuracyMetres: maxLocationAccuracyMetres,
    graceMinutes: graceMinutes,
    photoRetentionDays: photoRetentionDays,
    minimumAttendancePercent: minimumAttendancePercent,
    confirmed: next,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    for (final p in all) p.key: p.value,
    'confirmed': confirmed,
  };

  static SchemeParameters fromJson(Map<String, Object?> json) {
    var out = SchemeParameters.initial();
    for (final p in out.all) {
      if (!json.containsKey(p.key)) continue;
      final raw = json[p.key];
      out = out.withParameter(p.key, raw is int ? raw : null);
    }
    return out.withConfirmed(json['confirmed'] == true);
  }
}
