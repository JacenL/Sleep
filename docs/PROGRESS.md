# Naps, Day log, planned rest and repeated short nights: status

Updated December 25, 2026 · on `main` · all of this is on the iPhone except
[Logging](#logging-december-25-codex)

For the current handoff and the next step, start from "Status and handoff" in
[ROADMAP.md](ROADMAP.md). This page is the detail behind it. [Plan](IMPLEMENTATION_PLAN.md) · [features](FEATURES.md) ·
[engineering](TECHNICAL_PLAN.md) · [design as built](DESIGN.md#naps-and-day-log)

## Phases

| Phase | State |
| --- | --- |
| 0 Baseline | Done. Codex's draft moved here, 131 science and 158 app tests passing before any change. |
| 1 Journal and store safety | Done |
| 2 Nap and date flows | Done |
| 3 Activities, data controls, check-in access | Done |
| 4 Optional workouts | Built and tested against a stand-in. Never tried with a real workout. |
| 5 Planned rest | Done |
| 6 Wake alarm | Built. Rings in the simulator. **Experimental until tried on the iPhone.** |
| 7 Extension or Live Activity | Three controls built on December 25. No Live Activity. |

## What exists

- `DayJournal.swift`: the note and activity record, the nap form's state, and
  `saveNap`, `logEvent` and `deleteNote`. `changeJournal` is the only way in: one
  save, rolled back whole, refused during deletion.
- `RestSession.swift`: the one stored rest and `RestKeeper`, which starts, ends
  and reconciles it. `RestAlarm.swift`: AlarmKit behind `AlarmSource`.
- `DayLogModel`, `DayLog`, `NapEditor`, `RestEditor` in `Features/Today`. Since
  December 24 `QuickRow` there holds the Nap, Log and Day log buttons and the receipts.
- `WorkoutLog.swift`: opt-in, held in memory while Day log is open.
- `DayIntents.swift`: Log activity, Log caffeine, Start a nap, End nap. `QuickEntry.swift`
  and the `Controls` folder: the three controls, each of which opens a form.
- Tests: `DayJournalTests`, `JournalSafetyTests`, `RestSessionTests`,
  `JournalUITests`, and `testJournalAccessibilityAudit`.

Two faults in the draft were confirmed by tests before they were fixed: a nap
being checked could still be saved after Delete all, and a failed sleep read
counted as a clear afternoon.

## Repeated short nights (Codex's McCauley check)

Codex stopped on December 18 with a script and no conclusion. Finished on December 22:

- The published figures are reproduced. The small gap left with the printed
  parameters is their rounding, confirmed on 48 readings not used to find it.
  [Results](RESEARCH.md#mccauley-results).
- The model doesn't replace the energy curve, for the reasons given there.
- It has one use, a block in Patterns that says how much short nights are
  predicted to add up beside eight hours a night
  ([SCIENCE.md section 4.2](SCIENCE.md#42-repeated-short-nights-mccauley-2013)).
  The energy curve, debt, events and reminders are unchanged.
- Code: `McCauleyModel`, `ShortNightTrend`, `sleep-curve --lapses` and
  `check_mccauley.py` in the package, `ShortNightBlock` in the app.

## Accuracy run and check-ins (December 22 evening, Claude)

- `Estimates.swift`: `SleepEstimates`, with `off` and `live`. `live` estimates
  time asleep at 85.7% of time in bed and fills a gap between recorded nights
  from the usual night; the app passes it, everything else keeps `off`.
  Derivations and ranges: SCIENCE.md 3.2 and 3.3, with rows in the register.
- `SAFTEModel.swift`, `UnifiedPerformance.swift`: both models implemented and
  reproduced by independent Python (`Verification/check_safte_model.py`, 48
  checks; `check_ump.py`). Neither feeds a number on screen.
- `CheckInPlan.swift`: prompt times placed where the two candidate body clocks
  disagree most (SCIENCE.md 7.1). `CheckInRoute.swift` opens the rating form
  when a prompt is tapped. `ReminderPreferences.checkInsPerDay` switches them
  on, three a day from the first launch of this version.
- `allowNotifications()`: a preference written for someone never passes through
  `save`, which is the only thing that asks iOS, so the Reminders screen now
  says when iOS has not been asked and offers the tap that asks it.
- Tests: `SleepEstimatesTests`, `UnknownNightFillTests`, `CheckInPlanTests`,
  `SAFTEModelTests`, `UnifiedPerformanceTests`, `CheckInSchedulingTests`,
  `CheckInRouteTests`, `AllowNotificationsTests`, and a UI test for the
  check-in switch.

Three faults were found by the tests and the fixtures rather than by reading:
the sparse fixture filled nine of fourteen days from five recorded nights, the
night card went on comparing time in bed with a target that means sleep, and
preferences stored before check-ins existed would have failed to decode and
silently switched off someone's reminders.

## Fixes to the accuracy run (December 23)

Checking the app's wording against its code found faults in the December 22 build:

- Debt was also added for days after the last recorded night, so a night's worth
  appeared at midnight. It now waits until a later night is recorded.
- A filled night was longer than a recorded one in the energy model, which was
  given time in bed. In the debt it was shorter, because the fall-asleep
  allowance was charged twice, and that day's naps were left out.
- A check-in saved a prediction made without the estimates, so not the curve on
  screen. New ratings are `tpm-v1.2`. Ratings from the December 22 build are
  `tpm-v1.1` and are never compared with them.
- Month's rings and the week's bars compared time in bed with a target that means
  sleep. Both now use estimated time asleep. The figures shown stay as recorded.
- Energy, Sleep, Day log, Settings and How this is calculated described the
  rules from before the estimates.

SCIENCE.md 3.3 has the detail. Four new tests fail on the December 22 code.

## Nights, check-ins and controls (December 25, Codex)

- **Nights that vanished.** Single steps reported by a phone that never moved cut the
  night into pieces too short to count. `NightDetector.walkingIntervals` ignores exactly
  one step in a full, still five-minute slice. Two steps, a partial slice or any movement
  still count. The owner approved it. SCIENCE.md 3.1 has the rule.
- **Two predictions with each rating.** `AlertnessCheck.midpointPrediction` is saved with
  the rating and never worked out later. `AlertnessComparison` scores both on the same
  pairs. Without a morning or evening answer, or five recorded nights, it stays empty.
- **Day log.** `caffeineMG` on `JournalRecord`, four context notes, and a Log caffeine
  shortcut that needs the phone unlocked.
- **`SleepControls`.** `QuickEntry` keeps which form a control asked for until the app is
  ready, then `RootView` opens it. It waits for setup, a check-in or a quick-row form to close.
- Installed on the iPhone as `7948f1b`.

## Logging (December 25, Codex)

Not on the iPhone yet.

- `DurationChoice.swift`: hours and minutes wheels in a sheet, for a nap, a rest, the
  nightly target and the time to fall asleep. Nothing changes until Done. Settings and
  setup share it through `SleepDurationSettings`.
- `Journal.Receipt` keeps the activity's kind and time, so the receipt can offer Edit.
  Choosing Edit closes the receipt, and Undo goes with it.
- Day log's + menu lists activities by name. `ChosenTimePicker` has a button that accepts
  the suggested time, and still saves nothing until a time is chosen.
- Forecast inputs has "What changes predicted energy?". Sleep log shows both dates when
  sleep crosses midnight. The sleep form has Just woke up.

## Closed: the accessibility audit that failed (fixed 2026-12-24)

`DataLayerUITests/testAccessibilityAudit` reported failing contrast on a weekday
label in the nights **Timeline**, although its colours measure well over 4.5:1.

- **Cause.** The day number under the label was set so tight that its top edge fell
  inside the label's own box. The audit reads the colours inside that box, so it
  compared the grey label with the black number. Whether it reported a row depended
  on the shape of the digits. A 3 pt gap between the two cleared it, with no colour
  changed.
- **The test depended on leftover state.** It audited whichever nights view that
  simulator last had. It now checks Timeline and Month every time.

## Decisions that differ from the plan

- **An unreadable day-log row** is exported as `unreadable` instead of stopping
  the export. One bad row must not lock someone out of their own data. Day log
  shows it with a way to remove it.
- **Health never connected** counts as no records, not as a failed read.
  Otherwise nobody without Health could place a nap.
- **The alarm uses the rest's own id**, so there is no second id to lose.
- **If saving fails after iOS has set the alarm**, the alarm is kept, not
  cancelled. The next check finds it by its id. The person asked for it.
- **A finished rest is removed 12 hours after it ends** if nobody answered. The
  plan kept it until the next start. It never counted as sleep.
- **Delete all with an alarm that won't stop** deletes everything else, keeps
  that one row and says so. Without the row nobody could stop the alarm.
- **No Live Activity, and at first no controls.** Codex added the controls on December 25.
  The reason against them was: the three shortcuts can already be
  put on the Lock Screen, Control Center or Action button. A second target needs
  its own signing on the free account for little gain. Reconsider after some use.
- **Start a nap** sits behind the Nap button, which adds one tap to logging one.
- **No separate comparison around a check-in.** The plan called it optional. Day
  log already lists what came before and after a rating, in order.

## Known limits

- iOS doesn't tell an app about timers set in Clock. The Start a nap shortcut
  answers true only for a new rest, so a shortcut can start a Clock timer then.
- A nap with no time changes no number. That is deliberate.
- Meals and caffeine are always entered by hand. Only workouts can appear by
  themselves, and only if another app or a watch writes them to Health.
- The first Health read after a new install can take many seconds in the
  simulator. The quick row no longer waits for it.

## Checks

Xcode 26.6, iOS 26.5 simulators (iPhone 17 Pro Max and iPhone 17e), December 21 and 22.

- On the final code, December 22: 149 science tests, 209 app unit tests and the
  whole UI suite of 33, accessibility audits included.
- After the evening's accuracy run: **208 science tests and 216 app unit
  tests**, with the reminder and debt UI tests run individually. Screens looked
  at in the simulator with detected nights, HealthKit nights and no data.
- After the December 25 work: 221 science, 224 app and 44 UI tests, the accessibility audits
  included. Two UI tests needed to scroll on the iPhone 17e first ([ROADMAP.md](ROADMAP.md)).
  Looked at: the Log menu, a receipt, Day log, the wheels, Settings, Forecast inputs, the
  caffeine and rest forms and Check-in history. Between them light, dark, empty, filled
  and large text. The controls themselves were not tried, on a phone or in the simulator.
- After the redesign and its second round, December 24: 218 science, 220 app and 40
  UI tests in one full run. [ROADMAP.md](ROADMAP.md) says what was looked at.
- Installed on the owner's iPhone on December 22 (`7bb0504`). The database was
  copied before, after, and after the first launch: 11 sleep entries with
  identical start and end times each time.
- `-previewDark NO` used to follow the simulator, and the iPhone 17e was set to
  dark, so audits named "light" there had checked dark. It now forces light, and
  the run above covers both.
- On December 22 the app was compared with FEATURES.md point by point. View on a
  saved nap's receipt and check-ins opening their history were missing and were added.
- `check_mccauley.py` and `sleep-curve --lapses` give the numbers in RESEARCH.md.
  The card for repeated short nights was looked at in light, dark and large text.
- Upgrading a store on disk, from before the journal and from the draft, keeps
  every value of the older records and opens twice.
- A real AlarmKit alarm in the simulator: set, still set after a relaunch, rang
  over the Home Screen, stopped from the app.
- Looked at on screen: the quick row, both forms, Day log empty, mixed and with
  notes only, a refused nap, a running and a finished rest. Light, dark and
  large text between them, though not every screen in every one.

- A private copy of the phone's database opened twice with this build before the
  install, and the app was launched once on the phone. No earlier entry changed.

Not checked: any of the new features used on the iPhone, Siri phrases, shortcuts
while locked, a real workout, VoiceOver by ear, and the alarm with Silent mode,
Focus, a restart or a hidden app. The estimate for
repeated short nights has never been compared with a real reaction test.

## Next steps

Try the three controls and a planned rest with the wake alarm on the phone.
