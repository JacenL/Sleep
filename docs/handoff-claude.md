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
- **Night check.** A private tool runs the app's own detection code on a copy
  of the phone's database. See `private-sleep/analysis/NOTES.md`.

**Checked.** 127 app tests pass on the iPhone 17 simulator, three of them marked
as known issues (below), and 125 science tests. UI tests were not run, since no
screen changed. Nothing was installed on a phone.

## Needs the owner's decision

**A short entry can erase a detected night.** Only sleep under 3 hours that ends
between 10:00 and 20:00 is a nap (SCIENCE.md section 3, rule 6). Any other typed
or logged entry counts as that date's main sleep, and main sleep replaces what
motion found (section 3.1, "Corrections"). So:

| What happens | Result |
| --- | --- |
| "Going to sleep", then "I'm awake" two minutes later, at 22:50 | The night that ended that morning is deleted |
| The same at 00:10 | Motion detection is switched off for the coming night |
| A 45-minute nap typed in for 20:30 | The night that ended that morning is deleted |

The button in Settings and the Shortcuts actions both do this. Each case has a
test in `AppTests/ShortcutTests.swift`, marked as a known issue. The spec has no
rule for it, so nothing was changed.

## Next step

Get the owner's answer on the question above, write the rule into SCIENCE.md,
then fix it in `ManualSleepStore` and remove the three `withKnownIssue` marks.
After the night ending December 19, copy the phone's database, add the owner's
times to `nights.txt` and run `check.sh`.
