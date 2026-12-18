# Roadmap

## Status and handoff (2026-12-18)

M0 and M1 are on `main`. Work continues on `m2-data-layer`. On December 18
the redesign was installed on the iPhone and opened there. A signed Release
build with the app-use change below followed the same day, with the entries
unchanged. That build has not been opened on the phone yet. The free signing
profile expires on December 24.

**Next step:** the owner compares new nights with memory. M2 still needs
that assessment. The three-process equations
and parameters are unchanged. Answering the morning or evening question
selects another published version of that model (SCIENCE.md section 4).

### App use as a sign of being up (December 18)

Approved by the owner. A detected night can't start before the last time the
app was open that evening. SCIENCE.md section 3.1, "App use", has the rule and
its limits, including why a check in the middle of the night is ignored.

- `NightDetector.night(_:afterAppUse:…)` holds the rule. `AppEnvironment.noteUse`
  records each time the app comes to the front or goes to the background, in a
  new `AppUse` table. Launches that iOS makes in the background are ignored.
- The detection rule version is unchanged, so earlier nights keep their times.
- A private copy of the phone's database opened with the new table added, and
  every stored night was unchanged.
- The accessibility audit failed on the "Lower energy" label in daylight.
  Earlier runs were at night, and the sky follows the clock. Measured contrast
  was 9.7:1, but the guide labels are now brighter and the audit passes. It
  always checks one day sky and one night sky. At 7:30 it still flags "Rested
  peak", which meets 4.5:1 in `PaletteTests`.
- The line under the sun also crossed that label after waking. It now stops
  at the lower guide. The brighter labels are not in the build on the phone.
- Checked on the final code: 125 science tests, 113 app tests and 5 UI tests.
  The other 17 UI tests passed just before the two label changes.
- Still open: whether it helps on real nights.

### Redesign of December 18

Asked for by the owner: sleeker, cosier, more personal, with better motion,
plus a check of the history and spreadsheet export. DESIGN.md describes the
result. No model, parameter, detection rule or stored data changed.

- **Energy** opens on a sky that follows the clock, with the predicted curve
  as a hill under it. Drag along the curve to read any moment. From wind-down
  until waking, an optional Good night button logs bedtime and can be undone.
- **Sleep** opens on last night under the moon at its real phase. Your nights
  can be seen as a timeline, a month or a knitted blanket of up to a year.
- **Sleep history** adds longest and shortest nights, and weekly or monthly
  averages for long ranges. The old one-year view showed 30 nights at a time.
- **Export** now defaults to eight plain columns that Numbers, Excel and
  Google Sheets read as dates and numbers. It previews the rows, and can copy
  them as a table to paste. Include every column gives the former file.
- **Insights** adds the average night by day of the week.
- **Settings** is one screen behind the gear on every tab. Sleep data was
  split into Settings and Sleep log.
- Debug builds accept `-tab sleep` and `-previewHour 14.5` for looking at a
  screen or a time of day in the simulator.

### Nightly history checks

- Simulator checks use invented data. They cover a 1,097-date report,
  editing old entries, sleep interrupted at midnight, estimates,
  unknown nights, naps, zeros, source errors, leap day and both daylight
  saving changes. The first entry in an empty history enables export.
  The native share sheet and Files destination picker opened in the
  simulator. Testing stopped before saving the file. No personal records
  were exported.
- The two UI tests requiring a complete motion week use a fixed
  afternoon for detection in the debug fixture. Before the synthetic
  wake time, the last night correctly remains undecided in live-clock
  tests. The detector itself uses the same rules.
- The final December 18 code passed 122 science tests, 110 app tests and 22
  UI tests, split between the iPhone 17 Pro and iPhone 17e simulators. After
  that, two label positions changed. The app tests and the four UI tests
  that cover them passed again.
