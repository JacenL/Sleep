# Roadmap

## Status and handoff (2026-12-24)

**Where things stand.** `main` and `m2-data-layer` hold the same code, the working
app: automatic tracking, the Today, Nights and Patterns screens, reminders, export
and settings. New work goes on `m2-data-layer`, and `main` moves only with the
owner's yes.

**Redesigned on December 24, not on the iPhone yet.** The owner asked for a
complete overhaul of the interface that keeps every feature. Every screen, the
shared components and the app icon are new: recorded sleep is drawn as knitting and
the predicted day as yarn. [DESIGN.md](DESIGN.md) is rewritten and is the source of
truth. No calculation, stored model or permission changed.

- Energy, Sleep and Insights are now **Today**, **Nights** and **Patterns**. Notes
  below from before that day use the old names, and so do the code and `-tab`.
- New files: `DesignSystem/YarnDay.swift` and `Features/Today/QuickRow.swift`.
  `Sky.swift` and `EnergyCurve.swift` are gone, and the `…Card` files are `…Block`.
- Today no longer prints the predicted peak as a percentage. Dragging the ball to the
  peak shows it. The owner has been told and may want it back.
- `MoonPhase.swift` in the science package, its tests and its paragraph in
  SCIENCE.md have no user now. Remove them if the owner agrees.
- Checked: 213 science, 220 app and 36 of 37 UI tests passed in one full run. The
  other, the check-in schedule test, looked for a row without scrolling to it. It is
  fixed and passed 8 times in a row on three simulators. Every screen was looked at on
  an iPhone 17 simulator in light or dark, the tabs in both, with and without data.
  Large text was looked at on Today and Nights only, and motion on recordings. **Not checked:** a real iPhone,
  VoiceOver by hand, Reduce Motion by eye, and iOS 26.0, where the quick row can't be
  hidden on pages under a tab.

**A second round on the look, December 24, not on the iPhone yet.** The owner liked the
redesign, said it was "not completely there", and asked for a cozy feel.

- Wool, yarn and needles have light and shade (`Wool.swift`). Pages stay flat.
- A cat on Today shows the predicted level as a posture (`Cat.swift`, `TodayCat.swift`).
  Four coats, or none, in Settings. It reads `DisplayConventions.catRest`.
- Sleep plan opens with a trial night held between two needles (`TonightTrial.swift`,
  `EnergyForecaster.forecast(trying:)`). No new equation, and nothing is saved.
- Hold and slide reads along the blanket and the Patterns bars (`HoldAndSlide`).
- Last night's band is knitted by two needles, slowly and with taps the first time.
- Left out on purpose: Metal shaders, because every agent's build would need Xcode's
  Metal toolchain, and zoom transitions, which lose their source view after a swipe
  back on iOS 26.
- Checked: all 218 science, 220 app and 40 UI tests passed in one full run on the
  final code. By eye: Today at four times of day with all four coats, the empty
  state, the plan in light, dark and very large text, and recordings of the ball and
  the blanket slide. **Not checked:** a real iPhone, so not the purr, the taps or
  battery use. The cat costs about 3% of a processor core in the simulator while it is
  on screen.

**New on December 22, and on the iPhone.** Naps logged by length, Day log,
Start a nap with an optional wake alarm, and the Repeated short nights card in
Insights. [PROGRESS.md](PROGRESS.md) says what exists, how it was checked, what
wasn't and why.

**On the iPhone.** `7bb0504` was installed on December 22, over the top of
`c47dd32`, with the whole accuracy run and the check-ins in it. No stored model
changed, so no private copy was needed first. The database was copied before and
after: 11 sleep entries and 60 app-use rows, byte for byte the same start and end
times, with the backups in `private-sleep/phone/pre-checkins-1222` and
`post-checkins-1222`.

