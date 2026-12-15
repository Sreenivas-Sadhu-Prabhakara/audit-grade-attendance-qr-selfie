# Audit-grade attendance — QR + selfie + geofence, in a hash-chained offline log

A centre coordinator stands in the doorway with a queue of trainees. Each one shows the
QR code on their enrolment card, the coordinator scans it, the phone takes a photograph
and reads its position, and one record goes into an append-only log that is hashed onto
the record before it. It works with the aeroplane mode on, and nothing leaves the phone
until the coordinator hands over a file.

Explainer site: **[docs/index.html](docs/index.html)** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).

## What this is evidence of — read this first

**Time-stamped, tamper-evident _recorded_ evidence of attendance. Not proof of attendance.**
That distinction is the whole design, and the app, the README, the explainer site and the
header of every export file all say it in the same words, from one place in the code
([`lib/domain/evidence_claim.dart`](lib/domain/evidence_claim.dart)).

**What the hash chain does show.** Every record is hashed together with the hash of the
record before it, so changing, deleting, reordering or inserting a record anywhere in the
file breaks the chain. The app re-walks the chain and names the first record that does
not add up. That is a real guarantee: **the log has not been altered after the records
were written on this device.**

**What it does not show — each of these is a real, known attack, not a theoretical one:**

- It does **not** prove the selfie is of the right person. Nobody is matched against a
  face database here, and a photograph of a photograph, or of a phone screen, defeats a
  selfie check.
- It does **not** prove the GPS fix was genuine. Mock-location apps exist and need no
  root on either platform; a spoofed fix is recorded exactly like a real one.
- It does **not** prove the QR code was presented by its owner. A code can be
  photographed, forwarded and scanned by somebody else.
- It does **not** prove the device clock was right. The app refuses a record stamped
  before the last one and says so loudly, but a clock moved *forward*, or moved back
  before the very first record, cannot be detected from inside the app.
- It does **not** stop whoever controls the phone from deleting the whole file and
  starting a fresh chain. The chain detects alteration, not deletion of the entire log.
  Export often: a file already handed over cannot be retrospectively rewritten.

If you need a sentence for an audit file, this is the honest one: *these records were
written on this device at these times and have not been altered since.*

## What it does

- **Sessions.** A batch code, a centre name, the scheduled start and end you assert, a
  geofence captured by standing at the centre, a radius, and the roster of QR codes
  enrolled in that batch. A scan that is not on the roster is never recorded as present.
- **Marking.** Scan, selfie, position fix — then record. The three capture steps each
  report what happened, including what did not happen.
- **Eleven ways a mark becomes an exception instead of attendance**, listed below. Each
  one is recorded as a record in the chain, naming the reason. None of them is ever a
  silent present and none of them leaves a blank cell.
- **An append-only register.** No edit path and no delete path exist anywhere in the app.
  A correction is a NEW record naming and superseding the original; both stay in the file
  and in every export, visibly marked. Every count and percentage is derived by replaying
  the records — no running total is ever stored.
- **Chain verification on the opening screen**, re-walked every time it is shown, naming
  the exact record where it first breaks.
- **A clock-anomaly list.** A record stamped earlier than the one in front of it is not a
  chain break — the chain says nothing about clocks — but it is a spoofing signal, so it
  is shown on its own and written into every export.
- **One audit export file**, which can be read back and re-verified by this app on
  another phone. That is the whole of the "sync": see below.
- **A retention purge.** Selfies past the window you set are deleted at start-up. The
  records keep the photograph's hash, so the chain still verifies after a purge.

## Who it's for

Government-funded skilling and TVET batches, in India and the Philippines, and the centre
coordinators who have to show a scheme auditor that the people on the muster roll were
actually there. Paper muster rolls are trivially faked, and a faked one gets a whole batch
disqualified.

The app runs on **one phone at the centre** — the coordinator's. Trainees do not install
anything.

## Every way a mark fails, and what gets recorded

The checks run in this order, and the first one that fails is the recorded reason. **No
path through the decision returns "present" with a check skipped**, and every attempt
produces a record. The table below is the test table in
[`test/marking_test.dart`](test/marking_test.dart); a test asserts that every reason in
the code has a row in it.

| # | Check | Reason recorded when it fails |
| --- | --- | --- |
| 1 | The session has a roster | `sessionRosterNotConfigured` |
| 2 | The session has a captured centre | `sessionCentreNotConfigured` |
| 3 | The device clock is not behind the last record | `clockBehindLastRecord` |
| 4 | The camera read a code | `qrUnreadable` |
| 5 | The code is on this session's roster | `qrNotOnRoster` |
| 6 | This trainee is not already marked present here | `alreadyMarked` |
| 7 | The moment is inside the session window plus grace | `outsideSessionWindow` |
| 8 | A selfie was captured and stored | `selfieMissing` |
| 9 | A position fix arrived and is a real place | `locationUnavailable` |
| 10 | The fix is precise enough to place the phone | `locationTooImprecise` |
| 11 | The fix is inside the fence | `outsideGeofence` |

