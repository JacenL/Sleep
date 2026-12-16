# Sleep research and product decisions · December 15, 2026

## What the checks establish

The app can reproduce an equation even when the input is wrong. The
checks below separate numerical correctness, sensitivity to input error
and evidence from independent observations. We have not measured this
app’s accuracy on the owner’s iPhone.

### Independent numerical check

[NumericalAuditTests.swift](../Packages/SleepScience/Tests/SleepScienceTests/NumericalAuditTests.swift)
integrates the homeostatic component in one-minute steps with fourth-order
Runge–Kutta. Production code uses closed forms. The test warms up separately,
uses an equivalent trough-based representation of the 12-hour component
and checks all 288 five-minute points per day across four synthetic
schedules. All 1,152 alertness values agreed within 0.00001 model units.
This tests the default eight-hour equations with fixed phases. It does not
test whether a person's true phase, sleep need or alertness is known.

[Ingre et al. (2014), equations 1.1–1.8 and Discussion](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
support the default constants and the choice to omit the published inertia
term at the default phase. The study found better fits with adjusted phase
and questioned the 12-hour component in that setting. Our heuristic shift
from habitual mid-sleep while retaining that component needs separate
testing. The user-facing percentage is an app convention.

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
motion and steps without recording audio or reading screen activity.

[Apple](https://developer.apple.com/documentation/coremotion/cmmotionactivity/unknown)
says unknown means the motion type cannot be estimated. [Activity flags
can overlap](https://developer.apple.com/documentation/coremotion/cmmotionactivity).
The owner prefers continuity through unknown periods. The implemented
compromise treats an unknown stretch as still only when stationary
observations bound it and steps do not contradict it. Unknown time cannot
satisfy the required hour or increase coverage for an automatic zero.
Movement flags take priority. Previously finalized nights stay intact.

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

Use **Insights → Alertness check-in** before looking at Energy. The optional
**Open on Insights** preference changes the landing tab on a fresh launch.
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

**Future validation.** Preselect times across different parts of the
waking day, including ordinary and unusually short nights. Record ratings
before viewing predictions. Preserve missed prompts as missing and record
whether earlier forecasts were visible. Keep later whole days aside if
any candidate model is tuned. Compare on the same unseen days and show
results by day and by history quality so frequent raters or missing
nights cannot silently drive a conclusion.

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

In **Insights → Check phone estimates → Compare a night**, select the
morning and enter independently recorded times for the main night, or
explicitly indicate an all-nighter. The times offered by the form are
placeholders. There is no scheduled prompt. This feature is optional.

- Select only nights whose full detection window fits inside the last
  seven days and whose 14:00 cutoff has passed. Use notes from before you
  viewed the app’s estimate. For travel, use a night in the current time
  zone. The saved pair keeps the zone used at entry.
- Saving reruns the current detector on the phone’s remaining motion and
  step history. It does not read the sleep log, apply the fall-asleep
  allowance or include naps. This tests a fresh reconstruction. It cannot
  establish exactly what the first run displayed. Use the command below
  with independent first-run observations for that question.
- A successful query with insufficient evidence yields a missing estimate.
  Denied permission or a failed activity request leaves the diary unsaved.
  Automatic zeros remain a separate outcome. The timing statistics
  include only pairs with intervals on both sides.
- The saved local record contains the date, time zone, diary times or
  explicit zero, and reconstructed interval, zero or missing result.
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
pending that evidence.

### Cross-checking peak times

A separate [Python 3 audit](../Packages/SleepScience/Verification/check_peaks.py)
uses only the standard library and synthetic data. It builds the schedules
without the app’s date assignment or forecast code, integrates one minute
at a time and independently locates the maxima.

```sh
swift run --package-path Packages/SleepScience sleep-curve --variants |
  python3 Packages/SleepScience/Verification/check_peaks.py
```

All 40 peak times matched on the five-minute grid. Using one-minute
sampling shifted them by at most two minutes in these examples.
Across the 80 values taken 30 minutes before and after those five-minute
peaks, the modeled decreases were only 0.01357 to 0.03230 raw units.
The ±30-minute check illustrates local flatness. It is not a confidence
interval or a proposed event duration. Whether a person can perceive
those differences is unknown. The much larger variation across phase
assumptions matters more than displaying additional clock precision.

## SAFTE review in progress

[Hursh et al. (2004), equations 1–8](https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf) and the [authors’ technical overview](https://www.saftefast.com/_files/ugd/c8faa9_5015f3e812154cd4a7afcb667ea4b449.pdf) describe the following.

- Confirmed for the original model. Capacity 2880, depletion 0.5 units per waking minute, sleep feedback 0.0026564 per minute, sleep propensity weight 0.55. Initial 24-hour phase 18:00, relative shift 3 hours and second harmonic weight 0.5. Effectiveness modulation uses 7 and 5 percentage points. Inertia starts at a maximum penalty of 5 points, with decay parameter 0.04 and a two-hour window.
- Clarification. The original sleep intensity cap is 4.4 units per minute. The paper specifies five minutes of zero restoration after each arousal or awakening and a running average of awake time for phase adjustment. Equation 10 describes a revised capacity model with different feedback. Mixing versions would change the output.
- Still unresolved for implementation. Reproduce phase adaptation and the exact treatment of interrupted sleep and very low sleep intensity from an unambiguous source. Check the published example curves. SAFTE effectiveness and v1 alertness have different units, so reusing the raw v1 threshold of 7 or its prominence cutoff would be misleading.

No change to the production model. A comparison and owner choice remain open.