Two things to know about that build. Check-ins switch themselves on at first
launch, three a day, but nothing is sent until iOS allows notifications, which
the "Allow notifications" button in Settings, Reminders asks for. The owner said
on December 22 that this is now allowed. It has not been checked on the phone, and
no prompt has been seen to arrive there. And the sleep debt now reads well over
twice what it did, because time asleep is estimated from time in bed and a gap
between recorded nights is filled from the usual night
([SCIENCE.md 3.2](SCIENCE.md#32-estimated-time-asleep-2026-12-22) and
[3.3](SCIENCE.md#33-a-night-nobody-knows-2026-12-22)); they chose both.

**`main` is level with `m2-data-layer`** as of December 24. The owner asked for
that push on December 22, one failing accessibility audit held it back, and on
December 24, with the audit fixed, they asked for git to be brought up to date.
[PROGRESS.md](PROGRESS.md), "Closed: the accessibility audit that failed", has the
cause.

**Fixed on December 23, not on the iPhone yet.** The December 22 build adds a
night's debt at midnight for a night still to come, counts a filled night
differently in the forecast and the debt, and saves check-in predictions that
leave the estimates out. [PROGRESS.md](PROGRESS.md), "Fixes to the accuracy run",
lists them. Install soon, with the owner's yes: ratings collected on the old
build can't be compared with later ones.

**What comes next.** Let the check-ins accumulate, then read them: nothing else
can settle [SCIENCE.md 4.4](SCIENCE.md#44-which-body-clock-is-theirs-open-2026-12-22),
the largest open question. Before the ratings can be read, the comparison has to
be built: `AlertnessComparison` scores ratings against one curve, and 4.4 needs
them scored against both candidates over the same times.

After that, the detection half of findings 4 and 5 in the audit, which needs a
fresh motion export. iOS keeps about seven days, so the nights of December 19
and 20 stop being readable around December 26. An export needs a temporary build
on the owner's phone, so it needs their yes.

The free signing was renewed that day and lasts until about 5:20 PM Eastern on
**December 29**. If it runs out, the app stops opening until it is installed again.
The data stays, and nights from the last seven days are filled in from the
phone's own motion history. To renew it: CLAUDE.md, "On the owner's iPhone".

**The rule changed on December 22.** "Published science only" is replaced by
**accuracy first**: the most accurate number available for the owner — their own
data, then a published model, then a best estimate from study results — left out
only where it would be a random guess, and always labelled with its range.
[SCIENCE.md section 1.1](SCIENCE.md#11-how-a-number-is-chosen-accuracy-first)
is the method; "M7 — Accuracy first" below is the backlog it creates, in order.
CLAUDE.md, DESIGN.md and FEATURES.md were brought into line the same day.

**Alongside that,** M7 item 1, which starts with the nights themselves. Copy the
phone's database, compare the detected start and end with what the owner
remembers, and write the result in `private-sleep/analysis/NOTES.md`. The first
night that can benefit from the app-use rule ends on December 19. Ask for their
times before they look at the app, add them to
`private-sleep/analysis/nights.txt` and run `check.sh` there. Those nights are
both the acceptance test for M2 and the measuring stick for every later change
to detection, so collect them before changing the rule.

**Codex's last job is finished.** The McCauley check, its job 6, was completed
here on December 22 ([results](RESEARCH.md#mccauley-results)). `sleep-codex` still
holds uncommitted first drafts of that and of the nap work. Newer versions of
both are here, so don't merge them.

**Waiting on the owner.** Don't act on these without an answer.

- Two past nights start too early, because the phone lay still beside a
  laptop. Only the owner can correct them, in the app. NOTES.md says which.
- Accepting M2. Three good nights in a row, each within about 30 minutes,
  was suggested as the bar. They have not agreed to it.
- A small Mac helper that would tell the phone when the Mac was last used,
  through iCloud. It would break the rule that everything stays on the phone.
  It was offered and not answered, so it is not built.
- Which alertness model to use in the long run (M2b below).

### What changed on December 18

- **App use counts as being up.** A detected night can't start before the last
  time the app was open that evening. The rule, its limits and why a check in
  the middle of the night is ignored are in SCIENCE.md section 3.1, "App use".
  `NightDetector.night(_:afterAppUse:…)` holds it, and `AppEnvironment.noteUse`
  records the times in the `AppUse` table. The detection rule version did not
  change, so earlier nights keep their times. Whether it helps on real nights
  is still open.
- **Short entries and mistaken taps can't cost a night.** The owner approved both
  rules (SCIENCE.md section 3.1, "Short entries" and "Wake-up taps"). Typed sleep
  under 3 hours replaces a detected night only where the two overlap, and logged
  taps that short never do. "I'm awake" works after motion has used the bedtime.
  `NightDetector.isShortEntry` and `replaces`, and
  `ManualSleepStore.bedtimeAwaitingWake` hold them.
- **Nights, corrections and bedtimes survive between passes.** Travel no longer
  deletes a second night, a rejected night stays rejected, and an empty motion
  read changes nothing and is tried again. `DetectionStorageTests` covers them.
- **Detection can't reach into unknown time** at either end, and the low-confidence
  warning ends at the next recorded night. Both were already the written rules.
- **Health allowed later** is read from the start again, so earlier nights are not
  missed. Tested with a scripted Health only.
- **Redesign** of Energy, Sleep, Insights and Settings, with a new app icon.
  DESIGN.md describes the result.
- **Model research.** SAFTE and Rajdev stay on hold, and every parameter in use
  was checked against its primary source (RESEARCH.md). No number changed.
- **Export** defaults to eight plain spreadsheet columns, with a preview and
  a copy to paste. Include every column gives the full file.

### Working now

| Area | Built and checked | Still open |
| --- | --- | --- |
| M0 · App | Native iOS 26 tabs, SwiftData, Swift Charts, iPhone only, dark and light, signed installs | Speed and smoothness on the phone |
| M1 · Calculations | Three-process forecast, debt ledger, event times, regularity, sensitivity report, diary comparison | Accuracy for one person, especially after repeated short nights |
| M2 · Tracking | Automatic nights from motion, steps and app use, running on the owner's iPhone. Automatic zeros, corrections, merging, denied access, Shortcuts actions, reading Health | Accuracy on new nights, running the Shortcuts actions on a phone, live Health data and its background delivery. Writing hand entries to Health is allowed but not built |
| M2b · Model choice | 40 three-process scenarios compared. The morning or evening question selects a published variant. SAFTE and the unified model of performance are implemented and reproduced, and feed nothing on screen. McCauley 2013 is reproduced and used only for repeated short nights | A full comparison and the owner's choice |
| M3 · Energy | Predicted curve to drag along, the model's own events with explanations, rested comparison, forecast inputs, a seven-day sleep plan | Time ranges, only if justified |
| M4 · Sleep | Last night, timeline, month, blanket, history up to any range, export, debt contributions, day details with editing and past curves | Health stages, if a wearable is added |
| Naps and Day log | Naps by length or time, activities, planned rest with a wake alarm, optional workouts, three shortcuts | All of it on the phone: the alarm, Siri, a real workout |
| M5 · Notifications | Optional local reminders, quiet hours, a 48-hour schedule, delivery in the simulator | Delivery on the phone, renewal over several days, Focus and travel |
| M6 · Insights and settings | Averages, timing, regularity, weekday averages, alertness check-ins, phone comparison, one Settings screen, four-step setup, delete all, app icon | VoiceOver heard on a phone, the Shortcuts guide |

### How it was checked

- The combined code passes 149 science tests, 209 app tests and 33 UI tests.
  Real data is never used in a test.
- Random sleep logs and detections are played with fixed seeds, over travel and
  clock changes (`SleepLogStressTests`, `RandomizedTrackingTests`).
  `TEST_RUNNER_STRESS_SEEDS=40` before `xcodebuild` runs more of the first kind.
- The private night check gives the same times on the owner's real nights with
  and without the two package fixes.
- The published equations were checked against an independent calculation, and
  every command in RESEARCH.md was rerun on December 18 with the same results.
- Database upgrades are tested on disk, and were tried on a private copy of
  the phone's database before the new table was installed. No entry changed.
- The main screens were viewed with invented data and empty, in light and dark.
  Text and chart colours are checked against WCAG contrast (`PaletteTests`).
- Daylight saving, midnight, skipped midnights, leap days and travel have
  regression tests.

**Not checked:** frame rate and haptics on the phone, Reduce Motion on a
recording, live Health sync, opening the export in a spreadsheet app, spoken
VoiceOver, and reminders on the phone.

### Things that have caught us out

- **The accessibility audit depends on the sky,** which follows the clock. It
  now always checks one day sky and one night sky. At 7:30 it still flags
  "Rested peak", which meets 4.5:1 in `PaletteTests`.
- **The contrast audit on the iPhone 17 Pro Max** flags text that is clearly above
  4.5:1, and did before the redesign. Run `testAccessibilityAudit` on another size.
- **A simulator can be set to dark.** Until December 22 that turned the light
  audits dark. `-previewDark NO` now forces light, whatever the setting.
- **A lazy grid guesses its height.** When weeks differed, the month calendar drew
  its last week over the caption, but only when the app opened on that view.
- **A short evening entry is that date's latest wake time,** so Energy counts the day
  from it until midnight. That follows from rule 6 and is not a new fault.
- **The clipping audit** enlarges text, the page moves, and it then compares
  old positions with new ones. The test lets the page settle with one pass and
  requires the next to be clean. A label that is really cut off is still caught.
- **Contrast audits time out** on scrolled pages, so they run on the top of
  each screen only.
- **A complete motion week** in the simulator needs `-completedMotionWeek YES`.
  With the live clock, last night is correctly undecided until the invented
  wake-up.
- **iOS starts the app in the background** for reminders and Health. Anything
  that means "the owner is using the app" must go through
  `AppEnvironment.noteUse`, which ignores those launches.

### Remaining work in priority order

These are the checks that finish M2 and feed every accuracy change; the
features they judge are "M7 — Accuracy first" below.

1. **Check new nights on the iPhone.** Compare several with independent notes
   and note the first-load time. Two or three nights are a smoke test. Longer
   held-out observations are needed to estimate personal error. Don't tune the
   rule on the nights used to judge it. M2 acceptance is the owner's decision.
2. **Collect independent observations when ready.** The optional
   [observation plan](RESEARCH.md#proposed-observation-plan) says how to record
   missed observations and keep first estimates apart from replays. Rate
   sleepiness with the [alertness check-in](RESEARCH.md#optional-alertness-check-ins)
   before looking at the forecast. The
   [comparison on iPhone](RESEARCH.md#optional-comparison-on-iphone) and the
   [local command](RESEARCH.md#local-diary-comparison) measure agreement with
   a diary. Never commit personal observations.
3. **Validate the sleep plan.** Check whether planned windows fit real
   obligations and whether motion errors shift the median wake. No optimal
   bedtime has been established.
4. **Compare forecasts.** Check-ins are descriptive. Write down a sampling plan
   before making any personal claim. A replacement model still needs its units,
   parameters and worked examples verified before it takes over the curve;
   under accuracy first, a component or an estimate may be added to v1 before
   that happens, labelled, while v1 remains the model behind the scale.
   Compare held-out predictions with ratings and a simple time-of-day baseline.
   The owner chooses after seeing the results.
5. **Check reminders on the phone.** In Settings → Reminders choose Wind down,
   then Save. Compare the listed time with the plan. Change a weekday wake time
   and check that the old prompt goes. Check an open bedtime, quiet hours,
   Focus, a time-zone change and a Health update. Leave the app closed beyond
   48 hours to see whether iOS renews the schedule.
6. **Finish the app.** Listen to the charts and main screens with VoiceOver on
   the phone. Ask whether the new icon is accepted.

For every future change to a displayed number, record the evidence,
assumptions, test cases, tradeoffs and remaining uncertainty. Commercial
products can inform workflow. A product description cannot validate an
algorithm.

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

## M7 — Accuracy first

The owner's rule of 2026-12-22, approved as a plan that day: every feature uses
whatever is most accurate **for them** — their own data, then a published model,
then a best estimate from study results — and is left out only where a number
would be a random guess. The method, the labelling duty and the register of
estimates are [SCIENCE.md section 1.1](SCIENCE.md#11-how-a-number-is-chosen-accuracy-first).
This milestone is the backlog that rule creates. Work it in order: each item is
a step that can ship on its own, with tests and the build passing.

Their words: features "should be science backed, but accuracy is most
important… implemented to the best of current ability", and "waning accuracy
due to a science focus" is the fault to fix.

| # | Item | What it changes | How it is judged |
| --- | --- | --- | --- |
| 1 | **Falling asleep, not lying down** | The largest known error: two laptop evenings started the night about 1 h 40 min and over 2 h 40 min early. More signals, learning from their corrections, and an estimate of time asleep rather than time in bed (SCIENCE.md 3.1) | Error on the held-out nights in `private-sleep/analysis/`. Keep only if it drops |
| 2 | **Doubtful nights, not zeros** | Where the phone's evidence is weak, a likely night marked uncertain instead of "no sleep detected" | Same nights; count false zeros separately |
| 3 | **The shape of the day** | Grogginess after waking, morning peak, afternoon dip, evening rise (SCIENCE.md 4.1). Wanted from the start, held back for want of one complete model | Studies behind each zone's size and timing. Check-ins once they exist |
| 4 | **Repeated short nights keep biting** | v1 levels off after about five; McCauley 2013 is already reproduced beside it (SCIENCE.md 4.2) | Agreement with McCauley's published figures; no new claim about the owner |
| 5 | **Caffeine, meals, exercise** | A logged item changes the curve by size and time, and the explanation for that time names it and its range | The derivation in SCIENCE.md. Check-ins before and after, once collected |
| 6 | **Naps** | Lift and grogginess after a nap; a likely time for a length-only nap so it can count; a suggested window | As (3) and (5). A placed nap must never silently become a measurement |
| 7 | **Sleep need** | Estimated from their own longer, unconstrained nights instead of a fixed 8 h, suggested for them to accept | Their own nights; the owner still has the final say (SCIENCE.md 2) |
| 8 | **Sleep debt** | Weight recent nights more; one long night stops counting as full repayment (SCIENCE.md 5) | Banks 2010 and Depner 2019 on incomplete recovery |
| 9 | **Body clock** | Combine their usual times with the morning/evening answer; follow schedule changes and travel sooner | Ingre 2014's phases; their own mid-sleep history |
| 10 | **The evening** | A personal wind-down window, a suggested bedtime, a caffeine cut-off | The studies behind each, with ranges; never a hormone claim |
| 11 | **Learning from check-ins** | Ratings gradually adjust the curve's height, timing and dip | Held-out ratings against both unchanged v1 and a clock-only baseline |

**Progress, December 22.** Items 3 and 4 moved. The unified model of
performance (Ramakrishnan 2016) is implemented and reproduced, which covers the
fortnight of short nights with published parameters and gives a published
caffeine term for item 5 (SCIENCE.md 4.3). SAFTE is implemented too, no longer
held back by its three unsettled rules, which are now labelled estimates in the
register (SCIENCE.md 4.1.1); its equations give the morning peak, afternoon dip
and evening peak item 3 wants, reproduced by a second implementation. Neither
model feeds a number on screen. What they showed: no single model does
everything — SAFTE has the shape of the day and settles within three days of
restriction, while McCauley and the unified model keep worsening for a
fortnight but produce no dip. **That trade is the owner's to make**, and it is
now a choice between working models rather than a research question.

**The audit of December 22** went through every number the app produces and
ranked what is wrong by what it is worth:
[RESEARCH.md, "Accuracy audit"](RESEARCH.md#accuracy-audit--december-22-2026).
It reordered this list. Two defects are built and, since the owner chose them
that evening, **switched on**: time asleep estimated from time in bed (item 1,
[SCIENCE.md 3.2](SCIENCE.md#32-estimated-time-asleep-2026-12-22)) and a gap
between recorded nights filled from their usual night rather than their target
(item 2, [3.3](SCIENCE.md#33-a-night-nobody-knows-2026-12-22)). Both are
labelled on screen and in "How this is calculated", and `SleepEstimates.off`
is still the default everywhere else, so the research tools and McCauley's
model reproduce published behaviour unchanged.

The largest single finding is in item 9, not item 1: the rated
morning-or-evening question overrides the recorded sleep timing, and on a real
history those two routes put the daily peak 4 h 30 min apart
([SCIENCE.md 4.4](SCIENCE.md#44-which-body-clock-is-theirs-open-2026-12-22)).
Nothing already in the app can settle it, which promoted **item 11**: the
owner agreed to check-ins that evening, and they are built and on
([7.1](SCIENCE.md#71-check-in-prompts-asking-where-the-answer-matters)). The
prompts are placed where the two candidate curves disagree most, so the
ratings are worth the asking. Once a fortnight of them exists, item 9 can be
decided on the owner's own evidence rather than on a group average.

**Still left out**, because they would lower accuracy: sleep stages scored by
this app, and alarms timed to sleep cycles. A phone on a nightstand cannot see
either.

**Standing method for every item.** Keep best estimates in `Estimates.swift`,
apart from published values, each switchable and registered in SCIENCE.md 1.1.
Update SCIENCE.md before the code. Judge a tracking change on the owner's own
nights, never tuning on the nights that judge it. Where their data cannot judge
a change yet, say so plainly rather than implying it fits them. Ask before
anything that changes what a number on screen means, or that would send their
data off the phone.

**Needs the owner.** Three of the plan's questions are unanswered: whether a
small Mac helper may tell the app when the Mac was last used (it would fix
laptop evenings but take data off the phone — the audit raised its value, since
the Mac's power log is currently the only thing that can contradict a detected
night), whether logged activities should move the main energy number or sit
beside it, and whether the app may set their sleep need itself or only suggest
it. The check-in question was answered yes on December 22.

If check-in prompts don't arrive, look first at Settings, Reminders in the app,
which says whether iOS allows notifications. Note that the in-app section
is called Reminders, which is easily confused with Apple's own Reminders app
and its privacy screen; this app uses notifications only and never EventKit.

## Later (not scheduled)

- Home Screen and Lock Screen widgets; Live Activity for the next event.
- Apple Watch complication.

## Things only the user can do

- Sign in to Xcode with an Apple ID and choose a development team. A free
  account works for a personal device but the app must be re-installed
  every 7 days; the paid developer programme extends that to a year.
- Trust the developer profile on the iPhone and enable Developer Mode.
- Grant Health and notification permissions on the device.
- Decide the sleep-need setting.
