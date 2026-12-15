/// Exactly what this tool's output is evidence of, and what it is not.
///
/// The wording lives here, in one place, and is shown in the app, printed in
/// the audit export and repeated in the README and the explainer site. It is
/// kept in the domain so that the claim and the code that makes the claim true
/// cannot drift apart.
library;

/// The single sentence that must sit next to any output of this tool.
abstract final class EvidenceClaim {
  /// What the tool produces. Deliberately not the word "proof".
  static const String headline =
      'Time-stamped, tamper-evident recorded evidence of attendance — '
      'not proof of attendance.';

  /// The one thing the hash chain does establish.
  static const String supports =
      'The hash chain shows that this log has not been altered after the '
      'records were written on this device: every record is hashed together '
      'with the one before it, and the app re-checks the whole chain and names '
      'the first record that does not add up.';

  /// The things it does not establish. Each one is a real, known attack.
  static const List<String> doesNotSupport = <String>[
    'It does not prove the selfie is of the right person. Nobody is matched '
        'against a face database here, and a photograph of a photograph, or of '
        'a phone screen, defeats a selfie check.',
    'It does not prove the GPS fix was genuine. Mock-location apps exist and '
        'need no root on either platform; a spoofed fix is recorded exactly '
        'like a real one.',
    'It does not prove the QR code was presented by its owner. A QR code can be '
        'photographed, forwarded and scanned by somebody else.',
    'It does not prove the device clock was right. The app refuses a record '
        'stamped before the last one and says so, but a clock moved forward, or '
        'moved back before the first record, cannot be detected from inside the '
        'app.',
    'It does not stop whoever controls the phone from deleting the whole file '
        'and starting a fresh chain. The chain detects alteration, not deletion '
        'of the entire log. Export often; a handed-over export cannot be '
        'retrospectively rewritten.',
  ];

  /// Said wherever the word "sync" would otherwise be used.
  static const String exportIsNotSync =
      'Exported is not synced. This app has no server and makes no network '
      'calls. An export writes one file on this phone for you to hand over; '
      'until somebody receives that file, nothing has left the device.';

  /// Said wherever the export layout is shown or written.
  static const String layoutIsOurs =
      'The export layout is this tool’s own working layout, not a '
      'prescribed scheme format. Check it against the current PMKVY, state '
      'skilling-mission or TESDA attendance requirement before you file it.';

  /// Said on every screen that holds a photo or a location.
  static const String surveillanceNotice =
      'Selfies and locations are surveillance data about trainees, who are '
      'often minors. It is collected for one purpose — scheme audit — and it '
      'stays on this phone. Collect no more of it than the audit asks for, and '
      'delete it when the audit window closes.';
}
