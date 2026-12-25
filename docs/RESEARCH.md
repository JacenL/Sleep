# Sleep research and product decisions

The December 16 review includes tracking and SAFTE updates from December 18.
The [December 21 review](#timing-and-the-limits-of-a-nap-timer) covers naps,
[activities](#activities-and-alertness), [other apps](#product-comparison) and
[iPhone capabilities](#iphone-capabilities). [SCIENCE.md](SCIENCE.md) describes
the calculations. The [scientific audit](SCIENTIFIC_AUDIT.md) was written before the
journal was built. The [accuracy audit](#accuracy-audit--december-22-2026) of
December 22 ranks what is still wrong with the numbers.

## What the checks establish

The app can reproduce an equation even when the input is wrong. The
checks below separate numerical correctness, sensitivity to input error
and evidence from independent observations. We have not measured this
app’s accuracy on the owner’s iPhone. A few nights there have been compared
with the owner’s memory and another app. That is a smoke test.

### Independent numerical check

[NumericalAuditTests.swift](../Packages/SleepScience/Tests/SleepScienceTests/NumericalAuditTests.swift)
integrates the homeostatic component in one-minute steps with fourth-order
Runge–Kutta. Production code uses closed forms. The test warms up separately,
uses an equivalent trough-based representation of the 12-hour component
and checks all 288 five-minute points per day across four synthetic
schedules. All 1,152 alertness values agreed within 0.00001 model units.

The second check covers every quarter-hour target from 6 to 10 hours,
with a long initial wake, naps and a broken night. It tests the two
limits of the phase shift on the 2026 New York clock changes. The
independent calculation advances recovery and decay in elapsed minutes
and changes the clock for the rhythms at a specified minute. Each target
has 276 spring and 300 autumn samples. All 9,792 points agreed within
0.00001 units for both the homeostatic term and total.
The 10,944 points check the implementation. A person's actual phase,
sleep need and alertness remain unknown.

[Ingre et al. (2014), equations 1.1–1.8 and Discussion](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
support the default constants and the choice to omit the published inertia
term at the default phase. The study found better fits with adjusted phase
and questioned the 12-hour component in that setting. Our heuristic shift
from habitual mid-sleep while retaining that component needs separate
testing. The user-facing percentage is an app convention.

### Local dates and input checks

A date can start at 01:00. In Santiago on September 6, 2026, adding one
calendar day to that start carried 01:00 into September 7. Sleep records
for September 7 were keyed to 00:00. The old lookup missed every later
night in a September 1–14 fixture. Fourteen seven-hour nights with an
eight-hour target yielded six hours of debt. On September 7 the forecast
used September 6's wake time. The regression now checks the transition,
the next day and the complete 14-hour balance. The app also tests
updating an evening estimate, marking zero and saving a diary check
across this boundary.

For the raw model export, use one of the built-in histories or pass
`--history` a CSV with columns `start,end`, optionally followed by
`kind` and then `origin`. Use ISO 8601 timestamps with seconds and an
explicit offset or Z. If present, the header must match the columns.
Omitting kind means `asleep`. The other kinds are `awake` and `inBed`.
The default origin is `healthKit`. A `manual` row must specify `asleep`.
The raw curve treats gaps as wake. Use the sensitivity and interruption
reports to check dashboard gap filling.

The [command-line tests](../Packages/SleepScience/Verification/check_cli.py)
use temporary invented histories. They check invalid dates, missing
fields, reversed intervals, ambiguous options, offset conversions, short
and long days, and preservation of quarter-hour targets. The export
prints seconds, so each step must resolve to a whole number of seconds.

```sh
swift build --package-path Packages/SleepScience --product sleep-curve
python3 -B Packages/SleepScience/Verification/check_cli.py \
  "$(swift build --package-path Packages/SleepScience --show-bin-path)/sleep-curve" --transitions
```

The optional `--transitions` check uses Python 3.9+ and its local
time-zone database. It scans every date in 2026 and tests the exported
15-minute timestamps on days shorter or longer than 24 hours. In this
run 597 zone identifiers, including aliases, yielded 393 such dates from
22 to 26 hours long. All 37,692 timestamps matched, including offsets.
The counts depend on the installed time-zone data. A mismatch can also
mean Python and Foundation on the Mac have different rules for that zone.

### Leading zero-sleep nights

An explicit or detected zero has no interval to tell the simulator when
to start. The previous implementation started at the first sleep interval
or the requested sample time, whichever came earlier. It could skip the
wake preceding a nap. In a boundary test with all 15 dates marked zero,
the 16:00 chart point was 68.52% of reference and the live point was
83.91% for the same input and instant. This extreme case is a software
test only.

[Ingre et al., equation 1.1 and Data selection](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
describe decay with time awake and limitations of the initial state.
Their analysis required at least two sleeps. The app's steady-state
initialization is a separate assumption. When the first night is a zero,
use the prior date's habitual wake as the beginning of continuous wake.
No entry is added to the user's log. The actual prior wake is unknown
and may differ from that assumption.

[ModelGoldenTests](../Packages/SleepScience/Tests/SleepScienceTests/ModelGoldenTests.swift)
check equivalence to an explicit regular baseline night before the
skipped night, both before and after an afternoon nap. They also check
23 and 25 elapsed waking hours across the New York clock changes and
agreement among the curve, live reading and check-in. New check-ins
use the implementation identifier `tpm-v1.2`, which predicts with the
estimates behind the curve on screen (SCIENCE.md 3.2 and 3.3). `tpm-v1.1`
left them out, so a rating saved by the December 22 build is paired with a
different curve from the one shown. Saved `tpm-v1` and `tpm-v1.1` values are
preserved and a comparison cannot span versions.
The parameters, equations and six sensitivity cases below are unchanged.

### Sensitivity to the input

Run these commands from the repository root.

```sh
swift test --package-path Packages/SleepScience
swift run --package-path Packages/SleepScience sleep-curve --sensitivity
```

All rows use the same dashboard calculation path, an eight-hour target,
a 07:00 wake and a forecast date of April 21, 2026 in New York. All nights
use the indicated interval unless the last one is explicitly varied.
The model uses the forecast day and 14 prior days. Debt uses 14 dates
including the forecast day.

| Synthetic input | Nights counted for debt | Debt | Predicted peak relative to reference | Peak time |
| --- | ---: | ---: | ---: | ---: |
| Seven hours | 14 | 14 h | 97.63% | 17:15 |
| Same night, start 30 min early | 14 | 7 h | 99.01% | 16:55 |
| Same night, start 30 min late | 14 | 21 h | 95.59% | 17:35 |
| Eight hours | 14 | 0 h | 100.00% | 16:40 |
| Eight hours, last night missing | 13 | 0 h | 100.00% | 16:40 |
| Eight hours, last night falsely recorded as zero | 14 | 8 h | 60.23% | 17:30 |

The decimals allow comparisons between software versions. They do not
represent precision for a person. A constant 30-minute onset error changes
the 14-day balance by seven hours in this example. An unknown night leaves
the ledger unchanged while the model fills it. An automatic zero is much
more consequential. Both outcomes must remain visible and correctable.

## What the phone can establish

[Borger et al. (2019)](https://pubmed.ncbi.nlm.nih.gov/31372507/) compared touchscreen activity with wrist movement. Strong correlation in timing in that sample does not validate this app’s use of iPhone stillness and steps. [Fino et al.](https://pubmed.ncbi.nlm.nih.gov/31674096/) compared four phone apps with polysomnography. Neither study establishes sensitivity or specificity for our rules.

Treat a motion interval as estimated time in bed. A still phone can overestimate sleep if it sits on a desk. Motion can shorten the estimate. A missed interval can flag an entire night as awake. The owner explicitly chose to keep automatic zero-sleep markers. Show their origin and allow removal. Missing coverage stays unknown. Never infer sleep stages.

[Kirshenbaum et al. (2025)](https://formative.jmir.org/2025/1/e67455)
studied 29 young adults with a different app using accelerometer, gyroscope
and light signals. Mean estimated time in bed was about 42 minutes shorter
than diaries and 24 minutes longer than wrist actigraphy. Even the direction
of the difference depended on the comparison. No correction factor from
that study was applied here.

### How we handle unknown motion

[RISE](https://help.risescience.com/hc/en-us/articles/40624579537303-How-does-RISE-track-my-sleep)
describes combining motion, steps and screen activity. [Sleep Cycle](https://support.sleepcycle.com/hc/en-us/articles/10977968179100-How-our-motion-detection-works)
describes microphone tracking and an in-bed accelerometer mode. Neither
page specifies how to handle a Core Motion unknown state. Sleep uses
motion, steps and the times it was itself open. It records no audio and
can’t see when other apps or the screen are in use ([SCIENCE.md, section
3.1](SCIENCE.md#31-phone-only-sources), "Signals considered and not used").

[Apple](https://developer.apple.com/documentation/coremotion/cmmotionactivity/unknown)
says unknown means the motion type cannot be estimated. [Activity flags
can overlap](https://developer.apple.com/documentation/coremotion/cmmotionactivity).
The owner prefers continuity through unknown periods. The implemented
compromise treats an unknown stretch as still only when stationary
observations bound it and steps do not contradict it. Unknown time cannot
satisfy the required hour or increase coverage for an automatic zero.
Movement flags take priority. Finalized nights are decided again only after
a rule change, and never once edited by hand.

| Synthetic observation | Current result |
| --- | --- |
| Entire window unknown | No estimate. The old rule could log 20 hours. |
| 23:00–07:00 still with 30 unknown minutes inside | Preserve the interval without conflicting steps |
| Same gap with steps and stillness resuming at 02:30 | Keep the longer 02:30–07:00 segment |
| Five still minutes on either side of an otherwise unknown eight hours | No estimate |
| Movement with a two-hour unknown gap in a 20-hour window | Automatic zero at 90% coverage |
| Same example with another minute unknown | No estimate |

These are rule checks from [PhoneSourceTests](../Packages/SleepScience/Tests/SleepScienceTests/PhoneSourceTests.swift).
Long enclosed gaps can still overstate time in bed. Compare the rule
against always bridging and never bridging on the same held-out nights
before calling one approach more accurate.

### Single-interruption check

How much can one period of phone movement shorten a time-in-bed estimate?
[TrackingAuditTests](../Packages/SleepScience/Tests/SleepScienceTests/TrackingAuditTests.swift)
enumerate every five-minute position of one 5, 10, 15, 20 or 30 minute
disturbance, including positions touching either endpoint. The invented
diary interval always ends at 07:00 in New York. It starts at 06:00,
05:00 or 23:00 on an ordinary night, or 23:00 before the March and
November clock changes. The phone moves outside the interval and is
otherwise still. Motion coverage is complete and the search closes at
14:00. Reproduce the full 25-row table with

```sh
swift test --package-path Packages/SleepScience --filter TrackingAuditTests
```

The interruption comparison runs each of the 1,565 positions twice, once with movement records and
once with two steps per slice over stationary activity. Since December 25
a third check at every position verifies that a single step per complete
stationary slice leaves the full reference interval intact. Both paths agreed
with a direct calculation of the retained endpoints for all 3,130 cases.
The table below counts each position once. Duration errors exclude zeros
and missing outcomes. No estimates were missing in this sweep.

| Diary | Movement | Positions | Exact | Automatic zeros | More than 1 h short | Largest shortfall among intervals |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 h | 5 min | 12 | 0 | 12 | 0 | — |
| 2 h | 15 min | 22 | 0 | 2 | 0 | 60 min |
| 7 h, spring | 15 min | 82 | 0 | 0 | 62 | 215 min |
| 8 h | 5 min | 96 | 82 | 0 | 0 | 35 min |
| 8 h | 10 min | 95 | 81 | 0 | 0 | 40 min |
| 8 h | 15 min | 94 | 0 | 0 | 74 | 245 min |
| 8 h | 30 min | 91 | 0 | 0 | 77 | 255 min |
| 9 h, fall | 15 min | 106 | 0 | 0 | 86 | 275 min |

At 15 minutes the two pieces no longer join. For example, movement from
02:50 to 03:05 splits 23:00–07:00 into 230 and 235 minutes. The detector
keeps the latter, losing 245 minutes. A short disturbance near an edge
can also discard a block of 30 minutes or less. A one-hour interval
cannot lose even five minutes and still meet the minimum.

These counts describe a grid of deliberately chosen cases. They do
not estimate the frequency of real interruptions or the probability of
error. Longer bridging could also include evening stillness before bed.
Keep the thresholds fixed for independent testing. Record phone use in
bed and overnight interruptions in private notes before seeing the
estimate, including nights with no usable estimate.

### Comparing interruptions on the same nights

In **Settings → Check phone estimates → Compare interruptions**, each
new diary check supplies two estimates. Both use the same completed
window and sensor read. The first joins qualifying still blocks across
interruptions under 15 minutes. The second changes only that limit to
under 60 minutes. [Van Hees et al. (2018), steps 7–9](https://discovery.ucl.ac.uk/id/eprint/10055119/1/s41598-018-31266-z.pdf#page=3)
used the longer gap with wrist accelerometry. This replay borrows the
gap length only. Their results cannot establish accuracy on a phone.

- Different results include any change of endpoint or outcome. Missing
  estimates, false zeros and missed all-nighters use all paired checks.
  A missing result never counts as a zero.
- Mean absolute differences for both rules use exactly the same nights
  with three intervals (diary and two estimates). If one rule misses
  a hard night, neither receives timing credit for it. Inspect coverage
  and zero errors alongside timing. The main report still covers all
  usual-rule comparisons, so its denominator may be larger.
- Only the reconstructed outcomes are added to the local comparison.
  Older entries remain single replays. A diary edit changes neither
  estimate. Deleting a comparison removes both. There is no automatic
  selection of a rule or change to the sleep log.

#### How timing errors reach the forecast

The [replay command](../Packages/SleepScience/Sources/SleepCurve/Interruptions.swift)
runs the two rules, merging, day assignment, ledger, phase heuristic
and forecast. The diary arm treats the stated interval as sleep solely
to show the effect of replacing an input. All examples are invented.
Use an eight-hour target, no allowance, New York time and a final wake date
of May 2, 2026. Start with regular 23:00–07:00 nights and replace the last
1, 7 or 14 with the stated pattern. The CLI prints 81 rows.

```sh
swift run --package-path Packages/SleepScience sleep-curve --interruptions
swift run --package-path Packages/SleepScience sleep-curve --interruptions |
  python3 -B Packages/SleepScience/Verification/check_interruptions.py
```

| Final pattern | Repeats | Estimate under 15 min | Estimate under 60 min | Debt under 15 / 60 | Peak time under 15 / 60 |
| --- | ---: | --- | --- | --- | --- |
| Steps from 02:50 to 03:05 | 1 | 03:05–07:00 | 23:00–07:00 | 4 h 05 / 0 | 17:05 / 16:40 |
| Same steps | 7 | 03:05–07:00 | 23:00–07:00 | 28 h 35 / 0 | 18:25 / 16:40 |
| Same steps | 14 | 03:05–07:00 | 23:00–07:00 | 56 h / 0 | 19:30 / 16:40 |
| Phone on desk 20:45–22:40 | 14 | 23:00–07:00 | 20:45–07:00 | 0 / 0 | 16:40 / 15:20 |
| Phone on desk 07:25–09:00 | 14 | 23:00–07:00 | 23:00–09:00 | 0 / 0 | 16:40 / 17:30 |
| 05:00–07:00 with movement 05:50–06:05 | 1 | Zero | 05:00–07:00 | 8 h / 6 h | 17:30 / 17:20 |

The 02:50 trace can represent a brief walk during a longer night
(`interruption`) or a phone left still before a late bedtime (`lateBed`).
Both yield identical sensor predictions. Which prediction agrees with
the diary reverses. The 14-night debt reaches the ledger cap. In the
desk examples the debt stays at zero but the phase and peak shift.
The other scenarios include ordinary nights, continuous motion paired
with either a normal diary or an all-nighter, and unknown activity.
Fourteen unknown nights leave the dashboard empty.

The [independent check](../Packages/SleepScience/Verification/check_interruptions.py)
starts from hand-worked interval outcomes, reconstructs the medians and
balance, and integrates the model minute by minute. It reproduced all
81 histories including 79 five-minute peak times and two empty forecasts.
The largest discrepancy in peak percentage was 0.000454 percentage
points after rounding the CLI values to three decimals. These figures
describe numerical agreement. The paired diary check is needed to study
errors on actual nights.

### Automatic tracking checks

[Apple's activity query](https://developer.apple.com/documentation/coremotion/cmmotionactivitymanager/queryactivitystarting%28from%3Ato%3Ato%3Awithhandler%3A%29)
can report activities several minutes late and can return `CMErrorUnknown`
when the queried range has no samples. A successful authorization can
therefore coincide with an error from the one-minute setup probe. Check
the actual permission and attempt the full history. Failed reads do not
advance the last-run time. Both activity and [step history](https://developer.apple.com/documentation/coremotion/cmpedometer/querypedometerdata%28from%3Ato%3Awithhandler%3A%29)
are limited to seven days at most. Step queries without a usable count
leave the slice absent. The detector can still rely on activity alone,
so missing steps can hide a walk.

Simulator regressions use invented histories. With six prior 08:00
wakes, the first pass used to mark a zero at 09:05 and remove it on the
next refresh. Both now wait until 10:00. A typed 01:00–06:00 correction
to a 23:00–08:00 estimate now counts five hours even with motion access
off. Logging a separate nap retains the overnight estimate or zero and
adds the nap to the daily total. These checks exercise app logic. Access,
activity and step history have worked on the owner’s iPhone since
December 17. Callback timing there has not been measured.

### How to validate on device

When real observations become available, compare the first automatic estimate with independently noted bed and rise times before editing. Track signed and absolute timing errors separately for both endpoints, number of unknown nights, and false zero-sleep nights. Two or three nights can reveal obvious problems but cannot validate the detector. Keep observations off the public repository.

Report the number of attempted nights, nights with both estimates, and
missing or false-zero outcomes separately. For matched intervals report
mean signed error (estimate minus diary), median absolute error and
mean absolute error in minutes for bedtime, rise time and duration.
Avoid fitting and evaluating thresholds on the same nights. Diaries
test agreement about bedtimes and rise times. They cannot establish
minute-by-minute sleep state. For alertness, capture ratings before showing
the forecast and compare held-out within-person rankings against a
time-of-day baseline. Do not interpret a percentage as test performance.

### Optional alertness check-ins

Use **Patterns → Alertness check-in** before looking at Today. The optional
**Open on Patterns** preference changes the landing tab on a fresh launch. Since
December 22 the app can also ask, a few times a day, and a tapped prompt opens the
form ([SCIENCE.md 7.1](SCIENCE.md#71-check-in-prompts-asking-where-the-answer-matters)).
No rating is required to use any other feature. A check-in describes the
last five minutes. The app saves the local time and zone, response, and,
if available, the original prediction with its model version, target,
allowance, waking date, history flag and clock-only comparator. History
is separate from entry. Swipe to delete a check-in. The app does not use
these observations to train or change the model.

[Miley, Kecklund & Åkerstedt (2016)](https://doi.org/10.1007/s41105-016-0048-8)
describe the five-minute prompt and nine labeled levels of version B of
the Karolinska Sleepiness Scale. We shortened the English labels for the
phone under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
[Kaida et al. (2006)](https://pubmed.ncbi.nlm.nih.gov/16679057/) found
associations between sleepiness ratings, reaction time and EEG measures
in 16 women. That study did not test our wording, the iPhone detector
or our predictions. The [2014 review](https://pubmed.ncbi.nlm.nih.gov/24750198/)
also describes the influence of activity, light and task context.

**Interpretation.** Two different ratings during the same waking day
can be compared if their recall windows do not overlap. For example,
moving from 3 to 6 means the user felt sleepier. A fall in raw predicted
alertness matches that change. We also score the default 24-hour component
of Ingre equation 1.7 at the same instants, without any personal schedule
or sleep data. Both comparisons use the same pairs. We tally prediction
ties separately. Equal ratings supply no direction. The comparison uses
unrounded values, including when the percentages displayed are identical.
Exact rules are in [SCIENCE.md, section 8.2](SCIENCE.md#82-optional-alertness-check-ins).

The report covers self-selected observations, including limited-history
predictions. Adjacent pairs share observations. The app cannot tell
whether a person saw a forecast before rating. These counts are a way
to inspect changes within a day. They do not establish absolute accuracy,
the impact of sleep loss across days or fitness for a safety-critical task.

#### Proposed observation plan

This optional plan has not been run. Its purpose is to learn whether
collecting independent comparisons is practical. Four weeks is a convenient
way to include each weekday four times. It carries no claim of statistical
power. The app's own check-in prompts came later and don't follow this plan: they
choose their times to tell two body clocks apart.

1. Before starting, record the build, time zone, nightly target, allowance,
   start date and three feasible local rating times spread across the
   usual waking day. Use 28 consecutive wake dates. Keep ordinary routines
   and include naturally occurring interruptions, short nights and days
   off. Do not replace missed dates with extra observations.
2. Note bed and rise times before looking at Nights. For the first displayed
   estimate, record the observation time, source and unedited interval,
   zero or missing status. A manual, automation or Health entry is not a
   phone motion estimate. Count these separately. Use a separate series
   for the after-14:00 replay. Do not substitute a replay for a missed
   first observation. Keep all private records outside version control.
3. At each chosen time, record sleepiness before viewing the prediction.
   Note missed ratings, earlier exposure to the forecast, travel and
   changes to settings or build. Preserve the original timestamps. The app
   cannot determine these circumstances from the rating alone.
4. Account for every date. Report missing diaries, unavailable estimates
   and false zeros alongside the endpoint and duration errors described
   below. For alertness, compare directions on the same eligible within-day
   pairs against the clock-only comparator. Report ties, missing predictions,
   distinct days and limited-history pairs. Inspect each day separately
   so one day with many ratings cannot dominate the interpretation.
5. If using the results to choose settings, treat the entire period as
   exploratory. Freeze the choice before repeating on later whole days.
   Compare the same dates, including failures, and keep the original
   settings as a baseline. The app reports descriptive totals only.
   Day-level exclusions and missed slots require the separate private notes.

#### Reproducible check-in example

The debug arguments `-fixture regular -sampleCheckIns YES -openOnInsights YES`
start a separate in-memory store with seven invented ratings. The
fixture follows a regular 23:00–07:00 schedule. The following values
are for checking the arithmetic. They provide no evidence for choosing
the forecast over the clock-only comparison.

| Waking day | Local time | Rating | Forecast direction vs. rating | Clock direction vs. rating |
| --- | --- | --- | --- | --- |
| First | 08:00 | 5 | Start | Start |
| First | 14:00 | 3 | Match | Match |
| First | 19:00 | 4 | Match | Opposite |
| Second | 09:00 | 3 | Start | Start |
| Second | 13:00 | 5 | Opposite | Opposite |
| Second | 17:00 | 2 | Match | Match |
| Second | 21:00 | 7 | Match | Match |

For an independent check, export `sleep-curve --preset regular --tz America/New_York`.
Read A at each local time. Compare the signs of successive changes to
the opposite of the rating changes. Repeat with the sign of the change
in cos(π·(local hour − 16.8)/12), which drops the positive amplitude
because it cannot affect order. This reproduces four forecast matches
and three clock matches in the same five pairs. An additional check-in
on a third waking date supplies no new pair by itself.

### Optional comparison on iPhone

In **Settings → Check phone estimates → Compare a night**, select the
morning and enter independently recorded times for the main night, or
explicitly indicate an all-nighter. The times offered by the form are
placeholders. There is no scheduled prompt. This feature is optional.

- Select only nights whose full detection window fits inside the last
  seven days and whose 14:00 cutoff has passed. Use notes from before you
  viewed the app’s estimate. For travel, use a night in the current time
  zone. The saved pair keeps the zone used at entry.
- Saving runs the current and longer-gap rules on the phone’s remaining
  motion and step history. It does not read the sleep log, apply the fall-asleep
  allowance or include naps. This tests a fresh reconstruction. It cannot
  establish exactly what the first run displayed. Use the command below
  with independent first-run observations for that question.
- A successful query with insufficient evidence yields a missing estimate.
  Denied permission or a failed activity request leaves the diary unsaved.
  Automatic zeros remain a separate outcome. The timing statistics
  include only pairs with intervals on both sides.
- The saved local record contains the date, time zone, diary times or
  explicit zero, and each rule's reconstructed interval, zero or missing result.
  No raw sensor stream is saved here. Tap a saved comparison to edit
  only the diary. Swipe to delete it. The regular sleep log and forecast
  never consume these records. No validation data is sent to Health.

The report describes selected nights. Selection bias, recall error and
missing sensor history limit the conclusions. Estimates can disagree
with a diary even if both are internally consistent.

### Local diary comparison

The optional `sleep-curve --compare` command reads paired rows from
standard input and prints aggregate counts and errors. It neither connects
to Health nor saves the supplied rows. The following data are fictional.

```sh
swift run --package-path Packages/SleepScience sleep-curve --compare <<'CSV'
id,diary,diary_bed,diary_rise,phone,phone_bed,phone_rise
a,interval,2026-03-07T23:00:00-05:00,2026-03-08T07:00:00-04:00,interval,2026-03-07T22:30:00-05:00,2026-03-08T07:10:00-04:00
b,interval,2026-03-08T23:00:00-04:00,2026-03-09T07:00:00-04:00,zero,,
c,zero,,,missing,,
CSV
```

This example yields a bedtime error of −30 min, rise error of +10 min
and duration error of +40 min from one matched interval. The second row
is a false automatic zero relative to the diary. The third row records
a missing phone estimate on a diary all-nighter. Neither supplies timing
measurements. Offsets account for the spring clock change.

Use the exact seven-column header and one unique, nonempty ID per night.
A row pairs one independently logged main bed interval with the original,
unedited phone estimate. Do not include naps or mix raw estimates and
allowance-adjusted times in the same comparison. Use `zero` for explicit
no sleep and `missing` for a missing phone estimate. Leave the corresponding
time fields empty. Omit nights without a diary reference and record how
many were omitted. Use ISO 8601 seconds and a timezone offset or Z. The
file is plain comma-separated text without quoting or embedded commas.

For private observations, redirect a local file instead of pasting records
into shell history. The repository ignores the root `private-sleep/`
directory. Ignore rules are not encryption. Never commit real data.

```sh
swift run --package-path Packages/SleepScience sleep-curve --compare < private-sleep/diary.csv
```

## What the numbers mean

[Rupp et al. (2009)](https://pubmed.ncbi.nlm.nih.gov/19294951/) found that prior sleep history influenced performance during restriction and recovery. [Van Dongen et al. (2003)](https://pubmed.ncbi.nlm.nih.gov/12683469/) found accumulating performance deficits with repeated short sleep opportunities. [Banks et al. (2010)](https://pubmed.ncbi.nlm.nih.gov/20815182/) found some deficits remained after a ten-hour recovery opportunity. The 14-day hour balance is an accounting convention. It cannot tell someone they have fully recovered. Display its coverage and target. The app excludes unknown nights from the daily average and leaves their debt contributions blank.

[Phillips et al. (2017)](https://doi.org/10.1038/s41598-017-03171-4) define regularity using sleep and wake agreement 24 hours apart. The app ends this calculation yesterday to avoid treating the rest of today as awake. Seven days is an app display rule. Only comparisons between adjacent eligible dates 24 elapsed hours apart count. The UI reports the actual contributing days and minute pairs. Estimated nights and unobserved naps can bias the index. Regression cases reproduced two errors before the fix. Eight eligible dates yielded just two compared dates, and a spring transition pulled an hour from outside the window, changing a constant pattern from 100 to 98.61.

[A small laboratory study of ten adults](https://pmc.ncbi.nlm.nih.gov/articles/PMC13675520/) reported a mean dim-light melatonin onset of 20:26 and mean habitual bedtime of 22:47. [A second study of 72 adults](https://pubmed.ncbi.nlm.nih.gov/32894981/) found bias when using fixed offsets. Those averages cannot locate an individual’s onset. Keep the 90-minute wind-down reminder explicitly behavioral. Avoid a hormone label.

## Forecast check

The existing CLI produced these events with the preset histories, default eight-hour need, five-minute sampling, April 21, 2026 and America/New_York. Times are local. These are reproducible model predictions, not measurements.

| Preset | Daily peak | First low energy | Wind down |
| --- | --- | --- | --- |
| Regular | 16:40 | — | 21:30 |
| Six hours | 17:55 | 00:20 next day | 23:30 |
| No sleep last night | 17:30 | 07:00 | 21:30 |
| Shifted | 18:40 | — | 23:30 |

None produced a separate morning peak or afternoon dip. A peak marks the highest point even on a low day. Sleep inertia is disabled in v1. The percentage is relative to a simulated reference, and cannot establish ability to drive or work safely.

## Planning around an observed routine

The [2023 National Sleep Foundation consensus panel](https://pubmed.ncbi.nlm.nih.gov/37684151/)
reviewed 63 publications and supported regular sleep timing. It did not
identify one ideal bedtime or validate a phone-based optimization rule.
The app offers a repeatable planning calculation. It keeps the chosen
target even when observed nights are short.

- The default uses the median wake time of main sleep intervals in the
  last 14 local dates, including today only if the interval has ended.
  Five nights are required. These are app choices. Unlike the forecast,
  the planner ignores older data even when the recent window is sparse.
- The optional setup asks for a usual time when there is too little
  history. A saved answer supplies a fallback until there are five usable
  nights. If the recent history later becomes sparse, the fallback can
  be used again. A fixed time remains fixed. A weekday override wins over
  any other choice. None of these times are sleep observations.
- Fixed wake times and weekday exceptions are local clock preferences.
  The date of waking determines which preference applies. The app counts
  back the target plus the chosen fall-asleep allowance in elapsed minutes.
  With a 07:00 wake, eight-hour target and 15-minute allowance, that
  gives 22:45 the night before on an ordinary day. The clock reading
  can change across daylight saving transitions.
- Phone stillness can bias the observed median. A wake time can reflect
  work obligations. These inputs cannot determine a person's biological
  phase or optimal sleep duration. The plan never enters the historical
  log, replaces the habitual phase input, reduces debt or schedules an alarm.

The [CDC age-specific guidance](https://www.cdc.gov/sleep/about/index.html)
supports the general seven-hour minimum shown for ages 18–60. The target
picker starts at the existing setting and never infers a target from short
nights. The 90-minute wind-down prompt follows the planned bedtime when
one exists for the next wake date. This is scheduling arithmetic.

[Apple's onboarding guidance](https://developer.apple.com/design/human-interface-guidelines/onboarding)
supports asking for access when a feature is chosen. Before the first grant, starting the app
and viewing an empty log do not initiate a motion query. Once the
user grants access, automatic detection continues on activation.

### Why the nightly target stays user-controlled

[Kitamura et al. (2016), Results](https://pmc.ncbi.nlm.nih.gov/articles/PMC5075948/)
tested a possible approach in 15 healthy men aged 20–26. The laboratory
gave them 12 hours in bed for nine consecutive nights. Fitting a curve
to recorded sleep duration produced an estimate for 13 participants.
Two fits failed to converge. [Klerman and Dijk (2005)](https://pubmed.ncbi.nlm.nih.gov/16295210/)
also observed that people with shorter habitual bedrest could sleep
longer when given more opportunity. A short workweek can therefore
reflect constraints. A long first night off can reflect recovery.

The planner learns when waking usually occurs. It makes no inference
about sleep requirement from phone stillness, the longest weekend night
or the median of restricted nights. A future study could collect
optional observations of alarm use, obligations, actual sleep timing
and next-day sleepiness. Keep unconstrained nights separate from
recovery after restriction. Compare candidate targets on later days
against the user's unchanged target. Report missing observations,
disagreement and failed fits. Do not apply an inferred target silently.

## Comparing forecast assumptions

```sh
swift run --package-path Packages/SleepScience sleep-curve --variants
```

The 40 rows cover four synthetic histories and ten component choices.
Each row uses the same dashboard calculation window as the app for that
history, starting 14 days before April 21, 2026 in America/New_York.
The need is eight hours, the sampling interval is five minutes and the
all-nighter is explicit. Wake to habitual bedtime defines the search
window even after a night awake. The reported times are numerical maxima
within that window. A five-minute grid does not confer five-minute accuracy.

[Ingre et al. (2014), Table 2, Results near Figure 6 and Discussion](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
compare braked recovery with a fixed phase and a 12-hour term (5c) and
with phases estimated for self-reported circadian types, with (6c) or
without (6d) that term. The paper favors 6d over 6c after phase adjustment.
These runs compare the components only. They omit the fitted sleepiness
regression, the sleep generator and sleep inertia. The four published
group phases are scenarios. We have no questionnaire response or measured
phase for the owner.

| Sleep history | App | 5c fixed | 6c across groups | 6d across groups |
| --- | --- | --- | --- | --- |
| 23:00–07:00 | 16:40 | 16:40 | 14:20–16:25 | 12:35–14:45 |
| 01:00–07:00 | 17:55 | 16:50 | 14:30–16:40 | 12:50–15:00 |
| No sleep last night | 17:30 | 17:30 | 15:20–17:20 | 13:50–15:55 |
| 01:00–09:00 | 18:40 | 16:30 | 14:05–16:20 | 12:25–14:35 |

Ranges show the earliest and latest peak across four hypothetical groups.
They are not confidence intervals. None of the runs produced a qualifying
dip followed by an evening peak under the app's prominence rule. Some
6d maxima qualified as morning peaks. The difference between 5c and the
app after shifting sleep reflects the app's midpoint rule. The app holds
its 12-hour component while shifting phase. To test that choice, collect
time-stamped alertness reports independently of the displayed curve and
compare held-out days with a time-of-day baseline. Keep the current model
pending that evidence. The one exception is the owner's choice: answering the
morning or evening question in setup selects 6d with that group's phase
([SCIENCE.md, section 4](SCIENCE.md#4-alertness-model-v1-three-process-model)).

### Cross-checking peak times

A separate [Python 3 audit](../Packages/SleepScience/Verification/check_peaks.py)
uses only the standard library and synthetic data. It builds the schedules
without the app’s date assignment or forecast code, integrates one minute
at a time and independently locates the maxima.

```sh
swift run --package-path Packages/SleepScience sleep-curve --variants |
  python3 Packages/SleepScience/Verification/check_peaks.py
```

All 40 peak times matched on the five-minute grid. The independent check
also asks whether the score falls by 0.3 on both sides before exceeding
the candidate peak. It reverses the sign to check dips. All 120 optional
event fields matched, including eight morning peaks, no dips and no evening
peaks. A one-minute grid preserved the classifications and shifted the
daily peak times by at most two minutes in these examples.
Across the 80 values taken 30 minutes before and after those five-minute
peaks, the modeled decreases were only 0.01357 to 0.03230 raw units.
The ±30-minute check illustrates local flatness. It is not a confidence
interval or a proposed event duration. Whether a person can perceive
those differences is unknown. The much larger variation across phase
assumptions matters more than displaying additional clock precision.

## SAFTE review and implementation

**December 22: implemented, with three labelled estimates.** The review below
is the record of December 18, when the model was put on hold for the gaps it
left open. Under the owner's accuracy-first rule those gaps are filled by best
estimates instead of closing the model out; see "Implemented, December 22, 2026"
at the end of this section. The review's findings all still stand.

**Step 1 decision (December 18). Hold implementation.** The original
equations support some numerical checks. The rules for nonpositive sleep
intensity and phase adjustment remain incomplete. The published week
cannot yet serve as a golden test. Keep v1.

### Which equations?

Checked the **original fixed-capacity** model in Hursh et al.,
*Fatigue Models for Applied Research in Warfighting* (2004). Page numbers
below refer to the [authors’ proof](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=3).
Time `t` is in minutes, clock time `T` in hours, and `D = 2880 − R` is the
reservoir deficit in units.

| Source | Confirmed for the original model |
| --- | --- |
| p. 3, Eq. 1 | Capacity 2880. Wake consumes `0.5t` units, enough to empty a full reservoir in 96 hours. |
| pp. 3–4, Eqs. 2–4 | Sleep adds `SI · t` at the current rate. Raw `SI = 0.0026564D − 0.55c` in units/min, capped above at 4.4. Recompute as the deficit changes. |
| p. 4, Eq. 5 | For positive intensity at waking, `I = −5 exp(−0.04t / SI_wake)` for minutes 0 through 120 awake, then zero. |
| pp. 4–5, Eq. 6 | `c = cos(2π(T − p)/24) + 0.5 cos(4π(T − p − 3)/24)`. Initial `p = 18:00`. |
| p. 5, Eqs. 7–8 | Effectiveness in percent of baseline is `100R/2880 + (7 + 5D/2880)c + I`. |

The [revision on p. 7, Eq. 10](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=7)
changes capacity during sleep, increases feedback to 0.00312 and lowers
the cap to 3.4. None of these changes enter the check below.

### When does restoration resume?

**Confirmed.** The [fragmentation paragraph before Eq. 5](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=4)
starts the delay at the **end of wakefulness**. Each waking minute costs
0.5 units. Each new sleep bout, including the first one and every return
to sleep, starts with five minutes of zero restoration. On a minute grid
the sixth minute can restore units. A long interruption cannot use up the
delay while awake. The [earlier patent, Table 1 and the description of
Fig. 14](https://patents.google.com/patent/US6579233B2/en) also separates
waking depletion from this delay.

**Unresolved at waking.** A bout shorter than five minutes ends during the
delay. If its zero intensity feeds Eq. 5, that equation divides by zero.
[Hursh and Balkin’s response, p. A58, “Sleep Inertia”](https://asma.kglmeridian.com/downloadpdf/view/journals/asem/75/3%3ASupplement/article-pA57.pdf#page=2)
describes a constant initial penalty and intensity-dependent dissipation.
It gives no rule for which intensity to pass in this case, or how to
compute the subsequent decay.

**Correction to the range stated beside Eq. 4.** With the printed Eq. 6
parameters the extrema are `±3√3/4` (about ±1.299), beyond the ±1 in the
prose. The derivative below gives both extrema. At full capacity and
20:00 with the initial phase, raw intensity is **−0.714471 units/min**.
Using that value would deplete the reservoir during sleep and make the
magnitude of inertia grow with time awake. I found an upper cap only.
The bounds calculation refuses nonpositive rates outside the delay.
The separate eight-hour arithmetic check below flags violations and
continues the printed reservoir equation. Neither passes a nonpositive
intensity to Eq. 5 or supplies a floor, substitute intensity or decay rule.

### Which phase algorithm?

The [earlier patent, Table 1 and Figure 15](https://patents.google.com/patent/US6579233B2/en)
describes an example based on the midpoints of the three most recent
eligible wake periods. Equation 1b weights the latest midpoint by the
duration in minutes divided by 120, with a minimum weight of one. The two
earlier weights are 0.67 and 0.33. Adding three hours gives the target.
The phase moves toward it at up to one hour per 1,440 minutes for a
delay or 2,160 minutes for an advance, tapering inside one hour.

| Quantity | Patent example | [2004 paper, equations 3 and 6](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=3) |
| --- | ---: | ---: |
| Initial 24-hour phase | 17:00 | 18:00 |
| Feedback per minute | 0.0026243 | 0.0026564 |

The [2004 phase discussion, p. 5](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=5)
confirms that a running average of when the subject is awake, relative
to a reference zone, drives a new target. Travel takes about 1.5 days
per hour of advance and one day per hour of delay. FAST uses location
and sunlight to distinguish shift work, which can take up to 2.6 times
as long. These are approximate speeds. The paper does not give the
history initialization, eligible periods, weights, target offset or
minute-by-minute update.

There is a more specific [FAST interface patent application, Table 1 and
¶¶0174–0178](https://patents.google.com/patent/US20030018242A1/en).
It describes optional time multipliers of 1, 1.5, 2 and 2.67 based on
the fraction of sleep in daylight adjusted for available darkness.
Its defaults still match the patent column above. Neither the paper nor
the [authors’ technical overview, p. 9](https://www.saftefast.com/_files/ugd/c8faa9_5015f3e812154cd4a7afcb667ea4b449.pdf#page=9)
identifies that table or the earlier midpoint algorithm as the exact 2004
rule. The script uses neither.

### A check that avoids guessing the sleep rules

For a fixed phase of 18:00, write `x = 2π(T − 18)/24` with local hour
`T`. Equation 6 reduces to `c = cos(x) + 0.5 sin(2x)`. Its derivative
with respect to x factors as `(1 + sin(x))(1 − 2 sin(x))`. The maximum
is at 20:00, as described in the paper, and the minimum is at 04:00.
At noon the slope is zero without reversing. The oscillator alone
does not produce two peaks.

One can check the interaction with continuous wake without assuming how
the preceding sleep was scored. Start with a full reservoir at 07:00,
hold phase fixed, and restrict the calculation to after the two-hour
inertia window. For `m` minutes awake, substitute `d = 0.5m/2880` and
`T = 7 + m/60` in [equations 1, 6–8](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=5).
Compare each interior value of `100(1 − d) + (7 + 5d)c` to its neighbors
through minute 960.

| Grid | First maximum | Minimum between peaks | Second maximum |
| --- | --- | --- | --- |
| One minute | 09:25 | 14:30 | 19:13 |
| Five minutes | 09:25 | 14:30 | 19:15 |

This illustrates how declining reserves can turn a flat part of the
oscillator into an afternoon dip. These are local extrema in one
constructed waking interval. The [authors' Figure 5](https://www.saftefast.com/_files/ugd/c8faa9_5015f3e812154cd4a7afcb667ea4b449.pdf#page=11)
shows the same ordering. The exercise does not reproduce their starting
conditions, establish personal event times or apply the app's threshold.

### Can we reproduce the day-seven minimum?

**No unique reproduction.** [“Equilibrium states”, p. 6](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=6)
reports about 64% on day seven with four hours of sleep per day.
[Hursh et al., SAE 2004-01-2151, pp. 6–7](https://www.saftefast.com/_files/ugd/c8faa9_268da50d76e046899749eaae105d4f7e.pdf#page=7)
repeats the result. Neither passage specifies the four-hour window,
initial reservoir and wake history, phase trajectory, day boundary or
sampling of the minimum. The 19:00 acrophase and 23:00 start in Fig. 3
of the first paper belong to total deprivation. [Patent Fig. 10](https://patents.google.com/patent/US6579233B2/en)
uses one eight-hour night then six four-hour nights starting at midnight
and reports about **60%**. Importing that schedule would conflate examples.

Run the standalone [Python check](../Packages/SleepScience/Verification/check_safte.py)
from the repository root. It uses only the standard library.

```sh
python3 Packages/SleepScience/Verification/check_safte.py
```

Twenty hours awake cost **600 units**. At equilibrium, a single four-hour
bout must replace them in 235 active minutes, averaging **2.553191 units/min**.
The 4.4 cap permits this. That balance alone cannot determine effectiveness.

For a conditional check, count seven consecutive four-hour bouts each
followed by 20 hours awake. Use the rate at each minute’s start and inspect
waking minutes 0–1199 after bout seven. Restrict the calculation to paths
within capacity with positive intensity after the delay and at waking.
These conventions define the check. The authors’ exact run is unknown.

| Check | Day-seven waking minimum, rounded |
| --- | --- |
| Allow any phase at each minute within the Eq. 6 range | Outer bounds of 32.379% to 76.252% |
| Hold phase at 18:00 and repeat each of 1,440 possible sleep starts | Lower bounds range from 46.357% to 63.297%. Upper bounds range from 48.325% to 65.044%. |

**How to read the bounds.** At the first wake, bound the reservoir below
by restoring from empty and above by full capacity. Carry both limits
forward. A minute of restoration preserves order in the starting level
(slope `1 − 0.0026564` or 1 at the cap), and greater `c` reduces restoration.
Without phase information, use opposite oscillator extremes for sleep
and wake. Allow the full five-point penalty throughout the inertia window
for the lower bound. Even the final waking sample bounds the minimum
from above. The extremes need not be attainable together.

For the fixed-phase check, evaluate intensity at the wake boundary and
use Eq. 5 through minute 120. At fixed clock times a fuller reservoir
raises effectiveness and reduces the intensity driving inertia, so the
two initial limits also bracket each minimum. Report all starts together.
No time, phase or parameter was selected by proximity to 64%. The number
falls inside the outer bounds, which establishes neither the original
inputs nor agreement with the authors’ curve.

### Two-hour restriction and daytime sleep

The same script checks the other examples on [p. 6, “Progressive sleep
debt” and “Sleep timing”](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf#page=6).
For these comparisons alone, start **at the first wake** with 2880 units,
hold phase at 18:00, then repeat the same clock schedule. Day seven is
the seventh waking interval, after six sleep bouts. Sample each waking
minute from wake up to but excluding bedtime. The paper does not specify
this initialization or the day for the eight-hour comparison.

| Daily sleep | Paper minimum | Calculated minimum |
| --- | --- | --- |
| 2 hours, start unspecified | About 19% on day seven | 11.475% to 27.212% over all 1,440 starts. Midnight gives 23.868% and 23:00 gives 26.903%. |
| 12:00–20:00 | About 66% near 05:00 | 69.169% at 04:51 |
| 00:00–08:00 | 86% for normal sleep | 83.395% at 23:59 |
| 23:00–07:00 | Same comparison | 87.412% at 22:59 |

The two-hour schedule can restore at most `115 × 4.4 = 506` of the 660
units lost each day. The decline is consistent with the paper, but the
range cannot verify 19%. Both normal schedules are comparisons. Page 4
mentions midnight to 08:00, while page 6 leaves “normal” unspecified.

The eight-hour rows show **literal arithmetic**. During the first noon
bout SI turns negative at 18:37. The first 23:00 bout exceeds capacity in
the minute starting 06:59. The script flags each and continues Eqs. 2–4
without imposing a floor or clamping the reservoir. It computes inertia
only for the seventh waking interval, whose boundary intensity is positive.
Inertia does not feed back into the reservoir. The noon timing is close,
but the level differs by about 3.2 points. None is a verified reproduction, and
none became one in December: what changed is that the model now runs with its
gaps labelled rather than waiting for a reproduction that its sources do not
allow.

### Implemented, December 22, 2026

**The hold is lifted, by filling the gaps rather than closing them.** The three
things the primary sources do not settle — nonpositive intensity, inertia at a
zero rate, and the phase update — are now labelled best estimates under
[SCIENCE.md section 1.1](SCIENCE.md#11-how-a-number-is-chosen-accuracy-first),
each with a switch that restores the printed behaviour, each in the register,
and each derived in [SCIENCE.md 4.1.1](SCIENCE.md#411-the-original-model-as-implemented-and-the-three-gaps).
`SAFTEModel` runs the original equations; nothing it produces is shown.

**Two independent implementations agree.** The Swift model and
`check_safte_model.py`, which transcribes equations 1–8 from the paper rather
than from the code, match on all 48 numbers of the report.

```sh
swift run --package-path Packages/SleepScience sleep-curve --safte
swift run --package-path Packages/SleepScience sleep-curve --safte \
  | python3 -I Packages/SleepScience/Verification/check_safte_model.py
```

**The zone set, which is why this model was wanted.** On the regular preset the
model's own equations put turning points where the December 18 hand check put
them, now through the full simulation rather than a constructed waking interval:

| Preset | Morning peak | Afternoon dip | Evening peak |
| --- | --- | --- | --- |
| 8 h from 23:00 | 96.501 at 09:25 | 93.117 at 14:30 | 96.798 at 19:13 |
| 14 nights of 6 h | 92.182 at 09:28 | 88.853 at 14:28 | 92.775 at 19:15 |

Effectiveness in percent of a rested baseline. The dip is about 3.4 points deep
on a regular schedule and arrives earlier, and deeper relative to the day, under
restriction. No other model in this package produces it: the three-process
model's 12-hour term only flattens the afternoon, and the unified model's
five-harmonic term has exactly two turning points a day.

**What it does not do: accumulate for weeks.** Noon on each night of the short
preset, from a settled eight-hour routine into a fortnight of six-hour nights:

| Night | 0 | 1 | 2 | 3 | 4 | 7 | 14 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Effectiveness | 94.792 | 92.170 | 91.150 | 90.754 | 90.599 | 90.507 | 90.501 |

Nine tenths of the 4.3-point fall lands in the first three nights, because the
reservoir's own feedback balances the nightly loss within about a week's time
constant. McCauley 2013 and the unified model of performance both keep
worsening through the second week, which is the behaviour the owner's "short
nights" card rests on. **A model swap would therefore lose something**: SAFTE
gives the shape of the day, the other two give the shape of the fortnight.
Whichever is chosen, that trade is the decision, and it is the owner's.

**What the first estimate is worth, measured.** The difference between the
bounded form and the printed equations, over a full day and night of each
preset, sampled every five minutes:

| Preset | Largest difference | Printed form's highest reservoir |
| --- | ---: | ---: |
| regular | 0.016 points | 100.014% of capacity |
| 14 nights of 6 h | 0.000 points | 95.710% |
| one night missed | 0.016 points | 100.014% |
| 14 nights from 01:00 | no comparison: the printed equations give no phase rule | — |

So on an ordinary schedule the estimate is worth a sixtieth of a point: it
exists to keep the equations inside their meaning, not to change predictions.
The register's range of up to 1.5 points an hour is the worst case for someone
sleeping at a full reservoir, which these presets never do for long.

### Still open

A primary specification for the original model's nonpositive intensity and
phase updates would replace two of the three estimates with published rules;
the estimates say so and can be switched off. The paper's worked examples still
cannot be reproduced uniquely, because their inputs are unstated, so there is no
golden test — the bounds checks above stand in place of one. Effectiveness stays
separate from v1 alertness: a threshold of 7 and a prominence of 0.3 on the v1
scale have no established equivalent in effectiveness points, so the comparison
report and the owner's choice of model remain open.

## Parameter audit

Checked `Sources/SleepScience/Parameters.swift` against the following
primary texts. Values are on the alertness scale unless otherwise specified.

- [Åkerstedt, Folkard & Portin 2004, A76–78](https://cdn.craft.cloud/ca2895c5-8327-4824-8f06-e3438db1d6b7/assets/1.-Three-Process-Model-of-Alertness-Akerstedt-Folkard-Portin-2004.pdf#page=2) (A04).
- [Åkerstedt et al. 2008, abstract and Table 1](https://fatiguemanagersnetwork.org/wp-content/uploads/Akerstedt-et-al2008_Sleep-Deprivation-and-Cumulative-Sleepiness-in-Model-Alertness-Regulation.pdf) (A08).
- [Ingre et al. 2014, Table 2 and Eqs. 1.1–1.8](https://journals.plos.org/plosone/article/file?id=10.1371/journal.pone.0108679&type=printable#page=5) (I14), also the [results before Fig. 6 and discussion](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679).
- [Åkerstedt Miley, Kecklund & Åkerstedt 2016, Methods](https://link.springer.com/content/pdf/10.1007/s41105-016-0048-8.pdf#page=2) (M16).

“Confirmed” for a switch means the specified configuration occurs in the
paper. Choosing that configuration for v1 is a project decision.

| Field | Value | Verdict | Primary check |
| --- | ---: | --- | --- |
| `upperAsymptote` | 14.3 | Confirmed | A04 A76, I14 ha |
| `lowerAsymptote` | 2.4 | Confirmed | A04 A76, I14 la |
| `wakeDecayRate` | −0.0353/h | Confirmed | A04 A76, I14 d, 1.1 |
| `recoveryDefinitionStart` | 7.96 | Confirmed | A04 A76 retiring, I14 definition of g |
| `recoveryDefinitionEnd` | 14.0 | Confirmed | A04 A76 waking, I14 definition of g |
| `brakePoint` | 12.2 | Confirmed | A08 optimum and I14 bl, 1.3–1.5. A04 used 12.5. |
| `brakeEnabled` | true | Confirmed | I14 models 5c and 6d. Eq. 1.2 gives the unbraked alternative. |
| `circadianMesor` | 0 | Confirmed | I14 Cm, 1.7 |
| `circadianAmplitude` | 2.5 | Confirmed | A04 A76, I14 Ca, 1.7 |
| `defaultAcrophaseHours` | 16.8 h | Confirmed | I14 p, 1.7 |
| `ultradianMesor` | −0.5 | Confirmed | I14 Um, 1.8 |
| `ultradianAmplitude` | 0.5 | Confirmed | A04 A77, I14 Ua, 1.8 |
| `ultradianPhaseOffsetHours` | 3 h | Confirmed | I14 1.8 uses tod − p − 3. A04 A76–77 negates the cosine and shifts the other way by 3 h, equivalent for a 12 h period. |
| `includeSleepInertia` | false | Confirmed | A04 A76–77 excludes W, I14 5c and 6d omit W. |
| `inertiaMagnitude` | −5.72 | Confirmed | I14 Wc, 1.6. A04 prints 5.7. |
| `inertiaDecayRate` | −1.51/h | Confirmed | I14 Wd, 1.6. See comment error below. |
| `sleepinessThreshold` | 7 | Confirmed | A04 A77, slow eye movements |
| `scaleMinimum` | 1 | Confirmed | A04 A77, usual 1–21 range |
| `published` | defaults | Confirmed | I14 5c, braked S + C + U at the default phase |
| `typeAdjusted.ultradianMesor` | 0 | Confirmed | I14 6d omits all of U |
| `typeAdjusted.ultradianAmplitude` | 0 | Confirmed | I14 6d. Offset remains stored but cannot contribute. |
| `morning.phaseHours` | 14.61 h | Confirmed | I14 before Fig. 6 |
| `intermediate.phaseHours` | 15.28 h | Confirmed | I14 before Fig. 6 |
| `evening.phaseHours` | 15.95 h | Confirmed | I14 before Fig. 6 |
| `extremeEvening.phaseHours` | 16.62 h | Confirmed | I14 before Fig. 6. No extreme morning estimate. |
| `SleepinessScale.range` | 1…9 | Confirmed | M16 version B |
| `SleepinessScale.recallInterval` | 5 × 60 s | Confirmed | M16 preceding five minutes |

The rate function also checks out. A04 A78 gives an 8 h default and
adjusts recovery to habitual duration. Substitution into I14 gives
`ln((14.3 − 14.0)/(14.3 − 7.96))/8 = −0.3813564466` per hour.
I14 prints approximately −0.3813. Table 2 confirms log likelihoods of
−10074.5 for 6d and −10083.5 for 6c with U. Phase selection is separate
from turning U off.

**Wrong in the commentary.** The claimed equality for the A04 inertia
rate fails. `1.51 / ln(10) = 0.6557846677`, whereas A04 A76 prints
0.65692 in an expression using e. Multiplication by ln(10) would give
1.5126142, which rounds to 1.51, but the text does not establish that
conversion. A04's explicit statement about excluding W appears on A77.
Keep the I14 values together. No parameter or code changed.

**Could not check** the additional Åkerstedt & Folkard 1995 chapter
citation for the threshold. The [publisher's book listing](https://pul.univ-lyon2.fr/product/show/9782729705138/vigilance-et-transports)
does not establish the value. A04 independently specifies it.

## 2013 candidates for sustained restriction

The test here is whether a reader can compute a specified schedule and
compare it to an independently published **prediction**. Raw observations,
fit statistics and a claim that one schedule is worse are different tests.
Both papers predict group performance in lapses on a psychomotor vigilance
task (PVT). Higher means worse. Neither gives a conversion to v1 alertness,
its threshold or an energy percentage.

### McCauley 2013

**Reproduced on December 22, within the rounding of the printed parameters.**
The [results](#mccauley-results) follow the inputs. Use [McCauley et al.,
Sleep 36, 1987–1997, including the supplement](https://www.cceb.upenn.edu/uep/assets/user-content/documents/McCaulyetal.2013.pdf)
([DOI](https://doi.org/10.5665/sleep.3246)). The input is scheduled time
in bed (TIB), in hours on a fixed clock. The response is expected lapses
(reactions over 500 ms) on a 10-minute PVT during wakefulness.

- [Table 1, Eqs. 2–7](https://www.cceb.upenn.edu/uep/assets/user-content/documents/McCaulyetal.2013.pdf#page=2) gives continuous states p (lapses),
  u (slow modulation) and κ (circadian amplitude). With the appropriate
  wake or sleep coefficients, p′ = α(p + βu) + g. The wake and sleep
  branches have u′ = ηu and u′ = ηu + 1 respectively. Use
  g = κ[sin(2π(t − φ)/24) + μ] with the extra **+ αs βs / ηs** during
  sleep. κ grows logistically while awake and decays exponentially in bed.
  Eq. 1 and its five harmonics belong to the earlier model.
- [Table 2](https://www.cceb.upenn.edu/uep/assets/user-content/documents/McCaulyetal.2013.pdf#page=4) gives all nine estimates. In wake/sleep order
  α = (−0.028, −0.26), β = −0.26 for both, ηw = 0.0074,
  μ = (0.33, −1.5), φ = 21.2 h, λ = (0.49, −0.49), ξ = 1.09.
  Eq. 4 and the specified fraction Ac = 0.84 give ηs = −0.03885/h.
  The corresponding threshold is 20.16 h awake per 24 h (about 20.2 h).
- [Supplement §3, S10–S13](https://www.cceb.upenn.edu/uep/assets/user-content/documents/McCaulyetal.2013.pdf#page=12) starts at the repeating
  baseline's scheduled awakening. S13 fixes the positive κ solution.
  Over that cycle p and u follow an affine map. Solving for its fixed
  point is equivalent to S10. No arbitrary number of baseline days is
  required.
- [Study A1](https://www.cceb.upenn.edu/uep/assets/user-content/documents/McCaulyetal.2013.pdf#page=3) and [Fig. 1, lower left](https://www.cceb.upenn.edu/uep/assets/user-content/documents/McCaulyetal.2013.pdf#page=5)
  give 88 h awake starting at 07:30 after 8 h nightly TIB. Use the
  prediction series, tested every two hours with the first two bouts
  omitted. [Fig. 6](https://www.cceb.upenn.edu/uep/assets/user-content/documents/McCaulyetal.2013.pdf#page=9) has the same 23:30–07:30 baseline,
  then repeated 03:30–07:30 or 15:30–19:30 TIB. Its first two sleep bars
  start on day 1, after 20 or 32 h awake respectively. Use the colored
  waking curves separately from the averaging dots. The fixed phase
  assumption is explicit.

These are plot-level checks. The rounded coefficients and plots do not
supply machine-precision predictions or the underlying calibration data.
The authors discuss TIB versus measured sleep on p. 1993 and explicitly
exclude travel with circadian shifts on p. 1995. Passing a laboratory
schedule check would leave both problems open for phone tracking.

#### McCauley results

`python3 -I Packages/SleepScience/Verification/check_mccauley.py` runs every
check here in about a second.

- **With the printed parameters** all 19 readings from Fig. 1 (left) and
  Fig. 6 come out 0.2–0.6 lapses too high, by a share that is never above 6%.
- **The gap is rounding.** Moving each parameter by less than half a unit of
  its last printed digit moves these results by up to 1.7 lapses in total, most
  of it from Ac. One such set matches all 19 readings within 0.06. Chosen on
  those alone, it then matches 48 readings it had not seen, Fig. 1 (right):
  14 nights of 4, 6 or 8 h and two recovery nights, all within 0.19.
  The set only shows that the equations and their use here are right. It is
  not a better estimate, and the app uses the printed values.
- **A second implementation** in Swift, `McCauleyModel`, gives the same
  baseline state to within 0.00001 and passes the same figures.

**Beside the app's model** (`sleep-curve --lapses`, invented nights). The two
scales have no published conversion, so only times and directions compare.

| Schedule | App's highest point | Fewest lapses | Most lapses before evening |
| --- | --- | --- | --- |
| Regular, 23:00–07:00 | 16:40 | 19:00 (3.78), and 3.81 at waking | 13:10 (4.74) |
| 14 nights of 6 h from 01:00 | 17:55 | 19:00 (6.97) | 12:05 (8.69) |
| 8 h from 01:00 | 18:40 | 4.20 at waking, then 18:55 (4.50) | 14:30 (4.87) |

At noon over 14 six-hour nights the app's A falls from 11.95 to 10.89 by night
six and stays there. Lapses go from 4.68 to 7.21 by then and to 8.69 by night
14. The laboratory groups in Fig. 1 (top) also keep worsening. This is the
weakness SCIENCE.md section 4 describes, and what this model was built for.

**Why it doesn't replace the app's curve.**

- A rested day moves by about one lapse before the evening. The model misses
  the group averages of studies B1–B3 by 2.29 (p. 1992). Its midday low and
  evening high are real features of the equations, but far too small to
  announce as times of day. The best value, at waking, rests on no data: the
  first tests after waking were left out because of sleep inertia.
- There is no published conversion to alertness or to a percentage, and no
  setting for sleep need or for a morning or evening type.
- Two weeks of history aren't enough. After 14 six-hour nights the result is
  0.9 lapses higher if the 14 nights before them were six hours too.

**What it can support** is a comparison. On p. 1993 the authors say not to read
its output as absolute impairment, and on p. 1995 to use it to compare schedules.
The difference from eight hours in bed each night, averaged 2–14 h after waking
as in Fig. 6, hardly depends on the usual wake time:

| Up at | After 1 night of 6 h | 7 nights | 14 nights | 14 nights of 7 h | 7 of 6 h, then 7 of 8 h |
| --- | ---: | ---: | ---: | ---: | ---: |
| 06:00 | 0.49 | 2.42 | 3.64 | 1.37 | 0.65 |
| 07:30 | 0.45 | 2.38 | 3.60 | 1.36 | 0.65 |
| 12:00 | 0.68 | 2.74 | 3.96 | 1.59 | 0.65 |

That difference is the block in Patterns ([SCIENCE.md section 4.2](SCIENCE.md#42-repeated-short-nights-mccauley-2013)).
Nothing here tests it on the owner or on phone estimates of time in bed.

### Rajdev 2013

**Equations available, reproduction on hold.** [Rajdev et al., J Theor
Biol 331, 66–77](https://bhsai.org/pubs/Rajdev_2013_A_Unified_Mathematical_Model.pdf) ([DOI](https://doi.org/10.1016/j.jtbi.2013.04.013)).
There is a full fitted row for Study A, but I could not establish a
consistent worked prediction from the printed inputs.

- [Eqs. 1a, 2, 3 and 5–6, pp. 68–69](https://bhsai.org/pubs/Rajdev_2013_A_Unified_Mathematical_Model.pdf#page=3) specify the
  unified model. Debt tends towards 1 while awake and −2 in bed with
  time constant τLA. L = U × Debt. S approaches U while awake and follows
  the moving L during sleep. The lapse count is S + κC, where C sums five
  sines using t **plus** φ and amplitudes (0.97, 0.22, 0.07, 0.03, 0.001).
  Eq. 4 is a different model. This debt is dimensionless and distinct
  from the app's ledger.
- [Fig. 1 and §2.3](https://bhsai.org/pubs/Rajdev_2013_A_Unified_Mathematical_Model.pdf#page=4) give L/U of 55.7% for restriction
  and 45.2% after 64 h awake. They do not specify the simulation's
  time constants. The nearby 120 h is an illustration for an 8 h sleep
  schedule. Even using that illustration from L(0) = 0 would yield
  1 − exp(−64/120) = 41.3%. The later Study A fit gives 48.1%.
  Neither identifies Fig. 1's inputs. Do not invert the target to set τLA.
- [Study A and Fig. 2](https://bhsai.org/pubs/Rajdev_2013_A_Unified_Mathematical_Model.pdf#page=5), [Table 1](https://bhsai.org/pubs/Rajdev_2013_A_Unified_Mathematical_Model.pdf#page=6).
  The unified row gives τs = 1 h, τw = 40 h, τLA = 4.06 days,
  S(0) = L(0) = 0, U = 24.12, φ = 2.02 h and κ = 4.13.
  Waking is at 07:00. The first 3 h TIB starts 21 h later. The paper
  calls the period approximately 24 h and does not explicitly anchor
  Eq. 2's clock to the plotted start. For a 24 h cycle the first wake
  branch alone gives S = 24.12(1 − exp(−21/40)) = 9.852. Evaluating
  S + 4.13 C(t) at elapsed t = 21 gives 8.08 lapses, or at clock
  t = 28 gives 13.57. The purple line at the leading edge of the first
  narrow sleep bar is about 12.5. These are diagnostic substitutions,
  not a choice of origin. No sleep update, fit or phase search is
  involved. The 233 observations needed to check the reported RMSE
  are not tabulated.
- [Study B, Table 2](https://bhsai.org/pubs/Rajdev_2013_A_Unified_Mathematical_Model.pdf#page=8) lists homeostatic parameters
  without all of S(0), κ and φ. [Study C, p. 74](https://bhsai.org/pubs/Rajdev_2013_A_Unified_Mathematical_Model.pdf#page=9)
  gives U = 10.98 in the prose versus 15.73 in Table 3 for both groups.
  Also 0.81 / 10.98 ≈ 0.074 and 0.81 / 15.73 ≈ 0.051 differ from
  the stated initial debt of 0.06. The two groups' common forcing
  cancels in Eq. 5b. Exactly seven days with τLA = 9.90 days would
  reduce their difference to 3.31 exp(−7/9.90) = 1.63 lapses. The paper
  gives 1.55 after restriction, so the precise endpoint matters too.

A primary clarification of the phase origin and sampling, with a matched
parameter set and time-stamped predictions for one protocol, would let
us retry. I found no correction resolving the discrepancies. No constants
were imported from later versions.

### Unified model of performance, 2016

**Reproduced, and implemented, December 22, 2026.** This is the successor to the Rajdev 2013
row above, from the same laboratory, and it answers what blocked that one:
the later papers print a complete parameter set with standard errors, state
the phase convention, and add the missing lower bound on the debt term.
Specified in `docs/SCIENCE.md` section 4.3.

- Sleep and the debt term: ["A unified model of performance: validation of its
  predictions across different sleep/wake schedules", *Sleep* 2016;39(1):249–262](https://doi.org/10.5665/sleep.5358),
  equations 1–5b and Table 2.
- Caffeine: ["A unified model of performance for predicting the effects of sleep
  and caffeine", *Sleep* 2016;39(10):1827–1841](https://doi.org/10.5665/sleep.6164),
  equations 1–6b and Table 3, which is the parameter set the app uses. This is
  the paper already listed under "Caffeine models and dose" below.

What the second paper adds to the first, and why it is the one to follow:
`L` is held at or above `−0.11U`, so banked sleep cannot drive predicted
performance arbitrarily far below the rested level. Without that floor the
earlier study-T1 fit sits at `L0 = −4.96` lapses, below the floor itself.

**Two independent implementations agree.** `UnifiedPerformanceModel` steps
the states piecewise-analytically, using the closed-form solution of each
first-order equation across a segment. `check_ump.py` integrates the same
equations with fourth-order Runge–Kutta and shares no code with the app.
They agree to three decimals on every number in the report.

```sh
swift run --package-path Packages/SleepScience sleep-curve --ump
swift run --package-path Packages/SleepScience sleep-curve --ump \
  | python3 -I Packages/SleepScience/Verification/check_ump.py
```

The second command prints `All checks matched the app's report.`

| Preset | At waking | At bedtime | Best | Worst | Debt at waking |
| --- | ---: | ---: | ---: | ---: | ---: |
| 8 h, 23:00–07:00 | 1.198 | 7.668 at 23:00 | 0.298 at 14:30 | 7.668 | −0.048 |
| 6 h for a fortnight | 5.470 | 12.420 at 01:00 | 3.795 at 15:30 | 12.420 | +0.175 |
| One night missed | 9.649 | 13.333 at 23:00 | 7.127 at 16:30 | 13.333 | +0.092 |
| 8 h, 01:00–09:00 | 0.083 | 9.105 at 01:00 | −0.473 at 14:20 | 9.105 | −0.046 |

Lapses on a 10-minute reaction test, group average, from a settled routine
of the same schedule. Compare within a row or a column, never across the
table to a real person: the papers add a per-study constant δ before
comparing their output with data, which is why the last row's best moment
is a negative count. The app shows none of these figures.

**Restriction keeps biting, which is the point.** Noon on each day of six
hours in bed, starting from a settled eight-hour routine:

| Night | 0 | 1 | 2 | 4 | 7 | 10 | 14 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Lapses at noon | 0.578 | 1.302 | 1.788 | 2.564 | 3.382 | 3.915 | 4.348 |
| With 200 mg at 08:00 | 0.366 | 0.825 | 1.133 | 1.625 | 2.143 | 2.481 | 2.756 |

The seven-day time constant on the debt term is what makes the second week
still worsen; v1's two-process homeostat has flattened out by about night
five. That difference is the whole reason for implementing it.

**Caffeine, as a multiplier on predicted lapses.** `gPD` below 1 is an
improvement. Hours are counted from a swallowed dose:

| Hours | 100 mg | 200 mg | 400 mg | 600 mg |
| --- | ---: | ---: | ---: | ---: |
| 0.5 | 0.640 | 0.466 | 0.298 | 0.217 |
| 1.0 | 0.603 | 0.422 | 0.256 | 0.179 |
| 2.0 | 0.659 | 0.468 | 0.276 | 0.186 |
| 4.0 | 0.811 | 0.634 | 0.382 | 0.243 |
| 8.0 | 0.958 | 0.877 | 0.631 | 0.402 |

The strongest moment of a 200 mg dose is 0.422 at 1.03 hours, matching the
analytic `ln(ka/kc)/(ka − kc)` to the minute the grid allows. Gum peaks
sooner, as its faster absorption requires. Doses compound multiplicatively,
and the same dose helps more after 23 hours awake than after 11, because
the factor multiplies a larger number.

**What this does not establish.** The doses were capsules and gum, 100–600 mg,
in young adults under military study conditions; a cup of coffee is an
unknown dose. Scheduled time in bed is the input, not detected sleep.
The mean-response-time parameters are implemented and agree between the
two implementations, but nothing checks them against published output.
No fit to the owner's data has been attempted, and no mapping from lapses
to this app's alertness scale exists in either paper.

## Accuracy audit · December 22, 2026

A review of every number the app produces, asking one question of each: is this
the most accurate value available for this person, and if not, what is it worth?
Ranked by what each is worth. The owner's own figures are in
`private-sleep/analysis/NOTES.md`; only the sizes of the effects are here.

| # | What is wrong | What it is worth | State |
| --- | --- | --- | --- |
| 1 | The body clock comes from a four-option question and ignores the recorded sleep timing | On a real 11-night history, the two routes put the daily peak **4 h 30 min** apart | Found, measured, **not changed**: no data can settle it yet. Check-in prompts were built that evening to collect it |
| 2 | Time in bed is counted as time asleep, against a need that means sleep | About **a seventh of the time in bed, every night**; on a real history the debt more than doubles | [SCIENCE.md 3.2](SCIENCE.md#32-estimated-time-asleep-2026-12-22). **Fixed**: the owner switched it on |
| 3 | A night with no data: the model assumes a night at target, the ledger assumes nothing | The whole gap between target and usual night, on every day the phone misses | [SCIENCE.md 3.3](SCIENCE.md#33-a-night-nobody-knows-2026-12-22). **Fixed**: the owner switched it on |
| 4 | Detection misses wakings in the night and can end a night late | One missed waking and one late wake in the four newest nights | Found. Needs a motion export to diagnose |
| 5 | A whole night can vanish and the debt does not move | One of the four newest nights stored nothing at all | Item 3 covers the debt; the detection half is M7 item 2 |
| 6 | Sleep need is a fixed default, and it sets the recovery rate as well as the target | Unknown until their own long nights are examined | M7 item 7 |
| 7 | Grogginess is not in the curve at all, so the day peaks at the moment of waking | Up to 5 effectiveness points in SAFTE's terms, for the first two hours | M7 item 3; SAFTE now supplies a shape |

### 1. The body clock: an answer against a history

The app takes the circadian phase from the rated morning-or-evening question
when it has one, and only falls back to the mid-sleep heuristic when it does
not. For a person whose recorded mid-sleep is much later than the average
member of their rated group, these disagree sharply: on one real history the
rated type put the daily peak in the early afternoon and the person's own
recorded timing put it in the early evening, **4 h 30 min apart**. The whole
four-option question spans only 2 h of phase (14.61 to 16.62 h), so no answer
available to them could have reached the later figure.

This inverts the ladder in [SCIENCE.md 1.1](SCIENCE.md#11-how-a-number-is-chosen-accuracy-first),
which puts a person's own data above a group average about them. It is not a
simple fix, for two reasons.

- **The two numbers are not on one scale.** Ingre's type phases come from
  model 6d, which drops the 12 h term; the 16.8 h default that the mid-sleep
  heuristic shifts belongs to the model that keeps it. Adding them, or
  swapping one for the other, is not a like-for-like change. Comparing the
  curves they produce is.
- **The heuristic's 1:1 slope is too strong.** Dim-light melatonin onset
  against mid-sleep on free days gives r = 0.68 in
  [one sample](https://epub.ub.uni-muenchen.de/58750/1/Kantermann_Comparing_the_morningness-eveningness_questionnaire.pdf)
  and r = 0.32 in
  [another](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC8293076/), with a
  standardised beta of about 0.51 for mid-sleep as a predictor. Mid-sleep is
  shaped by what a person chooses to do; the body clock is shaped by period
  and light. A shift of one hour in mid-sleep is worth less than an hour of
  phase, and how much less is not settled.

So the honest position is that the app cannot tell which is right for a given
person, and the way to find out is the one the app already has and has never
used: check-ins. Rating alertness two or three times a day for a fortnight
would separate a peak at 14:00 from a peak at 18:30 easily. This is the
strongest argument for M7 item 11, and it should be put to the owner that way.

### 2. Time in bed is not time asleep

Derived in [SCIENCE.md 3.2](SCIENCE.md#32-estimated-time-asleep-2026-12-22)
from [Boulos et al. 2019](https://www.thelancet.com/journals/lanres/article/PIIS2213-2600(19)30057-8/fulltext),
169 polysomnography studies of 5273 healthy adults: pooled sleep efficiency
85.7% (84.8–86.6), onset latency 15.4 min (14.2–16.7), wake after sleep onset
48.2 min (43.8–52.6); for 18–34, 89.0%, 14.3 min and 32.1 min.

The owner chose on 2026-12-22 to have both this and item 3 applied, after
seeing what each does to their own debt. `SleepEstimates.live` is what the app
passes; `.off` stays the default everywhere else, so every research tool and
McCauley's model still reproduce published behaviour exactly.

Three things make this the clearest defect found. The need the app subtracts
from is stated in sleep, not in time in bed. The error is one-directional, so
it never averages out. And it is large: a seventh of every night, which is more
than the whole measured error of the detection rule at the wake end.

What makes it less than certain is the starting point rather than the ratio.
These are laboratory nights measured from lights out, while the app measures
a still phone, and the owner's own nights show that boundary landing on both
sides of getting into bed. The published phone literature puts timing error at
the same order: a phone-sensor study reported about ±35 min for bedtime and
±31 min for wake time
([Toss 'N' Turn](https://users.cs.utah.edu/~wiese/publications/tossnturn.pdf)),
and a four-app polysomnography comparison found time in bed the one measure
that agreed, with sleep-wake scoring unreliable
([Fino et al. 2020](https://onlinelibrary.wiley.com/doi/10.1111/jsr.12935)).
That is a useful calibration in both directions: it says this app's remaining
errors are of the same size as the field's, and that no phone method has
solved the problem it is being asked to solve.

### 4 and 5. What the newest nights showed

The four nights after the last check could not be judged at all: no RISE
screenshots, no stated times. The Mac's own power log judges three of them and
costs the owner nothing, since it is already on the machine and `pmset -g log`
only reads. Of those three, the starts were right — the app-use bound and rule
2 are working — and the remaining errors had moved elsewhere: one night the
Mac was in use twice in the middle of a period the app called sleep, and one
night the wake came at least 26 min late. A fourth night stored nothing at all.

So the failure mode has shifted. The work so far aimed at the start of the
night and fixed it; what is left is wakings in the night, late wakes, and
nights that vanish. The private notes hold the times.

**Vanished nights, December 25.** A motion export replayed privately showed a
cause. The phone sometimes reports one step in a five-minute slice while its
motion history says it never moved, and each one split the night until no piece
was long enough to count. The owner approved an exception for exactly that case
([SCIENCE.md 3.1](SCIENCE.md#31-phone-only-sources)). It fits the nights it was found
on, so it still has to be judged on new ones.

## Naps and daily context · December 21, 2026

### Timing and the limits of a nap timer

- [Dutheil et al. 2021](https://www.mdpi.com/1660-4601/18/19/10212)
  (DOI 10.3390/ijerph181910212, PMID 34639511, results and limitations).
  Across 11 studies and 381 participants, the pooled standardized difference
  for alertness was 0.29 (95% CI 0.10–0.48). The studies were largely lab
  comparisons with quiet controls, vulnerable to publication bias. Immediate
  results varied. This effect size cannot be converted to energy points.
- [Brooks & Lack 2006](https://pubmed.ncbi.nlm.nih.gov/16796222/)
  (DOI 10.1093/sleep/29.6.831, abstract). After restricted sleep, 24 healthy
  young adults tried four actual lengths of sleep and a control. Ten minutes
  gave early benefits, 20 showed delayed benefits, and 30 brought initial
  impairment. A clock cannot time ten minutes of actual sleep.
- [Leong et al. 2023](https://academic.oup.com/sleep/article/46/4/zsad025/7034889)
  (DOI 10.1093/sleep/zsad025, methods and results). Randomized within-person
  comparison in 32 young habitual short sleepers, with polysomnography.
  All three lengths improved some self-reports, only 30 minutes improved
  memory encoding, and 30 and 60 minutes produced some initial grogginess.
  Task, testing delay and prior sleep matter. Neither trial selects a
  personal best length or establishes a trigger threshold for this app.
- [Aritake-Okada et al. 2010](https://pubmed.ncbi.nlm.nih.gov/20674617/)
  (DOI 10.1016/j.neures.2010.07.2040, abstract). In 22 young men on a
  repeated nap protocol over 28 hours, reported sleep exceeded measured
  sleep on average, with time-dependent discrepancies. A constrained
  protocol and narrow population give no correction factor for our diary.

**Model review.** The existing three-process calculation integrates separate
sleep and wake segments. Moving a nap changes the trajectory, including when
a person is modelled as asleep. [Ingre et al. 2014](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
(DOI 10.1371/journal.pone.0108679, comparison of 5b–5d) found the
published inertia term worsened fit in an airline sample despite a
post-waking discrepancy. Keep W off, explain the omission and avoid
using the immediate rise to prescribe a nap. The existing
[parameter audit](#parameter-audit) identified an incorrect claimed
conversion in commentary. Correct the text only.

**Engineering decision.** Keep minutes without a time as an editable note
on a civil date. Guessing a position invents sleep onset and could double
count overlapping sleep. Debt is computed on merged intervals and skips
unknown nights. Leave notes out of both calculations. Given a reported
wake time, subtract elapsed minutes, show the interval before saving and
use the existing manual sleep path only for an isolated qualifying nap.
These checks protect the log. They do not validate recall.

### Can quiet rest establish sleep?

[Kanady, Drummond & Mednick](https://onlinelibrary.wiley.com/doi/10.1111/j.1365-2869.2010.00858.x)
(DOI 10.1111/j.1365-2869.2010.00858.x, PMID 20626612, abstract) compared
actigraphy against simultaneous polysomnography (PSG) for 30 nap and 27
rest participants. Across settings, nap-condition sleep sensitivity was
92–96% and wake specificity only 40–67%. Some settings overestimated total
sleep. High sensitivity can coexist with calling quiet wake sleep. These are
epoch results from a worn sensor. They supply no phone threshold.

[Fino et al.](https://pubmed.ncbi.nlm.nih.gov/31674096/) (DOI
10.1111/jsr.12935, PMID 31674096, abstract) compared four iPhone setups
against home PSG over two nights in 21 healthy people sleeping alone.
Time in bed correlated across all four. Sleep/wake results differed and
one system underestimated wake. These older overnight systems differ both
from their current versions and our phone-history detector. Together the
studies argue for testing against **awake rest**, especially with a phone
off the body. Neither validates our automatic nights or a nap classifier.

[De Zambotti et al. 2022](https://doi.org/10.1016/j.sleh.2022.02.006)
(PMID 35513978, [methods paper](https://www.research.unipd.it/retrieve/19d91f1c-d9c4-4f45-8b43-93aa3a28c082/2022_deZambotti_etal_sleepTech_rigorous_performance_SleepHealth.pdf))
distinguish agreement with a reference from general claims about a tracker.
For any future nap detector report false positives per observed awake-rest
period, missed reported naps, signed errors and absolute errors on matched
intervals, and coverage. Retain missing reference periods as unknown.
An optional diary can assess agreement with recall. Only suitable independent
sleep measurements can answer whether the person was physiologically asleep.
Do not turn a timer, a second app or a phone pickup into that reference.

### Activities and alertness

This was a targeted review of human studies, expanded from the saved leads.
It is not a systematic search. I distinguished subjective sleepiness,
perceived energy, performance on a particular task and subsequent sleep.
An acute effect on one outcome does not give us a coefficient on another.
A result from a measured exposure also needs an input the phone can observe.
Abstract-only findings below are limited to what the abstract reports.

#### Meals

- [Monk et al. 1996](https://pubmed.ncbi.nlm.nih.gov/8877121/)
  (DOI 10.3109/07420529609037076, abstract) replaced lunch with hourly
  liquid supplements. Five of twelve participants showed a clear vigilance
  dip and seven did not. Grouping on the observed dip in this small study
  supports neither a universal dip nor inference of meal time from it.
- [Reyner et al. 2012](https://pubmed.ncbi.nlm.nih.gov/22155490/)
  (DOI 10.1016/j.physbeh.2011.11.025, abstract) compared two lunches
  within 12 young men after a restricted night. The larger lunch increased
  simulated lane drifting and EEG signs of sleepiness during monotonous
  driving. Subjective sleepiness showed only a trend. Both energy content
  and macronutrient amounts differed. There was no significant interaction
  with time that could identify an onset or duration for an app adjustment.

A dip can occur without a distinct lunch and a meal can amplify some
outcomes. Preserve both possibilities. Record an optional relative size
and the time the person ate. An unspecified meal is distinct from a usual
one. No caloric conversion, guessed lunch, dip insertion or safety advice.

#### Movement and subsequent sleep

- [Bergouignan et al. 2016](https://link.springer.com/article/10.1186/s12966-016-0437-z)
  (DOI 10.1186/s12966-016-0437-z, methods and results) randomized the order
  of sitting, one 30-minute walk and six five-minute walks for 30 sedentary
  adults. Both walking conditions increased perceived energy. Only the
  distributed walks reduced end-of-day fatigue versus sitting. There was
  no significant cognitive test difference. This does not imply equivalent
  cognition or a general effect of all workouts.
- [Stutz, Eiholzer & Spengler 2019](https://link.springer.com/article/10.1007/s40279-018-1015-0)
  (DOI 10.1007/s40279-018-1015-0, review abstract) found little support for
  general sleep disruption in 23 studies of evening exercise. Vigorous
  effort close to bedtime was a possible exception. Moderator findings
  were sensitive to removing a single study.
- [Leota et al. 2025](https://pubmed.ncbi.nlm.nih.gov/40234380/)
  (DOI 10.1038/s41467-025-58271-x, indexed abstract) associated later,
  harder exercise with later sleep onset and shorter sleep in 14,689 active
  wearable users. Many nights improve precision within this selected sample.
  Self-selection, schedules, unmeasured exposures and device estimates
  still limit causal inference. Strain and relative timing differ from
  a tap labelled exercise.

The review and cohort ask different questions about a single bout and
naturally varying strain. Neither supplies a general workout penalty or an
evening cutoff. Show completed workouts as context, distinguish a manual
point from an interval, and never add workout duration to sleep pressure.

#### Caffeine models and dose

- [Kløve & Petersen 2025](https://pubmed.ncbi.nlm.nih.gov/40335666/)
  (DOI 10.1007/s00213-025-06775-1, abstract) pooled 31 attention trials
  with 1,455 participants. Standardized benefits were 0.27 for accuracy
  and 0.28 for reaction time, with different dose-response shapes. Neither
  is a change on the app's alertness scale.
- [Gardiner et al. 2023](https://eprints.leedsbeckett.ac.uk/id/eprint/9625/1/TheEffectOfCaffeineOnSubsequentSleepASystematicReviewAndMetaanalysisPV-WEAKLEY.pdf)
  (DOI 10.1016/j.smrv.2023.101764, PMID 36870101, review abstract) pooled
  24 studies and found 45 minutes less total sleep on average. Doses,
  timing and participants varied. Subtracting that mean from observed
  sleep would also count an effect already present in the sleep record.
- [Gardiner et al. 2025](https://academic.oup.com/sleep/article/48/4/zsae230/7815486)
  (DOI 10.1093/sleep/zsae230, methods, results and limitations) used
  placebo and 100 or 400 mg at 4, 8 or 12 hours before bed in a randomized
  crossover with partial home PSG and diaries. Among 23 male moderate
  users they detected disruption with 400 mg and no significant difference
  with 100 mg. Perception did not capture all objective changes. Small
  sample, single doses and the tested timings rule out a universal personal
  deadline or inference of no effect at the lower dose.
- [Ramakrishnan et al. 2016](https://pmc.ncbi.nlm.nih.gov/articles/PMC5020365/)
  (DOI 10.5665/sleep.6164, PMID 27397562, model and evaluation) combine
  a dose- and time-dependent multiplier with their own underlying model.
  They assessed group-average psychomotor vigilance lapses **and mean
  reaction time** across 14 conditions. The multiplier has no established
  interpretation when applied to our higher-is-better score or percentage.
- [Puckeridge et al. 2011](https://pubmed.ncbi.nlm.nih.gov/21176782/)
  (DOI 10.1016/j.jtbi.2010.12.018, abstract) model sleep timing and fatigue.
  Their subjective comparison under total deprivation used a very different
  exposure from an everyday drink (see Ramakrishnan, introduction). This is
  a direct counterexample to describing all caffeine models as lapse models.

Record caffeine time only. A missing entry can mean an unlogged drink.
Do not assume dose from a beverage, promise a clearance time or combine two
models' outputs. Four things were named here as what it would take to
reconsider: an agreed outcome, a usable exposure history, a published model
reproduced in its original units, and an independent held-out comparison
against sleep and clock baselines.

**One of the four is now met.** The Ramakrishnan caffeine model was
reproduced in its own units on December 22, 2026, by two independent
implementations ([the results](#unified-model-of-performance-2016)).
The other three stand. The exposure history is the binding one: the model
takes milligrams and the app records a timestamp, so a dose asked for or
assumed is the open question, not the mathematics. Under section 1.1 of
`docs/SCIENCE.md` an assumed dose may now be a labelled best estimate rather
than a reason to leave the feature out, but it has to be measured against
held-out nights before it changes a number on screen.

#### Other exposures and the outcome to keep

[Souman et al. 2018](https://www.sciencedirect.com/science/article/pii/S0166432817311002)
(DOI 10.1016/j.bbr.2017.09.016, PMID 28912014, review abstract) found mixed
spectral results, few positive reaction-time studies and generally small
samples. Outdoor time would miss intensity at the eye, spectrum and prior
exposure. Defer light, mood, hydration, food composition and passive step
tags. This is a scope choice, with no claim of zero effects.

[Van Dongen et al. 2003](https://www.med.upenn.edu/uep/assets/user-content/documents/VanDongen_etal_Sleep_26_2_2003.pdf)
(DOI 10.1093/sleep/26.2.117, PMID 12683469, results and figures 1–3)
found cumulative performance loss
with repeated restriction while sleepiness ratings changed less after an
initial response. Keep the [existing five-minute rating](#optional-alertness-check-ins)
as a report of felt sleepiness. Preserve its original forecast. A person
may drink coffee because they feel sleepy, then log only unusually tired
days. Even complete timestamp matching cannot fix this selection or reverse
causation. Offer a dated sequence, without effect estimates, automatic
attribution, daily questionnaires or personalized prescriptions.

[Banks et al. 2010](https://pubmed.ncbi.nlm.nih.gov/20815182/)
(DOI 10.1093/sleep/33.8.1013, abstract) randomized one recovery opportunity
after five restricted nights. Some outcomes remained below baseline even
after ten hours in bed. This limits claims about the debt ledger. It does
not establish a nap discount. [Phillips et al. 2017](https://researchnow.flinders.edu.au/files/137290951/Phillips_Irregular_P2017.pdf)
(DOI 10.1038/s41598-017-03171-4, regularity definition and methods) compare
states 24 hours apart. Placing recalled minutes at a guessed time would
also invent agreement or disagreement with neighboring days.

### Product comparison

These are vendor descriptions accessed for this review, not hands-on tests
or validation of a current algorithm. The last column is a design judgment
for a phone-only user. None of the vendors' cutoffs or scores is an input.

| Product and source | Useful behavior | Tradeoff for this app |
| --- | --- | --- |
| RISE · [nap entry](https://help.risescience.com/hc/en-us/articles/40611116762647-How-do-I-log-a-nap-in-RISE), [debt](https://help.risescience.com/hc/en-us/articles/40621805049495-How-do-naps-affect-my-sleep-debt), [exercise](https://help.risescience.com/hc/en-us/articles/40672649303191-Does-exercise-affect-my-Energy-Schedule) | Home entry takes two times. Naps can reduce debt. Exercise can appear in the current zone while the underlying schedule stays put. | Two times invite guesses. Offer minutes alone and a path to add one time. Describe an observed workout without assigning a benefit. |
| Oura · [detection](https://support.ouraring.com/hc/en-us/articles/1500009653181-Nap-Detection), [tags](https://support.ouraring.com/hc/en-us/articles/360038676993-Using-Tags) | Detected naps appear on a timeline and can be removed. Timed tags can carry an end or comment. | Detection uses ring signals unavailable here. Make the source and correction route visible. Recurring tags risk implying that an event occurred. |
| WHOOP · [journal](https://www.whoop.com/us/en/thelocker/the-whoop-journal/), [experiments](https://www.whoop.com/us/en/thelocker/guide-to-self-experimentation-whoop-journal/) | Select behaviors, answer for yesterday and compare recovery on yes and no days. | Explicit negatives are valuable but a daily survey adds work. With occasional logging we do not have negative days. Keep missing days unknown. |
| AutoSleep · [Lights Off](https://autosleepapp.tantsissa.com/today/lights-off) | A timestamp captures intent separately from watch-derived onset, making a latency comparison possible. | Retain that distinction. With only one timestamp there is no latency estimate. |
| Sleep Cycle · [tracking](https://support.sleepcycle.com/hc/en-us/articles/7858653607580-About-Sleep-Tracking) | Offers microphone or accelerometer tracking and a morning report. | Extra recording brings privacy and placement costs. Historical independent results above do not justify adding bedroom audio or scoring stages. |
| Bevel · [quick actions](https://help.bevel.health/en/articles/10576641), [journal](https://help.bevel.health/en/articles/11968449) | Customizable in-app actions reduce navigation. Their own help explains confounding in recovery associations. | Keep a small menu and fixed personal Shortcuts. Avoid an association score that needs a caveat after the fact. |
| PowerNap · [developer listing](https://apps.apple.com/us/app/powernap-nap-timer-alarm/id6837203025) | Describes a watch-triggered timer, a Lock Screen status and a movement requirement to stop. | An explicit finish time is useful. An inferred start or forced walking would make timing unpredictable or inaccessible here. |

The opportunity is continuity. Someone can start with a rest window, leave
it alone, later record remembered minutes and finally place them on the
sleep timeline without entering a second nap. Each transition should say
what will count. The [interaction plan](FEATURES.md) covers corrections.

### iPhone capabilities

Scope is public iPhone APIs for the project's iOS 26 target. I checked the
Apple references below and inspected Xcode 26.6's iPhoneOS 26.5 SDK, including
the AlarmKit Swift interface and HealthKit's HKQuery.h. This is documentation
and interface verification. Device behavior, signing and availability of
individual Shortcuts in a particular configuration still need testing.

#### Clock and Shortcuts

**No documented subscription to timers independently started in Clock was
found.** [AlarmManager.alarms](https://developer.apple.com/documentation/alarmkit/alarmmanager/alarms)
enumerates the current client. [Activity.activities](https://developer.apple.com/documentation/activitykit/activity/activities)
lists this app's Live Activities. [Delivered notifications](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/getdeliverednotifications%28completionhandler%3A%29)
are also scoped to this app. [iOS sandboxing](https://support.apple.com/guide/security/security-of-runtime-process-sec15bfe098e/web)
prevents reading Clock's private store. The [iOS 26 event triggers](https://support.apple.com/guide/shortcuts/event-triggers-apd932ff833f/9.0/ios/26)
describe alarm events, including stopping and snoozing. They list no timer
creation trigger. Opening Clock reveals neither the action nor its purpose.
Treat this as a public API boundary for this release.

A user can deliberately run one shortcut containing two actions. Ask for
a duration once, start a rest in Sleep without an alarm and pass the same
duration to Clock's [Start Timer](https://support.apple.com/en-us/101583).
The shortcut owns the sequence. Sleep cannot verify the second action,
track edits, pause or cancel it. Never silently run both wake mechanisms.
[Control Center](https://support.apple.com/guide/shortcuts/run-shortcuts-from-control-center-apd06a9201d4/ios)
can run a configured shortcut without a new extension. Use an
[AppShortcutsProvider](https://developer.apple.com/documentation/appintents/appshortcutsprovider)
for discovery. On protected writes prefer
[local device authentication](https://developer.apple.com/documentation/appintents/intentauthenticationpolicy/requireslocaldeviceauthentication).
[Ordinary authentication](https://developer.apple.com/documentation/appintents/intentauthenticationpolicy/requiresauthentication)
can be satisfied by another device. A Lock Screen entry point may still ask
for unlock. Keep an in-app route for every operation.

#### Wake alert versus visible status

- [Apple's AlarmKit example](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit)
  requires a purpose string and authorization. Use a one-time
  [fixed Date](https://developer.apple.com/documentation/alarmkit/alarm/schedule-swift.enum/fixed%28_%3A%29)
  with [alarm configuration](https://developer.apple.com/documentation/alarmkit/alarmmanager/alarmconfiguration/alarm%28schedule%3Aattributes%3Astopintent%3Asecondaryintent%3Asound%3A%29)
  for a wake alert. A fixed instant survives time-zone changes. The
  countdown presentation needs a widget extension. A scheduled alert
  without countdown avoids that dependency. Keep the ID for
  [cancel](https://developer.apple.com/documentation/alarmkit/alarmmanager/cancel%28id%3A%29)
  or [stop](https://developer.apple.com/documentation/alarmkit/alarmmanager/stop%28id%3A%29).
- [Apple Developer Technical Support FAQ, Q1–8](https://developer.apple.com/forums/thread/797158)
  describes scheduling limits, expected persistence across reboot or app
  exit, Focus behavior and the stop intent. It also warns of silent failure
  for hidden or individually locked apps and unpredictable priority of
  simultaneous alarms. Treat this as implementation guidance subject to OS
  changes. Explain it before opting in. Screen lock and requiring Face ID
  for the app itself are different cases. Test them separately. A missing
  alarm or a stop callback does not establish waking or any sleep.
- [WidgetKit controls](https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system)
  can open the app from the Lock Screen, Control Center and supported Action
  buttons. [Widget interactions](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities)
  normally run in the extension process. A genuine
  [LiveActivityIntent](https://developer.apple.com/documentation/appintents/liveactivityintent)
  runs in the app process. Avoid an extension opening its own sleep store.
- [Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
  are suitable for an ongoing, bounded rest. Apple describes up to eight
  active hours and possible Lock Screen retention for four more.
  [Availability](https://developer.apple.com/documentation/activitykit/activityauthorizationinfo/areactivitiesenabled)
  can change. Use system time rendering and a stale date. Dismissal,
  expiry and silence are presentation events. Do not promise a background
  callback or use a persistent activity as a meal menu.

#### Health and persistence

- [Authorization](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
  is type-specific and a completed request cannot establish read access.
  [Locking](https://developer.apple.com/documentation/healthkit/protecting-user-privacy)
  can prevent reading. Read [workouts](https://developer.apple.com/documentation/healthkit/hkworkout)
  only on opt-in for the visible day. Apple's
  [strictEndDate](https://developer.apple.com/documentation/healthkit/hkqueryoptions/strictenddate)
  and the installed header both specify end ≥ day start and end < next day
  start. A workout ending exactly at midnight belongs to the new date.
  It may be missing, edited, or written by another app. No independent
  confirmation of exertion follows.
- Health defines [dietary caffeine](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/dietarycaffeine),
  [energy consumed](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/dietaryenergyconsumed)
  and [time in daylight](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/timeindaylight).
  These are samples requiring a source. A dietary total need not identify
  a meal or consumption time. No additional read types are approved.
- [ModelContainer](https://developer.apple.com/documentation/swiftdata/modelcontainer)
  can migrate compatible schema changes. Compatibility must be checked on
  disk. [ModelContext.transaction](https://developer.apple.com/documentation/swiftdata/modelcontext/transaction%28block%3A%29)
  saves pending changes after its closure, and
  [rollback](https://developer.apple.com/documentation/swiftdata/modelcontext/rollback%28%29)
  acts on unsaved changes. It cannot undo a nested successful save.
  [Automatic group selection](https://developer.apple.com/documentation/swiftdata/modelconfiguration/groupcontainer-swift.struct/automatic)
  can move the default root when entitlements change. Keep one app-owned
  store and no new App Group. With the project's
  [Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account)
  verify each target can be provisioned before depending on it. See the
  [transaction and recovery plan](TECHNICAL_PLAN.md).

## Personal timing and context, December 25, 2026

- [Burgess et al.](https://pubmed.ncbi.nlm.nih.gov/15600132/)
  linked sleep midpoint with dim-light melatonin onset in 16 people on
  regular schedules. [In-home DLMO validation](https://pubmed.ncbi.nlm.nih.gov/22445311/)
  used timed samples under controlled conditions. The app can test which
  forecast follows ratings, without claiming to measure biological phase.
- Compare both predictions on new check-ins for roughly two weeks, including
  free days. Inspect limited-history pairs, disagreements, naps and stimulant
  timing. Prompts target disagreement, so results may differ at other times.
  If selecting a model, check performance on later days before changing it.
- [Gardiner et al.](https://pubmed.ncbi.nlm.nih.gov/39377163/) varied
  caffeine dose and timing in 23 men. Their larger dose disrupted sleep
  even at some early times. [Burke et al.](https://pubmed.ncbi.nlm.nih.gov/26378246/)
  found an evening phase delay in a controlled study. Neither supports
  inferring a dose from a coffee tap or a universal cutoff. Section 4.3
  of SCIENCE.md describes why a vigilance model needs separate evaluation.
- [Home lighting](https://pubmed.ncbi.nlm.nih.gov/24918238/),
  [exercise timing](https://pubmed.ncbi.nlm.nih.gov/30374942/) and
  [alcohol](https://pubmed.ncbi.nlm.nih.gov/39631226/) can help interpret
  unusual days. A note has no measured intensity or duration. A missing
  note cannot establish absence of exposure.
- The stationary exception in SCIENCE.md 3.1 addresses a conflict between
  two phone signals. Replaying private exports isolated repeated one-step
  slices as sufficient to lose otherwise continuous stationary intervals.
  This is exploratory. Compare newly observed nights with independent
  reports before calling it an accuracy gain. Count false zeros, missed
  wakes and endpoint error separately. Personal results stay private.

## Candidate short-term estimates for a future comparison

Approved for the live forecast. See SCIENCE.md 4.W for implementation.

These are experimental transfers between group scales. Keep the unmodified
forecast, clock comparator and rested reference available. Do not alter sleep,
debt, estimated bedtime, or count caffeine as sleep. No personal benefit has
been established. Compare against the original on the same prospective,
non-overlapping check-in pairs within a waking day. Keep old readings frozen.

* Scale. [Åkerstedt et al. 2008](https://fatiguemanagersnetwork.org/wp-content/uploads/Akerstedt-et-al2008_Sleep-Deprivation-and-Cumulative-Sleepiness-in-Model-Alertness-Regulation.pdf)
  Fig 3 and discussion give a fitted KSS slope of −0.37 vs the earlier −0.6.
  Use differences only and divide by 0.6, the smaller alertness change.
  Using 0.37 would give roughly 62% larger changes. This inverse transfer
  across model versions is uncertain. Never turn the result into a KSS rating.
* [Sleep inertia](https://www.mdpi.com/2624-5175/3/2/19), §3.3 and Fig 5.
  Read the lowest bar (restricted baseline, stage 1, about 1 KSS vs about
  1.4–3.3 for the other conditions) as a conservative starting penalty.
  Exponential decay with reported time constant 20.2 min (SE 11.5).
  No stage inference. Apply only at a recorded episode end after at least
  30 min sleep. This cutoff is a convention from [Brooks & Lack](https://pubmed.ncbi.nlm.nih.gov/16796222/)
  and [Leong et al.](https://pmc.ncbi.nlm.nih.gov/articles/PMC10091091/)
  comparing 10 and 30 minute naps. The overnight amplitude may overstate
  post-nap sleepiness, possibly zero. Skip internal fragments and filled nights.
  Never stack with published W.
* [Coffee crossover](https://pmc.ncbi.nlm.nih.gov/articles/PMC3382640/),
  24 participants during sustained simulated driving, 80 mg vs decaf.
  Hourly KSS gaps 6.13−4.21 = 1.92 and 5.79−4.54 = 1.25. Anchor the first
  hour to the smaller gap to limit transfer from a monotonous task. Use
  (1 − UMP lapse factor) relative to that for 80 mg swallowed one hour ago
  for dose and time shape only (section 4.3). Cap combined benefit at the
  larger gap. The shape transfer is an estimate, never multiply alertness
  by a lapse factor. Individual benefit could be zero. Include known doses
  up to 600 mg each (extrapolation guard), over the preceding 24 elapsed
  hours per sample (bookkeeping horizon), even across midnight. Exclude
  unknown doses. No prediction of tolerance, sleep disruption or interactions.
* Add the two signed changes only while awake. Independence is unproven.
  Food, exercise, alcohol and light remain context pending a supported size
  and timing or prospective evidence for this person. The afternoon dip
  alone does not identify a meal effect. Short-night performance remains
  separate because lapses cannot be added to subjective alertness.