Three details worth stating plainly:

- **A coarse fix is not a pass.** If the phone's own reported accuracy is wider than the
  fence, the fix cannot show the phone was inside it, so the mark becomes an exception.
  With no accuracy figure at all, the tool treats the silence as imprecision, not
  precision.
- **A previous exception never blocks a retry.** A trainee who failed the fence and then
  walked inside can mark again. A previous *present* mark does block one, and the
  duplicate attempt is itself recorded.
- **"Not marked" is its own state.** A roster code with no record at all is shown as not
  marked — never folded into present, never folded into the exceptions, never blank. If
  the coordinator abandons an attempt before pressing record, nothing is written and the
  trainee stays "not marked".

## The named rules it implements

| Rule | What this tool does about it |
| --- | --- |
| Scheme attendance norms — PMKVY, state skilling missions (India) | **Nothing is quoted.** No norm number, minimum attendance percentage, grace period or penalty figure appears anywhere in this code. The minimum attendance percentage is a coordinator-entered parameter that starts **empty**, and until it is filled in the app reports percentages and refuses to call anyone eligible or ineligible. |
| TESDA scholarship attendance terms (Philippines) | The same. TESDA is named only as the document you have to read; none of its contents is reproduced here. |
| The prescribed attendance file layout, whichever applies to you | **This tool's own working layout**, stated as such in the app, in the file's own header, and here. See below. |

Every coordinator-set figure lives in exactly one file,
[`lib/domain/scheme_parameters.dart`](lib/domain/scheme_parameters.dart), each annotated
with where its value is supposed to come from and shown in the app as `unverified` or
`not set` — not only in this README. **Until every figure is supplied and the coordinator
confirms the set, every export is stamped `DRAFT`**, and changing any figure withdraws the
confirmation. That is deliberate: an attendance file that looks final but was judged
against a made-up threshold is worse than no file at all.

## The audit export, and why it is not a sync

There is no server in this app and it makes no network calls at all. "Sync for audit
export" is an **export and import of the signed log**, and working offline is the normal
case, not a fallback.

- An export writes **one CSV file** into the app's own folder on the phone. Handing it
  over is a separate act, through the system share sheet, that the coordinator takes.
- The app records when a session was last *written to a file*. It never says "synced",
  because whether anybody received the file is not something the app can know.
- The same app on another phone can read an export back and re-verify its chain.
  Imported records are **shown, not adopted**: adopting them would break the one chain
  this device is the author of.
- A single-session export carries only part of the chain, so a third party cannot
  re-walk it on its own. The file says so at the top. Export the whole log when somebody
  needs to verify it.

**The layout is this tool's own.** No published PMKVY, state-mission or TESDA attendance
layout is reproduced, because none could be quoted here with confidence. The columns are
defined in exactly one file,
[`lib/domain/audit_export.dart`](lib/domain/audit_export.dart), and every file written
carries this notice in its own header:

```
# LAYOUT NOTICE: The export layout is this tool's own working layout, not a prescribed
# scheme format. Check it against the current PMKVY, state skilling-mission or TESDA
# attendance requirement before you file it.
```

Each file also carries what the evidence does and does not support, the chain verdict over
the whole log, any clock anomalies, the DRAFT/FINAL stamp, and a `what_this_record_means`
column that spells out in words whether a row is attendance or not.

## Selfies and location: whose data this is

**This is surveillance data about trainees, who are often minors.** It is collected for
one purpose — scheme audit — and the app is built to collect no more of it than the audit
needs.

- **It never leaves the phone.** No network calls, no analytics, no crash reporting, no
  cloud. A test (`test/domain_purity_test.dart`) fails the build if any file under `lib/`
  so much as mentions an HTTP client or a socket.
- **Who can read it.** Everything the app writes sits in the app's own private documents
  directory — Android internal app storage, the iOS app container — not the shared
  gallery and not a public Downloads folder. In practice that means: **anyone who can
  unlock this phone and open this app**, anyone who takes the phone and roots or
  jailbreaks it, anyone who restores an unencrypted device backup, and anyone the
  coordinator hands an export file to. Nobody else. There is no remote administrator and
  no support account, because there is no server.
- **File names carry no identifiers.** A selfie is stored under the SHA-256 of its own
  bytes (`selfie-<hash>.jpg`); an export is `attendance-<this tool's session id>-<time>.csv`.
  No trainee code, name or document number appears in a file name — a file name is read
  by every backup, indexer and file manager the phone has.
- **The record holds a code, not a person.** The trainee code is the scheme's own
  enrolment code from the QR card. Do not put names, phone numbers, Aadhaar or PhilSys
  numbers in a roster; the app says so on the roster screen.
