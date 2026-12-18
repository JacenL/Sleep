# Claude handoff · December 18, 2026

Branch `claude/work`, from `m2-data-layer` at `aa01bf5`. Nothing is pushed or
merged. Claude owns `App/Services` and `AppTests` while three agents work.

## Done

- **Health reading is tested.** `HealthKitSleepStore` takes an optional reader,
  so tests can script what Health answers. They cover every sample kind, later
  additions and deletions, older ranges, a failed read, overlapping reads and
  the app's own entries.
- **Health access allowed later.** An empty first read moved the app's place
  in Health forward, which could hide earlier nights until the app was next
  started. It now reads from the start again while nothing is cached. Tested
  with a scripted Health only, not with a real one.
- **Shortcuts actions are tested.** What they do moved into two
  `AppEnvironment` functions. The sentences they answer with are unchanged.
- **Random sleep log tests.** `SleepLogStressTests` plays long random histories
  with fixed seeds: logging, edits, deletions, travel, both clock changes and
  detection. After every step it checks that typed entries are unchanged, that
  corrected nights stay corrected and that no decided night goes missing. Four
  bugs planted in a copy were all caught.
- **Night check.** A private tool runs the app's own detection code on a copy
  of the phone's database. See `private-sleep/analysis/NOTES.md`.

- **A short entry no longer erases a detected night.** The owner approved the
  rule on December 18. It is in SCIENCE.md section 3.1, "Short entries".
  `NightDetector.isShortEntry` and `replaces` hold it, `ManualSleepStore` and
  the detection pass apply it, and `AppTests/ShortEntryTests.swift` covers it.
  Health's time in bed is now left out when the pass decides what outranks
  motion, since it could join a short entry and make it look like a night.
- **Two taps can't cost a night.** Also approved on December 18. Sleep under 3
  hours logged with the two buttons never replaces the detected night. Only
  typed sleep that short does, where the two overlap.
- **"I'm awake" works after motion has used the bedtime,** until the night closes
  at 14:00 (SCIENCE.md section 3.1, "Wake-up taps"). `bedtimeAwaitingWake` decides
  it. The Settings button reads it too. Before, it went back to "Going to sleep".
- **The five bugs on Codex's list are fixed** (`docs/handoff-codex.md` on
  `codex/review`). Each was reproduced first. `AppTests/DetectionStorageTests.swift`
  covers them on a database file.
  1. After travel, two detected nights could share a date, and replacing one
     deleted both. A stretch now belongs to the next day only if it starts inside
     that night's search window.
  2. Saving or deleting an entry that a pass had just removed didn't count as a
     correction, so the rejected night came back.
  3. An empty motion read wiped a provisional night and the bedtime tapped for it.
     An empty read now changes nothing. The bedtime was also lost after getting up
     in the night and going back to bed. It now waits until the night is decided.
  4. A wake-up tap was ignored once motion had used the bedtime (above).
  5. An empty read marked a new detection rule as applied.

**Checked.** 153 app tests pass on the iPhone 17 Pro Max simulator, and 126
science tests. The random tests also pass with 40 seeds each. Two UI tests were
run, the Good night button and the audit that covers Settings. Nothing was
installed on a phone.

## For the owner to know

**What a short evening entry still does.** It counts as main sleep (rule 6), so
its end is that date's latest wake time. Until midnight the Energy screen counts
the day from it, and history shows it as the wake time. This was so before.

## Review of Gemini's redesign

Reviewed on December 18, in a copy that also held this branch and
`codex/review`. The redesign is 36 uncommitted files in the `sleep` folder, and
none of them is changed by Claude or Codex. The combined copy builds. 131
science tests, 153 app tests and 21 of 22 UI tests pass. The accessibility audit
fails on the iPhone 17 Pro Max over text contrast, with and without the
redesign, though the text it names is clearly above 4.5:1. It passes on the
iPhone 17e. No figure on screen changed its meaning.

To fix. The first three were tried in the copy on both simulators and work:

1. `HistoryCard`, `WeekBars`: the dashed target line is measured from the foot
   of the weekday letters, not of the bars. It sits about 16 pt low, so with an
   8 h target a 5 h 30 min night looks like it meets it. Put the line behind the
   bars alone, offset up from their foot.
2. `MonthView`: on the Pro Max the last week of December is drawn over "A full
   ring meets your target." `LazyVGrid` reserves too little height when rows
   differ. A plain `Grid` with one `GridRow` per week fixes it.
3. `SegmentedPillPicker`: at large text sizes words break ("Cu/sto/m"). Keep
   labels on one line and stop them growing at `xxLarge`. It also dropped the
   spoken names "View" and "Time range" that the old pickers had.
4. `DayDetailView`: estimated nights are now always striped there. DESIGN.md
   says bars are solid when every bar is an estimate.
5. `AlertnessCheckView`: the ratings are coloured by how alert they are. The
   form is meant not to sway the answer, so use one colour.
6. DESIGN.md describes a pulsing beacon, a countdown pill and a source pill. The
   app has a still dot and plain text.
7. `TodayView`: `scrubbed.map { _ in nil } ?? nil` is always nil. Remove it.

## Next step

Gemini commits its redesign on `m2-data-layer`. Then merge that into this branch
and make the fixes above.

Codex ran out of its usage limit on December 18 with job 6 unfinished. Its five
commits on `codex/review` are complete. `check_mccauley.py` in its folder is not
committed and not checked. Leave it for Codex.

When the owner asks, combine `codex/review` into this branch. Both change
`NightDetector.swift`, in different lines, and they merge without conflicts.
After the night ending December 19, copy the phone's database, add the owner's
times to `nights.txt` and run `check.sh`.