- The clipping audit flagged nearly every line on scrolled pages. It enlarges
  the text, the page moves, and it compares old positions with new ones. The
  test now lets the page settle with one pass and requires the next pass to be
  clean. A planted cut-off label was still caught on the second pass.
- Motion was checked on simulator recordings. Not checked: frame rate and
  haptics on the phone, Reduce Motion on a recording, live Health sync,
  opening the CSV in a spreadsheet app, and spoken VoiceOver output.

### Working now

| Area | Implemented and checked locally | Still open |
| --- | --- | --- |
| M0 · App | Native iOS 26 tabs, SwiftData, Swift Charts, iPhone-only target, dark and light layouts, signed installation and launch | Physical-device performance |
| M1 · Calculations | Three-process forecast, debt ledger, event times, regularity, sensitivity report and local diary comparison tool | Personal prediction accuracy, especially after repeated short nights |
| M2 · Tracking | Motion and step logic with invented histories, automatic zeros, corrections, entry persistence, merging, permission fallback, Shortcuts actions and HealthKit read integration | Live sensor history, authorization, Shortcuts execution, HealthKit sync and background delivery |
| M2b · Model choice | Compared 40 three-process scenarios. A restricted SAFTE calculation shows how a dip can emerge during continuous wake | Resolve the model version, phase adjustment and sleep rules before a full comparison |
| M3 · Energy | Interactive predicted curve, actual model events with explanations, rested comparison, Forecast inputs and a seven-day sleep plan with weekday wake preferences | Time ranges only if justified |
| M4 · Sleep | Nightly chart and CSV by wake date, debt contributions, timeline with usual times, any past month, the sleep blanket, day details with add, edit, delete and "I didn't sleep", a recalculated energy curve for past days | HealthKit stages, if a wearable is added |
| M5 · Notifications | Optional local reminders, extra quiet hours, 48-hour schedule, rescheduling and a simulator delivery check | Physical-device delivery, multi-day renewal, Focus and travel |
| M6 · Insights and settings | Daily average, median timing, regularity, optional phone comparison, alertness check-ins and clock-only comparison, nightly debt changes, weekday averages, one Settings screen, four-step setup with the morning or evening question, target and allowance controls, CSV export and delete all, app icon | Live permission checks, VoiceOver on a real iPhone |

### Earlier verification through December 17