- **Retention position.** Keep the selfies for the audit window your scheme requires and
  no longer. The app deletes selfies past the window you set, at start-up, without being
  asked — because surveillance data that nobody remembers to delete is the normal outcome.
  The default is a working default with no scheme basis; set it to what your scheme
  actually requires. **Deleting the photographs does not break the chain**, because only
  the photograph's hash was ever part of it.
- Deleting the app deletes the log, the photographs and the exports. There is no backup
  anywhere. The export file is the only copy you can keep.

## Build & run

Flutter 3.44 or newer with Dart 3.12.

```sh
flutter pub get
flutter run                 # on a connected phone

flutter test                # the chain, the decision table, the export layout, the app
flutter analyze
dart format --output=none --set-exit-if-changed .

flutter build apk --release # Android
flutter build ios --release # iOS, on a Mac with Xcode
```

The app asks for the camera the first time you scan or photograph, and for location the
first time you capture a centre or mark. Refuse any of them and the app keeps working —
it records exceptions naming the refusal instead of attendance.

## How the code is laid out

```
lib/
  domain/   pure Dart: the chain, the decision table, the export layout. No Flutter imports.
  data/     the local file store and the camera/location wrappers
  ui/       screens and widgets
test/       table-driven tests per rule, chain-tampering tests, and widget tests of the gate
docs/       the explainer site published with GitHub Pages
```

`lib/domain/` holds all the business logic, imports no Flutter and reads no clock of its
own — every decision that depends on "now" takes the moment as an argument. A test
enforces both.

| File | What it owns |
| --- | --- |
| `domain/chain.dart` | The SHA-256 hash chain and `verifyChain`, which names the record where it breaks |
| `domain/attendance_entry.dart` | One immutable record, its canonical hashed field order, and the eleven exception reasons |
| `domain/attendance_log.dart` | The document, every derived count, corrections, clock anomalies, retention |
| `domain/marking.dart` | `decideMark` — the decision table, in order |
| `domain/session.dart` | Sessions, rosters, the session window |
| `domain/geo.dart` | Haversine distance and whether a fix is a real place at all |
| `domain/scheme_parameters.dart` | Every coordinator-set figure, and the DRAFT gate |
| `domain/audit_export.dart` | The export layout — the only place it is defined — and the importer |
| `domain/evidence_claim.dart` | The claim, in the words the app, the README, the docs and every file use |

## Dependencies, and why each one is here

Six, plus the Flutter SDK and the lint rules. Each one does something the app cannot do
itself; there is no state-management, date, i18n, HTTP, analytics or crash-reporting
package, and no bundled or downloaded fonts.

| Dependency | Why |
| --- | --- |
| `flutter` | The SDK. |
| `crypto` | SHA-256. The hash chain is the product; Dart's own libraries do not ship a digest. |
| `mobile_scanner` | The only way to reach the platform barcode scanners (ML Kit on Android, Vision on iOS) from Dart. |
| `image_picker` | Opens the platform camera for the selfie. Smaller than driving a camera preview ourselves, and it keeps the photograph out of the shared gallery. |
| `geolocator` | The platform location services, with the permission and service-enabled states the geofence check needs. |
| `path_provider` | Finding the app's own private documents directory on both platforms. |
| `share_plus` | Opens the system share sheet so the coordinator can hand an export to whoever is collecting it. The app deliberately has no way to send anything itself. |
| `flutter_lints` | Lint rules, development only. |

## Scope and accuracy — what this does NOT do

- **It does not prove anybody attended anything.** See the top of this file. It records
  evidence and protects that record from later alteration; the strength of the evidence
  itself is exactly as strong as a selfie and a phone GPS fix, which is to say
  defeasible.
- **It does not verify faces.** There is no face matching, no liveness detection, and no
  comparison against an enrolment photograph. It stores the photograph the camera
  produced.
- **It does not detect a spoofed location.** Neither platform reliably tells an app that
  a fix came from a mock provider, and this app does not pretend otherwise.
- **It does not sync, back up or upload.** One phone, one file. If the phone is lost,
  wiped or reset, the log goes with it. The export file is the only backup and you have
  to remember to take it.
- **It quotes no scheme rule.** No norm number, no minimum attendance percentage, no
  penalty, no prescribed file layout. Those are yours to read and enter, and the app
  stamps its output DRAFT until you say you have.
- **It does not make anyone compliant, certified or eligible**, and it issues no verdict
  on a trainee without a threshold you entered yourself — and even then it shows the rule
  and says the figure is unverified.
- **It cannot verify a chain it did not author.** Importing an export shows and re-checks
  those records; it does not merge them into this phone's log.
- **It has no multi-device roster distribution, no printing, no certificates, no payroll
  or stipend calculation, and no biometric capture.**
- **English-only interface.**

MIT licensed.
