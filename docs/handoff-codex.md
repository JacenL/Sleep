# Codex handoff · December 18, 2026

Local branch `codex/review` starts at `codex/safte-check` (`5358947`).
No push or merge. Job 1 added the [SAFTE comparisons](RESEARCH.md#two-hour-restriction-and-daytime-sleep).
SAFTE stays on hold. Job 2 (`66b4149`) covers tracking. Job 3 (`a6fdcf0`)
adds seeded tests. Job 4 (`7d822b3`) [checks every parameter](RESEARCH.md#parameter-audit).
All values have primary support. The comment equating the 2004 inertia
rate to 1.51 / ln(10) is wrong. The threshold is explicit in 2004 but
the additional 1995 chapter was unavailable. No parameter edits.
Job 5 [reviews the 2013 candidates](RESEARCH.md#2013-candidates-for-sustained-restriction).
Rajdev stays on hold pending a consistent example and timing specification.
McCauley supplies a full system with a periodic start and graphical targets.
Next reproduce McCauley Figs. 1 and 6 in Verification. Keep the printed
coefficients and report discrepancies, without converting lapses to energy.

## Package fixes in job 2

Both regressions failed before the fixes and passed afterwards.

- Section 3.1 forbids extending either edge with unknown activity. A still
  search window with one unknown minute at each edge previously gained two
  minutes after smoothing. `NightDetector` now trims those edges while
  retaining enclosed gaps. The documented rule, thresholds and version
  are unchanged. See `smoothingCannotExtendSleepIntoUnknownWindowEdges`.
- Section 4 ends low confidence when the next recorded main sleep starts.
  When a 14:00–22:00 fill overlapped a 20:00–04:00 recording, the warning
  lasted until the end of the simulation. `SleepHistory` now finds the
  overlapping episode's onset. The sleep intervals and the model are
  unchanged. See `overlappingMainSleepEndsLowConfidenceAtItsFirstFragment`.

## App/Services findings for Claude

Report only, with line numbers at `5358947`. Reproduced with invented
dates in a temporary host Swift harness using in-memory SwiftData, the
actual ManualSleepStore and SleepStore files, the relevant persistent
types, fake motion provider and NightDetectionService from this revision.
No live HealthKit, device, UI or Shortcuts run. The harness ran the store
calls behind the intents. No App or AppTests files changed.

1. **Travel can delete another date's final night.**
   `ManualSleepStore.swift:78–86,166–172,276–289`. Store two final detections
   of seven hours ending Feb 26 at 09:00 and Feb 27 at 04:00 UTC in 2032.
   Change the injected calendar to UTC+10. Their local ends are Feb 26
   19:00 and Feb 27 14:00. Add typed sleep Feb 27 06:00–13:00 local.
   `stored(onDay:)` counts go from (1, 1) to (0, 1). The evening heuristic
   recalculates both search keys as Feb 27 and clears both detections.
   The 26th was a separate nonoverlapping night.

For the remaining cases use UTC and a fresh store each time. Provide motion
changes on Feb 26, 2032 at 18:00 moving and 21:00 still, then Feb 27 at
05:00 moving. Times below are on the 27th unless specified. An empty read
means an authorized provider returning an empty array without throwing.

2. **A stale edit can restore a rejected night.**
   `ManualSleepStore.swift:101–111,166–172` and
   `MotionHistoryProvider.swift:247–253`. Run at 06:00, hold the detected
   object, then run at 06:05 with empty motion. Edit the held object to a
   12:00–12:30 nap at 13:00. Suppression for Feb 27 is false. Restore the
   original motion and run at 14:00. Both the typed nap and the rejected
   21:00–05:00 detection appear. The detached-object fallback adds the nap
   before remembering the original search key. Section 3.1 requires suppression.
3. **An empty read permanently loses a logged bedtime.**
   `ManualSleepStore.swift:299–307,322–335` and
   `MotionHistoryProvider.swift:215–220,245–253`. Log bedtime Feb 26 at
   22:45. Run at 06:00. The provisional start is 22:45 and the open entry
   has been consumed. An empty read at 06:05 removes the sole copy of
   `loggedBedtime`. Restore motion at 14:00. The final start is 21:00,
   adding 105 minutes before the logged bedtime.
4. **Provisional motion can preempt a paired wake action.**
   `ManualSleepStore.swift:200–212,299–307` and `SleepIntents.swift:29–37`.
   Log the same bedtime. Run at 05:20 and call `logWakeUp` at 06:00.
   It returns `ignoredNoOpenBedtime` and leaves the end at 05:00. The
   automation should outrank motion, and the tap is only 7 h 15 min old.
5. **An empty upgrade pass prevents a later retry.**
   `MotionHistoryProvider.swift:217–227,251–255` and
   `AppEnvironment.swift:105–112`. Finalize at 15:00. With empty motion
   run at 16:00 with `redecide: true`. It returns true while keeping the
   old decision. AppEnvironment would record the new rule as applied.
   Restore history with stillness starting at 22:00 and run a normal pass
   at 17:00. The final start stays 21:00. The service results were run,
   the version write follows from the cited caller.

## Questions for the owner

- Should a provisional motion match keep a logged bedtime available for a
  later Shortcuts wake until the existing 16-hour expiry?
- For an empty motion read during a rule upgrade, should the app retry
  while the window remains available? The current pass marks the upgrade
  complete even when it could not re-evaluate a final night.

## Verification

Job 3 adds 576 deterministic cases across 8 local dates and zones, including
leap day, skipped midnight, one-hour and half-hour DST transitions.
Run `swift test --package-path Packages/SleepScience --filter RandomizedTrackingTests`.
Each test has its own seed and reports the zone, date and trial number.
The motion cases check missing coverage and steps. The merger is compared
with a five-minute occupancy grid and rekeyed after travel. The 14-day
ledger is compared with integer minutes, including the cap and missing days.

Ran `xcodegen` after switching branches. The iPhone Air simulator build
and all 113 tests in `SleepTests` passed (iOS 26.5). No UI tests. The
science suite and build run before each commit. The owner asked for a
separate local commit per job and no app edits.
