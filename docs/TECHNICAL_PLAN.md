# Technical plan for the journal and planned rest (built)

> **History.** Built on December 22. [PROGRESS.md](PROGRESS.md) says where it differs.

Proposed design against `90e9201` and the [draft inventory](PROGRESS.md).
This is a blueprint. [Interactions](FEATURES.md) define what each action
means. [Apple sources](RESEARCH.md#iphone-capabilities) cover the platform
claims. No third-party dependency, network, account, model change or new
sleep source is needed.

## Ownership and integration

Keep `AppEnvironment` as the composition root. Main-actor services own
SwiftData and all mutations. Pass immutable value snapshots across suspension
points. SwiftUI renders observable state. Inject calendar, time and fakes
at the service boundary. Leave all sleep math and classification in the
existing package. Proposed type names below are implementation suggestions.

| Area | Existing files | Recommended change |
| --- | --- | --- |
| Storage | `App/Services/PersistentModels.swift`, `DayJournal.swift`, `ManualSleepStore.swift` | Retain the draft JournalRecord. Expose a synchronous internal typed insertion that reconciles but does not save. Keep existing public callers saving as before. |
| Reads and writes | `AppEnvironment.swift`, `SleepStore.swift`, `HealthKitSleepStore.swift`, `NightlyHistory.swift` | Add a small journal service and observable day model. Reuse the combined reader's completeness flag and nightly report range pattern. Keep Health sleep and workouts independent. |
| Updates | `App/RootView.swift`, `App/SleepApp.swift`, `Services/AlertnessChecks.swift`, `SleepIntents.swift` | Keep scene activation, detection and minute refresh. Make sleep mutations invalidate old snapshots synchronously before scheduling refresh. No artificial foreground use from background actions. |
| UI | `App/Features/Today/{TodayView,DayLog,NapEditor,EventDetailView}.swift`, `Sleep/{SleepView,DayDetailView,EntryEditorView}.swift`, `Insights/{AlertnessCheckView,InsightsView}.swift` | Keep draft entry points. Move selection, validation, sorting and I/O out of view bodies. Use the actual sleep editor for corrections. Keep the check-in prompt and history separate. Fix only the low-event copy. |
| Activities | `Services/{DayIntents,WorkoutLog,SleepIntents}.swift` | Keep one shortcut provider and the existing WorkoutSource protocol. Separate persisted event values from system intent presentation at the boundary. |
| Data controls | `Services/DataExport.swift`, `Features/Settings/YourDataView.swift` | Make raw export deterministic. Invalidate stale exports after writes and erase. Extend deletion to all new state and external alarm cleanup. |
| Rest, later | New `Services/RestSession.swift`, `RestAlarm.swift`, `Features/Today/RestEditor.swift` and additional app intents | One durable session, one optional alarm, app-process reconciliation. Optional separate widget extension only after a signing and device check. |
| Configuration | `project.yml`, then XcodeGen | Preserve the draft's workout purpose text. Add the alarm purpose only with AlarmKit. Add Live Activity support and extension target only with that feature. Never hand-edit the project or generated plist. |

## Draft review before building on it

These are findings from source inspection unless identified as reproduced.
The five DayJournal tests exercise happy paths and selected boundaries.
They do not prove correctness under cancellation or failure.

| Finding | Failure to guard against | Disposition |
| --- | --- | --- |
| `saveNap` awaits `combined.records`, which drops source errors | A failed sleep query looks like a clean gap. Local records may also change while suspended. | Use a completeness-aware read, recheck the local state, and keep Save note available. |
| `changeJournal` calls `manual.add` | Both currently share mainContext and the inner save includes the deletion. It works today but the outer rollback cannot undo that save if a later step fails. | One owner of the final save, with no suspension or throwing work after it in the mutation. |
| `eraseAll` waits only for detection, while a new nap can await Health without a note ID | A suspended save can recreate data after erase. A stale check-in can also use the pre-nap curve before refresh finishes. | Add a write generation for erase, a separate sleep revision for pairing and an in-flight operation gate. |
| `NapDraft.init` reconstructs an old day at today's clock time. Just woke ignores that day. | A skipped time or a date clamp can move the note. An older note can become a nap today without a clear date choice. | Carry the civil key unchanged until explicit edit. Make end selection explicit on older notes. Reject failed round-trips. |
| `DayEntries` reads naps only from `dashboard.snapshot.days` | Dashboard loads 64 days. Older conversions disappear from Day log while remaining in sleep storage. Snapshot can also be nil or stale after save. | Request the selected day's actual merged sleep independently. Preserve the row during refresh or show loading. |
| `DayLog` starts unstructured tasks on phase and toggle changes | A scheduled load can start after disappearance. A late authorization error can repopulate an old screen. The preview for unavailable Health does not cover an empty successful request. | Use one cancellable, keyed read per visible date and check generations on both result and error. Add separate fakes. |
| A malformed `JournalRecord` can fall through to a nap editor or export as a nap | Optional fields permit invalid combinations. Unknown codes disappear in the list. | Decode and validate a tagged value before rendering, editing or exporting. Never guess sleep from an unknown row. |
| `LogDayEventIntent` uses cross-device authentication and calls the shared environment | In a widget process the singleton would refer to a different container. A protected write could be attempted with this phone locked. | Use local unlock for these new actions. Keep writes inside the app target. Preserve existing bedtime and wake automation policies. |

## Persistence contract

**Journal.** Reuse the existing draft entity and column names. UUID identifies
this version of a row. Replacing edits already mint a new UUID. Keep that
behavior for stale-editor rejection and Undo. Fetch by UUID and expected
variant, require exactly one match and fail closed on mismatch. Never convert
an activity to sleep through a stale reference. Validate before saving.

| Variant | Required | Absent | Date interpretation |
| --- | --- | --- | --- |
| Duration note | id, valid year/month/day, integer minutes in the existing quick-entry range | eventRaw, time | Civil date, retained across zone changes |
| Manual event | id, eventRaw in meal/lightMeal/usualMeal/largeMeal/caffeine/exercise and, since December 25, daylight/brightLight/alcohol/awake, absolute time no later than now, day components at entry. Caffeine may add `caffeineMG`, a positive whole number. Blank means unknown | minutes | Reproject the instant into the current calendar on screen and export. Stored components are not a second ordering key. |
| Placed nap | Existing completed typed SleepEntry with absolute start and end | No residual journal copy | Computed from merged sleep on every read. Never persist an isNap flag. |

Expose only validated value cases to the view model. Invalid legacy data
gets an unavailable-entry row with a removal path and a clear export error.
Leave unknown times and durations unset. Keep `NightKey` conventions.
Do not reconstruct a note via an arbitrary midnight or today's hour. Round
trip year/month/day through Calendar and verify the intended day exists.
Preserve an unrepresentable original key for display and explicit correction.
Respect the app's existing calendar basis. A change of calendar identifier
is not a zone shift. Do not silently reinterpret stored keys under a
different calendar system. If supporting multiple civil calendars, persist
the identifier with a migration decision first.

**Migration.** Keep the current app-private container URL and existing
entities. Test the eight-entity pre-journal schema, the nine-entity draft
and later the additive rest schema using temporary on-disk stores in the
style of `AppTests/DetectionRegressionTests.swift`. Populate all old types,
including open and completed sleep, zero origins, exclusions, settings,
app uses, preferences, tracking checks and frozen ratings. Close the old
container, open the new one at the same URL, compare IDs, values and counts,
save one new row, close and reopen twice. Test skipping the journal-only
revision. Try automatic additive migration first. If incompatible, preserve
the old store and define a versioned migration before proceeding. No
destructive fallback, new default URL, reset on launch or App Group.
A private backup rehearsal on the assigned simulator is an additional
pre-install gate under AGENTS.md, never a source of fixtures.

## Saving a nap

1. Capture an immutable request with the original note ID if any, timing
   mode, explicit date selection, form-open instant, calendar and current
   erase generation. Validate the bounded integer before converting to
   seconds. Check that the intended day is not in the future. For length
   only, use a synchronous journal write with no sleep or Health query.
2. For timed entry subtract elapsed minutes from the selected wake instant.
   Reject a future end, unresolved repeated clock hour, nonexistent local
   time or changed zone pending review. Display both endpoints, including
   offset when ambiguous. Call `DayAssigner.isNap` on the proposed single
   typed fragment. Use the package constants for duration and join gap.
3. Await any running detection. Read a range expanded by one join gap on
   each side via `CombinedSleepStore.readSources`. Use the existing Health
   sleep integration without prompting for workouts. If a participating
   source throws, preserve the draft and offer retry, note or full review.
   A device with no configured Health source can use local records.
   A successful empty result cannot prove access. Describe the check as
   covering visible records only. Do not insist on a new Health grant.
4. On return check task cancellation, erase generation, editor lifetime,
   local day/zone, any newer detection or sleep revision, and the original
   note's identity. If the history changed, reread before committing.
   Recheck `manual.currentRecords` synchronously and inspect `openEntry`
   separately because currentRecords emits completed samples only. Decline
   quick placement if the open interval starting at bedtime can overlap or
   join the nap. Keep unrelated earlier naps possible. Do not consume,
   move or discard the bedtime.
5. Let [s,e) be proposed sleep, g the join gap. For visible non-awake raw
   [a,b) block if `a < e + g && b > s − g`. This includes touching ends,
   excludes a gap of exactly g, and is intentionally conservative before
   allowance and precedence. For explicit Health awake time use actual
   intersection only, `a < e && b > s`, and offer detailed review because
   a typed entry would win. Do not block a nearby nonoverlapping awake
   sample. Use the existing package merger and assigner for final meaning.
   No atomic snapshot of an external Health writer is possible. Later
   imports use normal precedence, with review in Sleep, never a silent
   replacement rule specific to quick entry.
6. Own a single synchronous main-actor mutation. Resolve existing unrelated
   edits before beginning or abort if that save fails. Fetch the matching
   note, stage typed insertion and normal reconciliation, then delete the
   original note and consume a matching rest receipt if applicable. Save
   **once**. Roll back on failure and refetch affected objects. No await
   inside this section. Disable reentry while pending.
   Exact repeated sleep saves then collide, and old edit tokens fail.
7. On success advance the sleep revision immediately. Post the normal
   sleep-data change and use the dashboard refresh and reminder path.
   If running without a screen, also ensure the existing
   `refreshReminders` route runs. Coalesce refreshes using the existing
   read revisions. Never present a post-commit refresh error as a failed
   insertion. The sleep remains saved. A new check-in before a fresh
   matching snapshot should save unpaired, never reuse an earlier curve.
   Notes, activities, workouts and rest state neither invalidate forecasts
   nor schedule reminders. Ordinary foreground lifecycle refresh remains.

**Serialization.** MainActor alone is reentrant at await. Put shared write
coordination on the app environment. Mark erasing and invalidate outstanding
request tokens *before* awaiting detection, external cleanup or authorization.
Block new writes during erase. Recheck tokens after each suspension and
immediately before commit. On a detector pass starting during preflight,
wait and revalidate with a fresh read. Keep unrelated main-context edits
out of rollback. Do not hold a database transaction across system calls.
An erase attempts to cancel pending work even if erase itself later fails.

## Day reads, workouts and export

- Form a day interval using `Calendar.dateInterval(of: .day, for:)`. Handle
  nil without a forced unwrap. Query journal instants and ratings in the
  half-open interval, and notes by civil components. Use prior calendar
  day through next midnight plus the join gap, capped at now, to read
  merged sleep as in `NightlyHistory.load`. Filter assigned naps by
  selected date after merging. Respect current allowance once. Show partial
  source status. Day detail handles edits. Link to the originating record
  where possible. A merged episode can have multiple contributors.
- Key the read by visibility, selected civil date, zone and relevant
  revisions. Refresh on foreground, clock/zone changes, sleep saves and
  midnight. Follow today only if the user was viewing today. Clear the
  previous date's rows immediately. Sort timed values by instant with a
  deterministic source and ID tie break. Never fetch workouts in Dashboard,
  a widget, an export or a background task.
- Keep `WorkoutSource` injected. Request read-only `HKWorkout` separately
  after explicit enable, with an empty share set. Keep only the display
  preference. Query by strict end, post-filter positive intervals and
  nonfuture ends, deduplicate exact Health UUIDs only. No routes, heart
  rate or calories. Invalidate on disable, disappearance, erase or date
  change. Cancel the consumer task and check its token before starting
  the query, on error and on success. Ignore stale authorization responses.
  A revoked permission can look empty. Never show a granted/denied badge.
- Retain the draft `day-log.csv` columns `date,kind,minutes_asleep,time`.
  Since December 25 `caffeine_mg` follows them, and `alertness-check-ins.csv` ends
  with `midpoint_alertness`. Both are empty for older rows.
  Kind nap with empty time means **reported duration only**. Events have
  empty minutes and an ISO instant with offset. Use stable raw values.
  Sort by date, then timed entries by instant, then notes, with an ID tie
  break. Placed naps belong only to the existing raw sleep file and the
  appropriate derived sleep summaries. Frozen check-ins retain their own
  file. Preserve the default eight-column nightly spreadsheet. Do not
  export Health workouts or system alarm identifiers.
- Clear cached ShareLink data on change or erase, even if a later reload
  fails. Reset the workout preference and invalidate loading tasks. Keep
  existing detection suppressions and reminder cleanup. Report a local
  erase separately from any failed external cleanup. Do not affect Health,
  Clock or exported copies the person already chose to share.

## Start Nap and alarm recovery

Use a separate additive `RestSession` entity in the same app container.
Maintain at most one current receipt. It has a stable UUID, startedAt,
plannedEnd, optional endedAt for an explicit early finish, mode (silent,
external Clock, app alarm), phase, optional alarm UUID and pending cleanup
reason. Persist raw values defensively. Actual minutes asleep never come
from this entity. Only a previously finished receipt with confirmed cleanup
can be displaced. Retain it until dismissal, successful logging or a new
start. If exporting all local records add a separately labelled
`planned-rest.csv` for the current receipt with start, planned end, optional
explicit end, mode and status. Do not put rest into the sleep or nap CSV.

Inject an app-process coordinator with a replaceable AlarmKit adapter for
authorization, schedule, list, updates, stop and cancel. Use a deterministic
fake supporting delayed return, failed listing and orphan cleanup. Keep
Live Activity rendering behind a second optional adapter. No background
polling. Reconcile on app start, scene return, intent entry, observed
alarm changes and before a new start, deletion or export. While visible
derive time left from the stored end and system clock. A stale or manually
changed clock must never produce sleep.

| Transition | Durable action and recovery |
| --- | --- |
| Idle → running without app alarm | Save the window and mode. For the Clock shortcut return a typed “new session started” result only after commit. A duplicate start returns false and the shortcut must skip Start Timer. No claim that Clock is running. |
| Idle → scheduling | Serialize requests before authorization. Ensure no open bedtime or active session, validate duration and recheck the finish after the prompt. On denial or failure leave the previous receipt intact when possible. Persist scheduling state and alarm ID **before** calling AlarmKit. If the save fails do not schedule. |
| Scheduling → running | Use `NSAlarmKitUsageDescription`, authorization and a fixed one-shot alarm with a neutral label, no countdown or snooze. Persist acknowledgement after success. If acknowledgement fails, reconcile by ID, attempt cancellation for an abandoned start and expose uncertain status. Never retry under a new ID while the previous request is unresolved. |
| Interrupted scheduling | Wait for any same-process request to finish. On relaunch match the stored ID to the app's alarm list. Adopt the matching schedule if present. On a confirmed absence report no active alarm. On a thrown read retain the ID and show status unknown. No blind rearm. A scheduling limit is an explicit failure. |
| Running → ending | Mark cleanup pending before ending early. Cancel a scheduled alarm or stop a currently alerting one. If the state races, reread and reconcile. On failure retain the ID and show “Alarm may still sound” with Retry. Never tell the person it was canceled until verified. |
| Deadline or dismissal → receipt | An elapsed deadline ends the planned window. A system alarm may still be ringing. Keep a stop path until its absence is established. A dismissal or stop intent updates only the matching session. Ignore duplicate or old callbacks. Never infer a waking instant from them. |
| Receipt → saved or dismissed | After cleanup, consume the matching ID in the same save as a note or sleep, or remove on dismiss. Mismatch or save failure preserves the receipt. No automatic sleep, zero, check-in or follow-up reminder. |

On **Delete all**, invalidate new starts and wait out pending schedule calls.
Resolve the app alarm by its stored UUID before deleting the only recovery
handle. If this fails, keep that handle, report incomplete deletion and offer
retry. Do not strand a ringing alert. End this session's Live Activity and
clear the durable row with the other local records. If external cancellation
succeeded but local deletion failed, present the actual canceled state and
retry local deletion without rescheduling. Clock remains under user control.
A stale extension callback may clean up only its own presentation, never
recreate records. Opening a locked app or hiding it can affect alerts as
described in the [Apple review](RESEARCH.md#wake-alert-versus-visible-status).

## Optional system surfaces

Start with the app's existing shortcut provider. Use typed parameters,
local-device authentication, generic receipts and a foreground path for
initial authorization. Keep the Clock composition conditional on a new
session. Do not modify the existing bedtime and wake intents to implement
nap sessions. App-only shortcut execution must work on cold launch without
a SwiftUI view. A system-initiated background operation cannot establish
that the owner is using the app.

**Built December 25:** the `SleepControls` extension holds three controls and no data.
Each one opens the app on a form through `QuickEntry`. There is no Live Activity.

If justified, use XcodeGen to add a separately signed WidgetKit extension
with a shared, minimal presentation type. A control opens the app to the
requested action after unlock. Do not have a plain widget intent write
to SwiftData. A genuine Live Activity action can use `LiveActivityIntent`
in the app process. Pass an opaque session ID and end instant, never
health data. Check authorization, supply all presentations and a stale
state, and end on cleanup or next reconciliation. Dismissing the surface
must not cancel an alarm. An unavailable extension is a supported state.
No push, server, group entitlement, background audio, screen monitoring,
new sensor recording or always-running timer.
