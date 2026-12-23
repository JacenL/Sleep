# Implementation and verification sequence (finished)

> **History.** Built on December 22. [PROGRESS.md](PROGRESS.md) says what exists.

For Claude after the owner requests implementation. Each phase should
stand on its own with existing tests green. Use [FEATURES](FEATURES.md)
for the interaction contract and [TECHNICAL_PLAN](TECHNICAL_PLAN.md) for
storage, serialization and alarm behavior. Record results by phase, with
the exact revision and checks still outstanding. No commit, merge, push
or installation is implied.

## 0. Establish the working baseline

1. Read AGENTS.md, current ROADMAP status and [Claude's brief](CLAUDE_HANDOFF.md).
   Confirm ownership of files and the branch difference. The draft is
   **uncommitted in Codex's worktree**. Confirm the agreed transfer includes
   every path in [PROGRESS](PROGRESS.md), including untracked files. If
   absent, arrange an owner-approved transfer before modifying the draft.
   Do not edit another agent's worktree or include the older McCauley script.
2. Verify Swift 6 strict concurrency, iOS 26 and the existing XcodeGen
   spec. Regenerate after branch changes or file additions. Run science,
   build and app unit tests. Capture the initial results before refactoring.
3. Re-read the applicable docs, including private tracking notes before
   night detection work. Leave the night rule and science package untouched
   for these features. Existing comment-only changes stay with their draft.
   Clarify any missing authorization before a dependency, new Health type,
   change of model, parameter or displayed meaning.

**Pass when** the baseline is reproducible on the assigned simulator and
the draft, its tests and existing uncommitted work are accounted for. The
prior test counts are historical evidence, never a reason to skip failures.

## 1. Protect the journal and existing store

Depends on 0. Treat the next three issues as release blockers for quick
nap placement.

1. Add synthetic on-disk migration coverage from the pre-journal schema
   before refactoring the model. Validate the two allowed row shapes, identity
   on replace and safe handling of malformed or obsolete codes. Keep counts,
   fields, original storage URL, frozen predictions and settings intact.
2. Introduce a single save boundary. Refactor the internal manual insertion
   while preserving its existing public save and reconciliation behavior.
   Add injectable failing reads and save failures. Reject stale editors and
   multiple commits from one request.
3. Coordinate suspended saves with erase and detection. Test a source
   whose read suspends on demand. Start conversion, mutate or erase, then
   release that precise read. Do not use sleeps to approximate the race.
   Invalidate the matching pre-save forecast revision before a check-in can
   pair with it. Make failure and cancellation leave no stray pending rows.

**Pass when** reopening twice preserves all old values, conversion creates
one typed row and removes exactly the selected note, and injected failure
restores the note with zero inserted rows on disk. A fresh timed request
with no note ID must also fail to write after erase. Unrelated manual
sleep, detection suppressions, zero marks and pending open bedtimes survive.
Run DataLayer, DetectionRegression, DetectionStorage, ShortEntry, day
journal, check-in, export and sleep log stress tests.

## 2. Complete the nap and date flows

Depends on 1. Keep the row in Energy and Sleep. Connect the editor to the
guarded service. Add date-specific sleep reads, partial states, correction
links, save receipts and the point-in-time low-event wording. Use the
existing sleep form for records that require review.

| Synthetic case | Acceptance criterion |
| --- | --- |
| Length only, two notes on one day, edit one, delete one | No fabricated time. No change to sleep records, dashboard days, ledger, regularity, plan, curve, events, reminders or existing ratings at a fixed now. The intended UUID alone changes. |
| 0, negative, 1, 179, 180 and extreme integer minutes | Only 1 through 179 qualify. No conversion overflow. A longer report routes to full review. |
| End at 09:59, 10:00, 19:59, 20:00 and a future instant | Only eligible nonfuture ends in [10:00, 20:00) pass. No automatic main sleep entry. |
| Touch, overlap, 29:59 and 30:00 gaps on either side | Reject all but the exact 30-minute gap when otherwise isolated. Exercise typed, automation, detected, Health asleep and in-bed sources. Direct awake conflict goes to review. |
| Incomplete read, canceled read, late arriving Health data, concurrent manual edit, stale note, open bedtime | Save remains retryable or resolves to a note. No claim that unavailable Health data was checked. Do not join or close a bedtime. Later imports use ordinary precedence. |
| Known night, manual zero, detected zero, missing night, nap-only history | Match [ledger examples](SCIENTIFIC_AUDIT.md#mathematical-checks-and-limits). A nap cannot manufacture a known night. No forecast solely from notes or naps. No retroactive changes to frozen check-ins. |
| Today, yesterday and a date older than the 64-day dashboard | Correct selected day survives placement, navigation and relaunch. A converted old note is visible as sleep. No stale “nothing logged” while loading. |
| Midnight, spring gap, repeated hour, skipped midnight, travel and clock changes while editing | Civil notes keep their date. Timed entries use elapsed duration and local end day. Display both offsets when ambiguous. Revalidate a changed calendar before committing. |
| The [short-night example](SCIENTIFIC_AUDIT.md#reproduced-examples) | Event timestamp unchanged. The detail describes a low prediction at that time without promising persistence. |

Compare same-time snapshots using injected time and fixed calendar. Freeze
sensor inputs and skip independent foreground app-use effects for this
comparison. Separately test that an actual foreground visit still follows
the current rule. Check the effect on a reminder-enabled dashboard and on
history after an edit. Run UI tests for note → placed nap → edit/delete,
empty history, unknown night, duplicate, failure and a large-text date.
**First useful delivery** is safe manual capture and correction. No alarm
or workout permission is required.

## 3. Finish activities, data controls and check-in access

Depends on 1 and the day reader from 2. Complete the menu, manual date/time
editor, Undo, deterministic ordering and read-only rating links. Route
Log activity through the same service. Validate the displayed choice and
success dialog against the actual write. Keep bedtime and wake automation
behavior unchanged.

- Exercise all event codes, two quick repeats, same-instant ordering, zone
  changes, blocked future entries, stale Undo after editing, cancellation
  and true persistence after cold launch. Test the direct rate-first route,
  today-only check-in and missing forecast. The rating form stays blank.
- Verify raw Day log CSV headers, blank cells, offsets, sorted rows, quoting,
  repeated exports and conversion exactly once. Check that the existing
  nightly spreadsheet and other raw files retain their meanings. Reopen
  Your data across changes and wipe any stale export after erase or error.
- Reopen the disk store after erase. No app journal, stale share preview,
  check-ins or newly recreated sleep remain. Preserve the established
  automatic-detection suppression policy. Never erase Health.
- Run existing Shortcut, DataExport, DayJournal and app unit suites. Add
  UI journeys for direct logging, backdating, correction, export and delete.
  A successful Swift call alone cannot verify Siri phrases, shortcut
  discovery, lock behavior or cold launch.

**Pass when** each manual entry can be understood, corrected and removed
without changing a forecast, requiring Health or creating false activity
absences. The adjacent-event comparison is optional and comes only after
the plain list is correct.

## 4. Enable optional workout display

Depends on 3. Use only approved read-only HKWorkout access. Keep the sleep
permission path separate. Update the Health scope in CLAUDE.md when the
feature is adopted and the UI description in DESIGN.md. Verify generated
usage text from project.yml. Do not request nutrition, route, steps or
daylight data for this feature.

**Pass when** a spy reports zero requests and reads before enable and after
disable. Cover unavailable, empty authorized, empty possibly denied,
request failure, query failure, revocation, midnight boundaries, 23/25-hour
days, future ends, zero-length workouts, overlapping manual entries and
repeated UUIDs. Deliver success and failure out of order after a date switch,
disappearance, disable or erase. Neither results nor old errors may leak.
No workout copies in the database, exports, logs, notifications or widget.
Run the Health fakes and UI tests. Mark live Health unverified until tried
on an authorized device with an actual readable workout. No wearable is a
prerequisite for the manual feature.

## 5. Add planned rest independently of alarms

Depends on 2 and the erase/export safeguards in 3. Add the durable rest
entity and test both direct and intermediate upgrades. Implement the
silent state transitions with a clock fake and an in-app start/finish
flow before adding system calls. Support a single duration input or
explicit end, a time overlap with a known plan, partial setup and no plan.
Add start and end shortcuts with local authentication. In a composed
Clock shortcut start the external timer only for a successful **new**
session. Keep the built-in timer action separate from the app's alarm.

**Pass when** double starts, duplicate stops, an unrelated open bedtime,
an overnight automation during rest, app suspension, kill and relaunch,
manual clock changes, a different zone, midnight and an ignored receipt
never create sleep. Dismiss writes no zero. Reported sleep may be shorter,
longer or absent. Conversion consumes the intended receipt once, never an
unrelated new rest. Verify rest-only export and deletion. A Clock failure
must leave a clearly silent app session with no claim of alert delivery.

## 6. Add the optional wake alarm

Depends on 5. Implement the adapter and fake before connecting AlarmKit.
Add only the necessary purpose text and fixed alarm configuration.
For every arrow in the [recovery table](TECHNICAL_PLAN.md#start-nap-and-alarm-recovery)
interrupt before and after each durable save and system call, then relaunch
with a fake source of truth. Validate the session ID and user-facing state.

- Cases include first prompt, denial, revoke, deadline during prompt,
  maximum limit, schedule failure, acknowledgement save failure, alarm
  list error, cancel racing alert, stop by hardware, duplicate callback,
  old callback after a new start, system dismissal without an app callback,
  delete during scheduling and failed cleanup on erase.
- A requested alarm must be confirmed scheduled or have an explicit
  unresolved or failed status. A silent rest needs an explicit choice.
  Never duplicate an unresolved alarm, silently fall back, recreate erased
  data, claim cancellation on error or infer sleep from any callback.
- On an approved iPhone build verify real sound and stop behavior with the
  screen locked, app closed, Focus and Silent mode, across reboot and on
  conflicting alarms. Check the hidden or separately locked app warning.
  Verify the shortcut can still be used without alarm access. Keep the
  feature optional and avoid delivery guarantees.

**Pass when** all fake transitions recover correctly and the device checks
are documented. Until then the alarm is experimental and the preceding
manual release remains independently usable.

## 7. Decide whether to add another target

Depends on 5. Try the configured shortcut first. If repeated access still
requires unnecessary navigation, prototype an app-opening control. Add a
Live Activity only for an ongoing rest when glancing at remaining time is
useful. Verify provisioning with the existing account, same app store URL,
cold process routing, generic content under lock, normal and redacted
presentations, Dynamic Island, disabled authorization, user dismissal,
stale end, early end and deletion. Recheck that there is no second database
or entitlement-driven move. No extra target is needed for 1–6.

**Pass when** every operation still works with the extension disabled,
dismissal has no effect on a wake alarm, protected data stays private,
and no background polling or persistent activity is introduced. If this
gate fails, keep shortcuts and the in-app flow.

## Build and release checks

Use only the simulator assigned to the implementing agent. The example
uses Claude's Pro Max. Use Claude's 17e for contrast audits if needed.
Codex uses iPhone 17. Run each invocation in the implementing worktree
with its own temporary DerivedData path.

```sh
xcodegen
swift test --package-path Packages/SleepScience
destination='platform=iOS Simulator,name=iPhone 17 Pro Max'
derived="$(mktemp -d /private/tmp/SleepJournal.XXXXXX)"
xcodebuild -project Sleep.xcodeproj -scheme Sleep -destination "$destination" -derivedDataPath "$derived" build-for-testing
xcodebuild -project Sleep.xcodeproj -scheme Sleep -destination "$destination" -derivedDataPath "$derived" -parallel-testing-enabled NO -only-testing:SleepTests test-without-building
xcodebuild -project Sleep.xcodeproj -scheme Sleep -destination "$destination" -derivedDataPath "$derived" -parallel-testing-enabled NO -only-testing:SleepUITests test-without-building
```

During each step select relevant test classes or methods. Before delivery
run the full app and UI suites, including dashboard, manual persistence,
day detail, alerts, export/delete, check-ins and accessibility. Launch and
visually inspect every touched screen with invented regular and empty
fixtures, permission denied, dark and light, long text, VoiceOver, reduced
motion and increased contrast. Use real persistent synthetic storage for
relaunch and migration, as fixtures reset in memory. Recheck response time
on long histories and absence of workout reads on a normal dashboard launch.

Document observed results, failures and untouched cases separately. Simulator
tests cannot establish phone accuracy, physical alarm delivery, Siri or
live Health. No owner-device work without authorization. Follow the AGENTS
backup, private simulator migration rehearsal, approved branch, signed
Release over-install, post-install row comparison and expiry checks if a
device installation is later requested. Never uninstall on the phone.
