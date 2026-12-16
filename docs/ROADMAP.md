# Roadmap

Build in this order. Each milestone ends with something that runs and is
verified. Do not start a milestone until the previous one meets its
definition of done.

## Status and handoff (2026-12-15)

**Where things are.** M0 and M1 are on `main`. M2, including its automatic
tracking rework, is on branch `m2-data-layer`, pushed to `origin` but not
merged. M2 is **not accepted**: it has never run on a real iPhone. M2b has
not been started.

**Done on 2026-12-15:**

- Detection rule: only still blocks over 30 min are joined (SCIENCE.md 3.1).
- Step-history callback marked `@Sendable`. It would have trapped on
  CoreMotion's background queue. Confirmed in the compiled code only: the
  simulator's pedometer never calls back.
- Refusing the motion prompt no longer hides existing entries.
- Edits made while detection re-runs are kept and not duplicated.
- A stretch ending before midnight is stored once, against the right night.
- The motion permission text no longer mentions confirming.

**Verified:** science, app and UI tests pass; unsigned device build
succeeds; data screen checked in the simulator with invented motion.

**Next: the owner's iPhone check.** Install from Xcode, open the app, allow
Motion & Fitness, open Sleep > Sleep data. Check that it does not crash and
compare the past week with real bedtimes and wake-ups. Then repeat for two
or three nights. Do not start M2b until the owner accepts M2.

**Watch for on the device:** first-load time, since step history is one
query per 5 min (about 240 per night, seven nights on first run), and the
rule's weak spots listed in SCIENCE.md 3.1. Never commit real sleep data.

**Working with the owner:** give only the current step and wait for the
result; do not lay out later steps.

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

- `NotificationScheduler`: schedules the next 48 h of events, replaces all
  pending requests on any data or settings change, respects quiet hours and
  per-event toggles.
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
- Suggested sleep need from unconstrained days.
- Caffeine logging, only with a published pharmacokinetic model.
- Apple Watch complication.

## Things only the user can do

- Sign in to Xcode with an Apple ID and choose a development team. A free
  account works for a personal device but the app must be re-installed
  every 7 days; the paid developer programme extends that to a year.
- Trust the developer profile on the iPhone and enable Developer Mode.
- Grant Health and notification permissions on the device.
- Decide the sleep-need setting.
