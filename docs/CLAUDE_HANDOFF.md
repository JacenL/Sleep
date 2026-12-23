# Implementation brief for naps and Day log (finished)

> **History, not a task list.** This work was built and combined on December 22.
> Start from "Status and handoff" in [ROADMAP.md](ROADMAP.md). Rules here that
> later work changed, such as debt skipping every missing night, are out of date.

December 21, 2026 · Sleep · naps, daily activities and planned rest

**Start with safe manual nap logging.** A person who remembers only
“about twenty minutes” should leave with a useful entry and no invented
sleep timing. The app must continue working for someone who never opens
Day log. Night detection stays automatic.

**Built on December 21.** See [PROGRESS](PROGRESS.md) for what exists and where
it differs. The rest is kept as the original brief.

This brief is a plan. The owner asked Codex to stop implementation and
preserve the draft. Implement when the owner requests it. Optional,
read-only Health workout access is approved and starts off. No new
model, coefficient, displayed meaning, other Health type, dependency,
installation or git operation was approved by the research request.

## First action

Check AGENTS.md, the live roadmap, branch ownership and [PROGRESS.md](PROGRESS.md).
The code reviewed is the **uncommitted** draft in `sleep-codex` on
`codex/naps-activities` at `90e9201`. The branch tip alone lacks that
work. Check all paths against the inventory, particularly the six new
Swift files, the XcodeGen spec, generated usage text and the docs. Work
in your assigned folder after an agreed transfer. Do not switch, clean
or edit Codex's folder. Keep the older untracked McCauley verification
script out of this work. Never move private data or source logs into git.

With the draft available, regenerate the project and establish a baseline
on your assigned simulator. Then add a synthetic on-disk test for upgrade
from the eight pre-journal entities and a suspended-read test for erase
during quick save. Confirm the latter catches the race on the draft before
fixing it. Make both pass before extending the interface.
The [implementation plan](IMPLEMENTATION_PLAN.md) contains the commands,
dependency order and pass conditions.

## What already exists

The draft added JournalRecord, a three-mode NapDraft and NapEditor,
JournalBar on Energy and Sleep, Day log with activity editing and a
check-in link, a Log activity shortcut, read-only workout display and a
fake, local journal export and deletion, and five unit tests. It also
corrected one science comment. These are starting points. No session,
AlarmKit wake alert, widget, automatic nap inference or model adjustment
exists. DESIGN.md and the Health section of CLAUDE.md still describe the
earlier app. Update them when adopting the features.

Codex rebuilt for iPhone Air, ran 131 package tests and all 158 app unit
tests successfully and checked the CLI. No new UI was reviewed or UI-tested.
No device, real workout, migration of the draft schema, Siri, extension or
alarm was verified. Existing passing tests do not cover the failure paths
below. No personal validation follows from these counts.

## Decisions to implement

1. **Reported length.** Save a civil date and whole minutes, defaulting to
   length only. It belongs in Day log with no fake timestamp. Exclude it
   from all sleep summaries, debt, regularity, forecast, planning and
   reminders. Keep manual logging available with no permissions or history.
2. **Reported interval.** For a new entry let Just woke anchor the instant
   the form opened. A remembered end takes one date/time input. Show both
   endpoints before saving. Subtract elapsed minutes with Date, never a
   wall-clock difference. Ask for explicit placement on an old note.
   Preserve the note through errors. Replace it with one typed sleep record
   only after all checks pass.
3. **Existing boundaries.** Delegate to `DayAssigner.isNap`. A span under
   three hours ending at or after 10:00 and before 20:00 local is eligible.
   The merge gap is strictly under 30 minutes. Check adjacent and overlapping
   visible sleep, direct Health awake conflicts, and unfinished bedtimes.
   Use the full sleep editor for exceptions. Never silently turn quick entry
   into a night, displace a detection or manufacture a zero.
