# Naps, Day log, planned rest and repeated short nights: status

Updated December 23, 2026 · on `m2-data-layer` and pushed · the iPhone has the
December 22 build, without the December 23 fixes below

Resume here. [Plan](IMPLEMENTATION_PLAN.md) · [features](FEATURES.md) ·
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
| 7 Extension or Live Activity | Decided against for now, see below |

## What exists

- `DayJournal.swift`: the note and activity record, the nap form's state, and
  `saveNap`, `logEvent` and `deleteNote`. `changeJournal` is the only way in: one
  save, rolled back whole, refused during deletion.
- `RestSession.swift`: the one stored rest and `RestKeeper`, which starts, ends
  and reconciles it. `RestAlarm.swift`: AlarmKit behind `AlarmSource`.
- `DayLogModel`, `DayLog`, `NapEditor`, `RestEditor` in `Features/Today`.
- `WorkoutLog.swift`: opt-in, held in memory while Day log is open.
- `DayIntents.swift`: Log activity, Start a nap, End nap.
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
- It has one use, a card in Insights that says how much short nights are
  predicted to add up beside eight hours a night
  ([SCIENCE.md section 4.2](SCIENCE.md#42-repeated-short-nights-mccauley-2013)).
  Energy, debt, events and reminders are unchanged.
- Code: `McCauleyModel`, `ShortNightTrend`, `sleep-curve --lapses` and
  `check_mccauley.py` in the package, `ShortNightCard` in the app.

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

## Fixes to the accuracy run (December 23, not on the iPhone yet)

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

## Open: one accessibility audit fails, and the test is not deterministic
(found 2026-12-22 night, not fixed)

`DataLayerUITests/testAccessibilityAudit` fails on the **iPhone 17e** with
`Contrast failed | Tue | (30.0, 659.2, 19.3, 13.3)`, in light and in dark. The
element is the weekday label of the first row of the nights **Timeline**
(`NightlyHistoryView`, the `.caption` `Palette.secondaryText` label above the
day numeral).

Two separate problems.

1. **The test depends on leftover state.** It never sets `-nightsView`, so it
   audits whichever of Timeline, Month or Blanket that simulator last had. The
   same commit passes or fails depending on it. This is what made the failure
   look like a regression from the December 22 work at first: a run at
   `c6ba856` passed only because that simulator was on Month. Pinned to
   Timeline, `c6ba856` fails identically, same element, same frame, so the
   defect **predates** that day's work. It is not on `main`, which has neither
   the Timeline nor this test, so fast-forwarding would bring the failure there.
2. **The reported failure is unexplained.** The colours are not marginal:
   `SecondaryText` on `Inset` is **6.41:1** in light and **7.61:1** in dark,
   against the 4.5:1 that text under 18 pt needs, and `PaletteTests` asserts
   that pair and passes. No pair of surrounding colours (`Inset`, `Surface`,
   either scheme) falls below the threshold, so Apple's audit is measuring
   something other than the asset colours. The cause was not found. Do not
   assume it is a false positive without finding it.

To reproduce, add `"-nightsView", "Timeline"` to the audit's launch arguments
and run it on the iPhone 17e. A fix should probably pin the view so the test
stops depending on state, and then explain the contrast report before changing
any colour.

This is the one thing stopping `main` from being fast-forwarded: the rule is
that `main` only takes a branch with tests passing. The owner was asked whether
to fix it first or push `main` anyway, and had not answered.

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
- **No extension, control or Live Activity.** The three shortcuts can already be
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

Try a planned rest with the wake alarm on the phone.
