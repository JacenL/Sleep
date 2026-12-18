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

**Checked.** 140 app tests pass on the iPhone 17 Pro Max simulator, one of them
marked as a known issue (below), and 126 science tests. The random tests also
pass with 40 seeds each. UI tests were not run, since no screen changed. Nothing
was installed on a phone.

## Needs the owner's decision

**A mistaken tap can still cost the night if the phone was already lying still.**
Say the phone lies on a desk from 22:30 and the owner taps "Going to sleep" at
00:10 and "I'm awake" at 00:12. Motion bridges the few minutes of handling, so it
finds one stretch from 22:30 to morning. The two-minute entry overlaps that, and
by the rule an overlapping entry replaces the night. The last test in
`ShortEntryTests` shows it, marked as a known issue.

**Suggested rule.** A short entry logged with the two buttons never replaces the
detected night. Only a short *typed* entry does, where the two overlap. The merge
already counts overlapping time once, so a misfire would add nothing.

**What a short evening entry still does.** It counts as main sleep (rule 6), so
its end is that date's latest wake time. Until midnight the Energy screen counts
the day from it, and history shows it as the wake time. This was so before.

## Next step

Check the five App/Services findings in `docs/handoff-codex.md` on
`codex/review`, one at a time, and fix those that the spec already settles. That
branch also changes `NightDetector.swift`, in a different function.
After the night ending December 19, copy the phone's database, add the owner's
times to `nights.txt` and run `check.sh`.