4. **Honest result.** A placed nap can affect the forecast and a known
   day's total. Debt skips a missing night, even with a nap. Explicit or
   detected zero nights are known. A nap alone cannot unlock a forecast.
   Leave the nightly average, target, allowance, W setting and thresholds
   unchanged. In EventDetailView describe low alertness **around the event
   time**. The [reproduced example](SCIENTIFIC_AUDIT.md#reproduced-examples)
   crosses back above the threshold later.
5. **Context.** Record an optional meal size relative to usual, caffeine or
   exercise at a time. Make each correctable. A generic Meal skips size.
   Show completed Health workouts only with an explicit opt-in while
   viewing that date. Keep them transient and absent from exports. An
   empty Health result does not disclose permission. Preserve the original
   five-minute sleepiness question, direct Insights path and all frozen
   predictions. Never infer causal effects from the order of events.
6. **Rest later.** Offer a finish time or duration and an optional one-shot
   app alarm. A rest, a timer dismissal and a report of sleep are different
   facts. No required check-out. Offer an optional blank log form after
   rest. No automatic nap alerts, optimal duration claim or bedtime change.
   Clock exposes no documented independent timer-start feed. A deliberately
   composed shortcut can pass one duration to Sleep and Clock. Only Clock
   manages that timer. Do not run both alert mechanisms.
7. **Quick access.** Ship app actions before an extension. Use local unlock
   for the new protected writes, without changing overnight automations.
   A Lock Screen control can open the app. A Live Activity is optional
   during rest only. Keep sensitive information and persistent storage out
   of the extension. Core flows must work with the existing signing setup.

## Problems that need explicit fixes

- `CombinedSleepStore.records` hides read errors. Use `readSources` and
  preserve the note on actual incomplete reads. Recheck current manual
  records, open bedtime, calendar, note ID and erase generation after
  suspension. Serialize with detection. External Health data may change
  after the operation, so promise only a check against visible records.
- `ManualSleepStore.add` currently saves the same main context that holds
  the pending note deletion. Keep normal reconciliation but stage it
  without saving inside the conversion. One synchronous save commits the
  whole change. Roll back on failure. An erase must invalidate even a
  pending request with no note ID. Invalidate stale check-in pairing before
  refreshing Dashboard and reminders.
- Read merged naps for the selected date, including dates older than the
  64-day Dashboard snapshot. Keep untimed notes pinned to the original day
  across travel. Timed records follow the current zone. Cancel stale workout
  tasks on date change, opt-out, exit and erase, including error paths.
- A fixed AlarmKit alert needs a durable ID before scheduling. Reconcile
  after interruption. Keep a recovery handle until external cleanup succeeds.
  Denial is never a silent success. Apple's guidance warns of possible
  silent failure with a hidden or individually locked app. Test on device
  before relying on it. See the [state transitions](TECHNICAL_PLAN.md#start-nap-and-alarm-recovery).
- The stored model requires migration and deletion coverage. Test synthetic
  upgrades now. An authorized install later requires the private backup
  rehearsal, approved branch and data-preserving install steps in AGENTS.md.

## Where to look

| Question | Source |
| --- | --- |
| Which product interactions, copy and alternatives? | [FEATURES.md](FEATURES.md) |
| Which model outputs change, and when? | [SCIENTIFIC_AUDIT.md](SCIENTIFIC_AUDIT.md) and [SCIENCE.md](SCIENCE.md) |
| Which papers, conflicting results and Apple restrictions support this? | [Nap evidence](RESEARCH.md#timing-and-the-limits-of-a-nap-timer), [activities](RESEARCH.md#activities-and-alertness), [competitors](RESEARCH.md#product-comparison) and [Apple APIs](RESEARCH.md#iphone-capabilities) |
| Which services, schema, concurrency and failure cases? | [TECHNICAL_PLAN.md](TECHNICAL_PLAN.md) |
| Which sequence and tests? | [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) |
| Which files and checks predate implementation? | [PROGRESS.md](PROGRESS.md) |

Remaining uncertainty concerns actual recall, individual prediction quality,
physical alarm behavior and whether a separate extension is worth its cost.
None prevents the manual logging work. Record what actually ran, keep
automatic tracking unchanged and distinguish any new proposal from an
approved decision.
