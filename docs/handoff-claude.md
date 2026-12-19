# Claude handoff · December 18, 2026

Branch `claude/work`. It holds everything: Claude's work, Gemini's redesign
(`m2-data-layer` at `74f3fe6`) and Codex's review (`codex/review` at `d26d7da`).
Nothing is pushed, and `m2-data-layer` does not have this branch yet. Claude owns
`App/Services` and `AppTests` while three agents work.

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

**Checked.** The random tests also pass with 40 seeds each. The full results are
under "The redesign". Nothing was installed on a phone.

## For the owner to know

**What a short evening entry still does.** It counts as main sleep (rule 6), so
its end is that date's latest wake time. Until midnight the Energy screen counts
the day from it, and history shows it as the wake time. This was so before.

## The redesign

Gemini's five commits on `m2-data-layer` (up to `74f3fe6`) are merged into this
branch. The review changed no figure's meaning and found these, all fixed here:
the week chart's target line sat too low, the month calendar ran into its
caption on the largest phone, the pill picker broke words at large text sizes
and had lost its VoiceOver name, the sleepiness ratings were coloured by how
alert they are, estimated nights were always striped in the day details, and
DESIGN.md described effects the app doesn't have.

**Checked with everything merged.** 131 science tests, 153 app tests and all 23 UI
tests pass, split over the two simulators, with 40 seeds for the random tests. The
private night check gives the same times with and without Codex's two package
fixes. Run
`testAccessibilityAudit` on the iPhone 17e. On the Pro Max it reports text
contrast that is clearly above 4.5:1, and did so before the redesign.
`testMonthKeepsItsCaptionClear` fails on the old calendar, as it should.

## Next step

When the owner asks, fast-forward `m2-data-layer` to this branch in the `sleep`
folder, while that folder is clean. Move what still matters from here into
`docs/ROADMAP.md` first and delete this file.

Codex ran out of its usage limit on December 18 with job 6 unfinished.
`check_mccauley.py` in its folder is not committed and not checked. Leave it, and
`docs/handoff-codex.md`, for Codex. The five app findings listed there are fixed,
and both of its questions for the owner are answered (SCIENCE.md section 3.1,
"Wake-up taps", and `MotionHistoryProvider`, which retries after an empty read).

After the night ending December 19, copy the phone's database, add the owner's
times to `nights.txt` and run `check.sh`.