- New regressions cover consecutive movement after the longest stretch,
  the first-run provisional deadline, permission changes during a read,
  nap logging and hand corrections. The [interruption sweep](RESEARCH.md#single-interruption-check)
  checked 1,565 positions through both activity and step inputs. A 15-minute
  gap can shorten an eight-hour estimate by 245 minutes. Test these cases
  on real nights before changing any threshold. New diary checks replay
  an under-60-minute rule on the same data for comparison. The automatic
  rule still uses under 15 minutes. An on-disk migration test retained
  old single replays without inventing a second estimate.
- Detection rule 2 (SCIENCE.md section 3.1) runs on the owner's iPhone and
  decided the past week again. Still open: check it on new nights, and
  nights when the phone lies still while its owner is up.
- A leading zero in the forecast history now preserves elapsed wake time.
  [Boundary tests](RESEARCH.md#leading-zero-sleep-nights) check the curve,
  live percentage, check-in and daylight saving transitions. Existing
  check-ins retain their original version.
- All 235 tests passed on the iPhone 17 Pro simulator on 2026-12-17,
  including 97 app tests, 18 UI tests and 120 science tests. None were
  skipped. The package tests also passed in Debug and Release. Reminder tests cover
  travel, stale reads and both appearances, and a silent test notification
  reached the foreground delivery callback.
- Energy, Sleep and Insights were viewed with invented and empty histories.
  Verified the midnight chart label in light and dark appearances. A
  recorded nap hides the live percentage and an open bedtime blocks
  pairing a new check-in with a forecast. The Sleep timeline scales to
  local noon boundaries. Regressions cover half-hour changes, repeated
  hours and a missing midnight that previously dropped later nights
  from the ledger and forecast.
- An on-disk SwiftData test upgraded a database with the prior schema
  and preserved its existing sleep entry and sleep need. Reopening it
  retained both the diary comparison and the new wake preference. UI
  tests cover comparison editing, the first-run planner, following a
  routine, setting a wake time and adding a Saturday exception.
- The optional setup can be canceled without saving. With simulated
  Motion access denied, a manual entry could still be saved. With it
  granted, synthetic history populated Energy. Real prompts, sensors
  and background delivery still require an iPhone.
- The previous database upgraded without losing the sleep entry or
  wake preference. A new check-in kept its original prediction after
  changing the target and reopening the database.
  Simulator checks covered submission, history with and without a
  forecast, and deletion. The five comparisons in the synthetic example
  were independently reproduced. No personal observations were used.
- Day detail edits, the export format and deletion are covered by app and
  UI tests. Changing later nights leaves an earlier day's curve
  unchanged, and today's curve equals Energy's. Deleting everything stays
  deleted when detection reruns on the same week of motion history. The
  share sheet itself was not exercised.
- Text and chart colours are checked against WCAG contrast ratios in both
  appearances. Apple's accessibility audit passes on the main screens for
  tap targets, clipped text, labels and traits. Its contrast check runs
  only on unscrolled screens, because it times out after scrolling. The
  chart audio descriptions are unit tested but haven't been heard.
- Unsigned Debug and Release iPhone builds passed. The Release bundle
  lists only iPhone in `UIDeviceFamily` and declares the refresh identifier.
  The project file is generated from `project.yml`.
- Independent checks covered 10,944 samples, 40 peak times, 120 optional
  event fields and [81 interruption histories](RESEARCH.md#how-timing-errors-reach-the-forecast).
  Debug and Release returned identical sensitivity, interruption and
  variant reports. [Input checks](RESEARCH.md#local-dates-and-input-checks)
  reject malformed histories and impossible dates. Numerical agreement
  does not bound error for an individual person.

### Remaining work in priority order

1. **Collect independent observations when ready.** The optional
   [observation plan](RESEARCH.md#proposed-observation-plan) defines how
   to record missed observations and separate first estimates from replays. Use
   [Alertness check-in](RESEARCH.md#optional-alertness-check-ins) in
   Insights to rate sleepiness before viewing the forecast. Turn on
   Open on Insights for future launches. Changes are compared on the
   same pairs against the fixed clock rhythm. The optional
   [on-device comparison](RESEARCH.md#optional-comparison-on-iphone) in
   Insights measures agreement between diary entries and a fresh replay
   of motion history for recent completed nights. It works independently
   of automatic tracking and requires no confirmations. The
   [local comparison command](RESEARCH.md#local-diary-comparison) can
   separately evaluate saved first-run estimates. Never commit personal
   observations to the public repository.
2. **Check new nights on iPhone.** With Motion & Fitness enabled, review
   the past week in Sleep → Sleep data.
   Measure first-load time and check whether the pedometer callbacks
   complete. Compare several new nights against independent notes. Two or
   three nights are a smoke test. Longer held-out observations are needed
   to estimate personal error. M2 acceptance is still the owner's decision.
3. **Validate schedule personalization.** The planner follows the recent
   median wake or chosen weekday times. Check whether planned windows
   fit actual obligations and whether motion errors shift the median.
   Estimate the error on held-out wake times separately from whether a
   user-chosen goal is helpful. No optimal bedtime has been established.
4. **Compare forecasts.** Check-ins are descriptive. Prespecify a
   sampling plan before making a personal validation claim. Keep the
   current model until the alternative’s
   units, parameters and worked examples are verified. Compare held-out
   predictions with time-stamped alertness observations and a simple
   time-of-day baseline. The owner chooses after seeing the results.
5. **Check reminders on device.** In Insights → Reminders choose Wind down,
   then Save. Compare the listed time with the plan. Change a weekday wake
   time and check that the old prompt disappears. Check an open bedtime,
   a quiet interval, Focus, a time-zone change and a Health update. Leave
   the app closed beyond 48 hours to check whether iOS renews the schedule.
6. **Finish the app.** Listen to the charts and main screens with
   VoiceOver on the iPhone, and accept or change the app icon.

For every future change to a displayed number, record the evidence,
assumptions, test cases, tradeoffs and remaining uncertainty. Commercial
products can inform workflow. A product description cannot validate an
algorithm. During hands-on setup, give the owner one step at a time.

The sections below retain the original milestone scope and acceptance criteria.

## M0 — Skeleton

- `brew install xcodegen`; `git init`; `.gitignore` (Xcode, `*.xcodeproj`,
  `.build`, `DerivedData`).
- `project.yml`: app target `Sleep` (iOS 26, iPhone), local package
  `Packages/SleepScience`, test targets, Swift 6 strict concurrency.
  Bundle identifier and development team are supplied by the user.
- `Info.plist` keys and entitlements declared but unused: HealthKit,
  HealthKit background delivery, `NSHealthShareUsageDescription`,
  `NSHealthUpdateUsageDescription`, background modes.
- Empty three-tab shell with the design system's palette and type.

Done when: `swift test` passes on an empty package, the app builds and
launches in the iPhone 17 Pro simulator showing three tabs.

## M1 — Science package

Implement `docs/SCIENCE.md` sections 2–9 in `Packages/SleepScience`, with
no app code.

- Before coding, verify every `UNVERIFIED` parameter against the primary
  papers. Report to the user which were confirmed, corrected, or could not
  be checked.
- Types: `SleepEpisode`, `SleepDay`, `AlertnessSample`, `EnergyEvent`,
  `DebtLedger`, `Confidence`.
- `AlertnessModel` protocol; `ThreeProcessModel`; `Parameters.swift`;
  `DisplayConventions.swift`.
- Episode merging, day assignment, habitual schedule, debt ledger, event
  detection, percent-of-rested-peak, regularity index.
- All golden tests from SCIENCE.md section 9.
- A small command-line executable target that prints a day's curve as
  CSV for a given sleep history, for eyeballing against the papers' figures.

Done when: all golden tests pass and the user has seen the parameter
verification report.

## M2 — Data layer

- SwiftData models for manual sleep entries and settings.
- `SleepStore` protocol with `HealthKitSleepStore`, `ManualSleepStore`, a
  merging `CombinedSleepStore`, and an in-memory fake with fixture
  histories (regular sleeper, short sleeper, irregular, sparse, empty).
- HealthKit authorisation flow, anchored queries, observer query with
  background delivery.
- Manual tracking: add/edit/delete an entry, and an "I didn't sleep" entry.
- App Intents `Log bedtime` and `Log wake-up` for Shortcuts (optional for
  the user), safe against misfires.
- Each entry records its origin (typed, automation, motion-detected,
  HealthKit) so the UI can show it and the merger can rank it.

### M2 rework — automatic tracking (2026-11-13)

The first M2 build stored a motion *suggestion* for every unlogged night
and asked the user to confirm each one. The owner rejected this: the list
is too long and nothing should need confirming. Rebuild to SCIENCE.md
section 3.1 as revised:

- Replace suggestions with **automatic detection**: a qualifying still
  stretch is logged as a motion-detected night; full motion coverage with
  no stretch sets a detected "no sleep" marker; missing coverage is left
  to gap filling. Remove the pending-suggestion store, its UI list, and the
  "needs review" state.
- Add step history (CMPedometer) as a movement signal. Read Apple's current
  documentation first for its history depth and permission and report it.
- Lower the candidate minimum to 1 h; add the provisional "no sleep"
  timing, one-pass back-fill, the coverage threshold (propose, agree with
  the user, record as a convention) and the optional fall-asleep allowance.
- Hand edits always win and are never overwritten by re-detection.
- Put the detection rule itself in the science package as pure functions
  over plain motion/step records, so it is unit-tested without CoreMotion.
- Tests: each row of the 3.1 outcome table; bridging; steps breaking a
  stretch; provisional marker replaced by a late stretch; back-fill of
  seven nights producing no pending items; a hand edit surviving
  re-detection; denied permission never producing "no sleep".

Done when: all of the above tests pass with the earlier M2 tests; in the
simulator with the fake motion provider, a fresh install shows the past
week resolved with nothing to confirm; manual entries persist across
relaunch; Shortcuts intents still create entries. Real motion and step
history can only be confirmed on a physical iPhone: say so in the report
and list the steps for the user to try over two or three nights.

## M2b — Schedule model evaluation

Science work, like M1: plan mode, verify before coding. Follow SCIENCE.md
section 4.1 exactly.

- Verify SAFTE's equations and parameters against the primary sources and
  report confirmed / corrected / could not check.
- Implement `SAFTEModel` behind `AlertnessModel`; extend the `sleep-curve`
  CLI to print both models side by side.
- Find and read a primary source for the melatonin-onset-to-bedtime
  interval and propose the wind-down / melatonin window.
- Report which zones each model produces on a regular schedule and after
  short sleep. **Stop for the user's choice of model.**
- Then rewrite SCIENCE.md sections 6 and 7 for the chosen model (zones,
  thresholds, percent figure) and update the golden tests.

Done when: the user has chosen a model from the side-by-side report, the
spec matches the choice, and all tests pass. If SAFTE cannot be verified,
v1 stays and DESIGN.md's zone list simply shows fewer zones.

## M3 — Energy (home screen)

Build the Energy screen per `docs/DESIGN.md`, driven by fixtures first,
then live data: energy schedule, zone list, current-zone state, figures,
last-night line, empty and permission-denied states.

Done when: verified in the simulator in dark and light mode with each
fixture history and at the largest Dynamic Type size.

## M4 — Sleep

Timeline, Month, Day detail, entry editor.

Done when: verified with fixtures including a midnight-crossing night, a
nap day, a no-data gap, and a DST change week.

## M5 — Notifications

The simulator milestone uses a silent foreground test notification with
the same iOS adapter and one-shot trigger as regular reminders. It verifies
the delegate callback. Only a Debug simulator fixture exposes this action.
Settings tests use an in-memory notification service and invented nights.
See [local reminders](SCIENCE.md#local-reminders) for timing and limits.

- `NotificationScheduler` schedules the next 48 h of events, removes stale
  requests and keeps matching requests and unrelated notifications intact.
  It respects quiet hours and per-event toggles.
- Background refresh so tomorrow's schedule is set after the night's sleep
  lands in HealthKit.
- Unit tests against a fake notification centre.

Done when: tests pass and a scheduled notification is observed firing in
the simulator. Note for the user: background delivery timing can only be
confirmed on a real device over a few days.

## M6 — Insights, onboarding, settings, polish

Insights screen, "How this is calculated", onboarding, settings, CSV
export, accessibility pass, app icon.

Done when: a fresh install can be walked from onboarding to a populated
Energy screen with permissions denied and with permissions granted.

## Later (not scheduled)

- v2 alertness model for chronic restriction (SCIENCE.md section 4).
- Home Screen and Lock Screen widgets; Live Activity for the next event.
- Evaluate target suggestions only after [independent observations](RESEARCH.md#why-the-nightly-target-stays-user-controlled).
- Caffeine logging, only with a published pharmacokinetic model.
- Apple Watch complication.

## Things only the user can do

- Sign in to Xcode with an Apple ID and choose a development team. A free
  account works for a personal device but the app must be re-installed
  every 7 days; the paid developer programme extends that to a year.
- Trust the developer profile on the iPhone and enable Developer Mode.
- Grant Health and notification permissions on the device.
- Decide the sleep-need setting.
