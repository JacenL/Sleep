# Scientific audit of naps, activities and the current forecast

> **As of December 21.** The next day the app began estimating time asleep and
> filling gaps between recorded nights, in the forecast and in the debt.
> [SCIENCE.md 3.2 and 3.3](SCIENCE.md#32-estimated-time-asleep-2026-12-22) replace
> what this page says about both.

December 21, 2026 · `90e9201` plus the [uncommitted draft](PROGRESS.md).
This is a review of the calculation paths relevant to the proposal. It
does not certify individual accuracy. References are in the
[parameter audit](RESEARCH.md#parameter-audit) and
[activity review](RESEARCH.md#activities-and-alertness).

**Recommendation.** Retain v1, the current ledger, automatic night rules and
event definitions. The most useful improvement is to avoid supplying false
times. A report of sleep duration can be stored immediately. Only an
explicitly placed interval can participate in the existing calculations.
Keep opportunities to sleep and contextual observations separate. There
is one reproducible overstatement in the current event explanation.

## What reaches the numbers

Follow the path through `App/Services`, `App/RootView.swift` and
`Packages/SleepScience/Sources/SleepScience`. Names below are files there.

| Calculation | Code and assumptions | Consequence for the proposal |
| --- | --- | --- |
| Capture | `MotionHistoryProvider`, `NightDetector`, `ManualSleepStore`. Motion, steps and foreground app use constrain an overnight estimate. Coverage, smoothing, bridging and the app-use margin are conventions in `DisplayConventions`. Final decisions, provisional results, corrections, suppressed dates and zeros have distinct lifetimes. | A phone on a desk while its owner works can look identical to one beside a sleeper. Do not tune on the comparison nights or extend the night rule into the day. Preserve all automatic paths. A background journal action must never call `noteUse`. Opening the app still counts as actual use under the existing rule. |
| Merge | `SleepStore` → `EpisodeMerger`. Typed intervals take priority. Health asleep is unioned, with awake and typed time removed. A time-in-bed interval intersecting Health asleep is excluded as a session. Remaining estimated time ranks automation, motion, Health in bed. The allowance trims phone starts, never typed sleep. | A timed manual nap is authoritative. A guessed interval can override real data. Reject quick saves near any visible non-awake raw interval, even if a lower-ranked one might later disappear. Check direct Health awake conflicts separately. |
| Episode and date | Inter-fragment gaps **under** 30 minutes join. The nap test uses the whole episode span **under** 3 hours and an end in local [10:00, 20:00). Sleep duration sums fragments. The current calendar assigns the ending day. | A 29-minute gap can turn two short sleeps into a night. A 30-minute gap stays separate. A 20:00 end is main sleep even for a short report. These boundaries are bookkeeping, with no biological discontinuity. Travel can reclassify an already saved entry. |
| Missing history | `DayAssigner` and `SleepHistory` distinguish unknown, explicit zero and detected zero. Hand zero suppresses main sleep and retains naps. Detected zero yields to higher-ranked main sleep. Unknown nights get a target-length fill ending at habitual wake for prediction. Recorded and filled fragments are unioned. Leading zeros carry forward the prior habitual wake. | A nap may overlap an assumed night and add little or no modeled sleep. Never write fills to storage. Missing-history warnings, estimated source and current sample confidence answer different questions. A normal flag is no probability of correctness. |
| Routine and plan | `HabitualSchedule` uses the longest main by sleep duration per eligible date, medians of onset, end and span midpoint on wrapped clocks, up to 14 observed dates with a five-date minimum. `SleepPlan` restricts these to the recent 14 calendar dates. Weekday, fixed, recent and stated usual wakes are considered in that order. Bed is wake less target and allowance in elapsed time. | A qualifying isolated nap cannot shift the routine or subtract time from tonight's plan. The waking curve starts at the **latest** main end or habitual wake. A misclassified short evening sleep can reset that anchor even if it never wins the median calculation. |
| Debt and summaries | `DebtLedger`, `NightlyHistory`, `Dashboard.Snapshot`. The ledger uses the 14 calendar dates through today and known nights only. A nightly duration excludes naps. Daily total includes them. Insights and night-only averages have different denominators and definitions. | Identify the destination as the sleep log. A timed nap does not guarantee a smaller displayed debt or a new forecast. A duration note changes none of these values. |
| Regularity | `SleepRegularity` compares minute states 24 elapsed hours apart when both adjacent dates are known. It intersects local days across clock changes, looks back 14 completed days through yesterday, requires seven known days and at least one comparable pair. | A nap contributes only where eligible pairs exist. The original [Phillips definition](https://researchnow.flinders.edu.au/files/137290951/Phillips_Irregular_P2017.pdf) supports the state comparison. Window, missingness and display gates are app choices. Unobserved naps on otherwise known days still look like wake. |
| Predictions and events | `EnergyForecaster`, `ThreeProcessModel`, `EnergyEvents`. Today's simulation includes 14 preceding dates. Live values use exact instants. Peak and threshold events use awake samples at five-minute steps. Peak prominence and the morning cutoff are conventions. The plan changes wind-down only. | A short nap can fall entirely between plotted points and still change later values. Awake filtering can make points on opposite sides of sleep adjacent for prominence. Inspect discontinuities before using extrema for anything more. Do not introduce a nap trigger. |
| Check-ins | `AlertnessChecks` and `AlertnessComparison`. Ratings cover the previous five minutes. Predictions are point samples. Freshness, zone, open bedtime, waking range and modeled sleep gate pairing. Pairs require compatible version, zone, waking day, target and allowance, nonoverlap and different ratings. The clock comparator uses default C. | Keep original paired and unpaired reports frozen, including after a backdated nap. An event nearby cannot establish a cause. A snapshot can be recent yet predate a sleep save. Invalidate that generation before accepting a new pairing. |

## Mathematical checks and limits

The [model specification](SCIENCE.md#4-alertness-model-v1-three-process-model)
and [numerical verification](RESEARCH.md#independent-numerical-check) give
the full equations and convergence tests. The decision here needs just the
state transitions. With elapsed hours u and previous value s,

- Waking gives `la + (s − la) exp(d u)`.
- Sleep gives `ha − (ha − s) exp(g u)` above the brake. Below it the
  derivative is `g (bl − ha)` until s reaches bl, then the exponential
  continues from bl. At the switch both value and slope agree.
- The recovery rate is `ln((ha − 14)/(ha − 7.96))/N` for target N in
  hours. These are the existing [Ingre equations 1.1–1.8](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679).
  The app sums S, local-clock C and U with the midpoint heuristic, or S and
  type-adjusted C when the user answers the optional question. The latter
  removes both the mean and amplitude of U. W remains off.

The order of recovery and wake decay matters. Moving a nap changes S at its
onset, which branch applies and how long the change decays. Circadian phase
is inferred from routine or type, never measured. Switching local clock time
after travel is not physiological re-entrainment. Published fits in aircrew
do not validate either this phone pipeline or immediate post-nap alertness.
W being off means no modeled grogginess. Never optimize a nap by maximizing
the immediate modeled rise. Sustained restriction remains a documented
weakness. The separate SAFTE, Rajdev and McCauley investigations stay on
hold. No new parameter, rescaling or model is proposed.

For a known date with D hours carried in, N target hours and T merged
hours of sleep, the ledger computes `clamp(D + N − T, 0, 14N/2)`. Unknown
dates keep D. At N = 8 and D = 0, seven hours plus a placed 20-minute
nap leaves 40 minutes. With an explicit zero and the same nap it leaves
7 h 40 min. With an unknown night it stays at zero and the date is marked
missing. With eight hours already recorded it also stays at zero but the
date is known. These are accounting examples. A zero balance does not
establish recovery, as illustrated by [Banks et al.](https://pubmed.ncbi.nlm.nih.gov/20815182/).

The reference percentage is the existing clipped fraction
`(A − 1)/(Aref − 1)` in [0, 1.05] when the reference exceeds the scale
floor. It is a comparison to a simulation. Do not treat it as a probability
or distribute an average study effect over it. SRI is `200(P − 0.5)`,
where P is the fraction of comparable minutes with equal states. Guessing
a time changes the sets of sleeping minutes even if daily T is unchanged.

## Reproduced examples

I ran the existing CLI, with no model edits. All times below are synthetic
UTC controls based on the package's regular fixture. For replication use
`swift test --package-path Packages/SleepScience` then, from the repo root,

```sh
Packages/SleepScience/.build/debug/sleep-curve --tz UTC --day 2026-04-21 --need 8 --history "$csv"
```

Use an external temporary CSV without a header. For each wake date April 7
through 21 inclusive add one row covering the preceding 23:00 to 07:00,
e.g. `2026-04-06T23:00:00Z,2026-04-07T07:00:00Z`. Compare the unmodified
file with two separate additions on April 21, each one row of the same
ISO format. Read the column headed `A` for raw alertness.
The normal CLI history mode uses supplied intervals directly. This complete
history avoids relying on the dashboard's missing-night path.

| Additional sleep | A at 14:00 | A at 18:00 | Daily sampled peak | Asleep at 12:10 / 16:10 |
| --- | ---: | ---: | --- | --- |
| None | 12.180 | 12.317 | 16:40 | no / no |
| 12:00–12:20 | 12.537 | 12.626 | 16:35 | yes / no |
| 16:00–16:20 | 12.180 | 12.660 | 16:35 | no / yes |

I also integrated S independently in elapsed one-minute steps using
classical fourth-order Runge–Kutta, starting at 7.96 at the first onset.
Use derivatives per minute `d(s − la)/60` awake and
`g(max(s, bl) − ha)/60` asleep with the existing parameters. The maximum
absolute discrepancy against the three-decimal CLI S column over the three
288-sample days was under 0.0005. This checks state evolution at printed
precision. It establishes no benefit size for a person. At 14:00 one placement
has no effect yet. Both add the same elapsed sleep to the day. Duration
alone cannot choose between them or exclude a duplicate.

**A low event can end.** In the same file replace only the final overnight row
with `2026-04-21T02:00:00Z,2026-04-21T04:00:00Z`. With no nap, the first
awake sample was 6.692 at 04:00 and the event fired. By 09:00 the curve was
7.407, above 7. It peaked around 17:20. Adding 13:00–13:20 sleep retained
both morning readings and moved the peak to 17:15. The current
`EventDetailView` implies continuing low alertness. Section 7 of SCIENCE
now records the point-in-time interpretation.
Recommend “Your predicted alertness may be low around this time.” Match the
notification's point-in-time interpretation. Keep the threshold and event
time unchanged. Never infer a lasting need for a nap from that event.

## Decision and verification boundaries

1. Protect conversion and erasure first. The [technical review](TECHNICAL_PLAN.md)
   identifies draft integrity failures that could change inputs without
   changing a single equation. Keep the same merge rules and number meanings.
2. Preserve distinctions among elapsed rest, reported sleep, phone estimates,
   assumed nights and independent ratings. A note is missing timing, not a
   zero-minute nap. An unlogged activity is missing exposure information.
3. For optional personal evaluation use the existing
   [observation plan](RESEARCH.md#proposed-observation-plan). Freeze the
   initial prediction before inspecting later corrections. Flag same-day
   observation pairs affected by new sleep records in a separate review.
   Keep limited-history observations identifiable. Report usable days,
   overlapping ratings, ties, direction counts and the same-pair clock
   comparator. Do not count dependent pairs as independent subjects.
4. If a future model uses activities, specify the endpoint and exposure
   coverage prospectively, separate fitting and later dates, compare against
   both unchanged v1 and clock on the same observations, and report missingness
   and uncertainty by wake date. Even improved prediction would not identify
   causal effects. No training, automated experiment or new collection is
   part of this plan.
