# Science specification

This file defines what the app computes and why. Code in
`Packages/SleepScience` implements this file and nothing else.

Values tagged `UNVERIFIED` were written from memory when this spec was
drafted. Check each against the cited primary source before shipping, then
replace the tag with the table/equation reference. Do not remove a tag
without having read the source. No value carries the tag now (checked
2026-12-18).

## 1. What is and is not real

| Concept | Status | Basis |
|---|---|---|
| Sleep pressure builds with time awake and dissipates in sleep (Process S) | Well established | Borbély 1982; Daan 1984; Borbély 2016 |
| A ~24 h circadian rhythm modulates alertness independent of sleep (Process C) | Well established | same; forced-desynchrony studies |
| Grogginess right after waking (sleep inertia, Process W) | Well established | Tassi & Muzet 2000 |
| Early-afternoon dip in alertness | Established, modest, varies by person and with sleep timing | Monk 2005; Bes 2009 |
| Evening "wake maintenance zone" shortly before habitual bedtime | Established; its timing relative to bedtime varies by hours between people | Lavie 1986; Shekleton 2013 |
| Sleep debt: chronic short sleep causes deficits that accumulate over days | Real. The effect is established; any single number of "hours owed" is a simplification | Van Dongen 2003; Belenky 2003 |
| People under chronic restriction under-rate their own impairment | Established | Van Dongen 2003 |
| Recovery differs by outcome and can remain incomplete after extended sleep. Weekend catch-up sleep did not prevent some metabolic effects of repeated restriction | Supported | Banks 2010 (performance), Depner 2019 (metabolic outcomes) |
| Regular sleep timing matters, separately from duration | Supported | Phillips 2017; Windred 2024 |
| Large stable individual differences in vulnerability to sleep loss | Established | Van Dongen 2004 |
| 90-minute waking "ultradian energy cycles" | Weak evidence. **Not modelled.** | — |
| Sleep "cycles" you should time your alarm to | Not reliable from phone data. **Not modelled.** | — |

Consequences for the product:

- "Energy" in the UI means **predicted alertness**. It is not measured. Today
  it comes from a group-average model of sleep and the body clock, with
  switchable estimates for waking and logged caffeine (4.W). Illness,
  stress, exercise, light and food have no automatic adjustment.
- Sleep debt is shown as an estimate with its definition one tap away.
- The app never scores sleep stages itself. If HealthKit supplies stages
  from an Apple Watch, they may be displayed, attributed to the source.

## 1.1 How a number is chosen (accuracy first)

The owner's decision of 2026-12-22. **It replaces the earlier rule of
"published science only"**, which had kept features they wanted — grogginess
after waking, an afternoon dip, the effect of a large meal — out of the app
because no one paper covers them whole. The aim is the most accurate number
available for this one person, stated honestly.

Each number uses the first of these that applies:

1. **The owner's own data.** A time they corrected, a night they recorded, a
   rating they gave, a parameter fitted to their own history. It beats any
   group average about them, however well published. Say how much of it the
   number rests on, because a fit to a few nights is itself uncertain.
2. **A published model.** Its own equations and parameters, cited to the paper,
   used in its own units (sections 4, 4.2, 8).
3. **A best estimate from study results.** Where no model covers the case,
   build the simplest estimate the published results do support: a direction, a
   size, when it starts and how long it lasts, each traceable to a measurement
   in a cited study. Write the derivation and the likely range in this file
   before writing the code.
4. **Leave it out.** Only where nothing above gives even a direction and a
   rough size, so any number would be a random guess. Sleep stages and
   cycle-timed alarms stay out for this reason: a phone on a nightstand cannot
   see them, and inventing them would make the app less accurate, not more.

An estimate under (3) is still a real improvement over silence: a dip of
roughly the right size at roughly the right time is closer to the truth than a
flat line, as long as the app says which it is.

**What does not change.**

- An estimate is never called a measurement, and the app never claims accuracy
  for this individual that it has not shown (section 10).
- Every estimate carries its label in the UI and, within one tap, what it rests
  on and how uncertain it is: the range from this file, in plain words.
- No medical, diagnostic, driving or safety advice, whatever the source.
- Undisclosed commercial formulas are not copied or reverse-engineered.
  Comparing our results with another app's output is fine, and RISE is the
  reference used that way for night detection.
- Where the data allow, an accuracy change is measured before it is kept, with
  the error on held-out nights, and never tuned on the nights that judge it.
  Where they don't allow it yet, the app and the docs say the change rests on
  the studies alone.

**Where each kind of value lives.** Published parameters in `Parameters.swift`,
with their paper. Best estimates in `Estimates.swift`, each with its derivation,
its likely range, a switch to turn it off, and an entry in the register below.
Drawing and bookkeeping choices that are not claims about the world stay in
`DisplayConventions.swift`. Never present one kind as another.

**Register of best estimates.** Every entry under (3) above appears here with
the section that derives it, what it rests on, its likely range, and how it is
judged. An estimate appears here when its code exists, not when it reaches the
screen. The rest of the queued work is "M7 — Accuracy first" in
[ROADMAP.md](ROADMAP.md).

| Estimate | Section | Rests on | Likely range | Judged by |
|---|---|---|---|---|
| Wake estimate | 4.W | Clocks & Sleep 2021 Fig 5 and §3.3 | about 1–3.3 KSS at wake, possibly none after a nap | prospective check-in pairs |
| Coffee estimate | 4.W | coffee crossover and UMP Eq 6 | 0–1.92 KSS credit | same pairs with and without both estimates |
| Sleep restoration is bounded: rate floored at 0, level kept within 0–2880 units | 4.1.1 | Hursh 2004 Eqs 2–4, which cap the rate above and define a reservoir of 2880 units | Against the literal negative rate: up to 1.5 effectiveness points an hour, and only near a full reservoir | A test that normal sleep never lowers the reservoir; the owner's nights, both settings compared |
| Grogginess dissipates instantly when the waking restoration rate is zero | 4.1.1 | The limit of Hursh 2004 Eq. 5, and Hursh & Balkin p. A58 on intensity-dependent dissipation | 0 to 5 points at a given minute in the first two hours awake | The owner's check-ins in the hour after waking |
| Time asleep is 85.7% of the detected interval, anchored at the wake | 3.2 | Boulos 2019, 169 polysomnography studies of 5273 healthy adults | 6 h 45 m to 7 h 10 m asleep for 8 h in bed | Nothing on the phone can judge it; it needs the owner's own report of lying awake, or a wearable |
| A gap between recorded nights is filled with the usual night, not the target | 3.3 | The median time asleep over up to 14 of their latest recorded nights | The gap between target and median: nil when they agree, hours when they do not | Nothing can judge a night nobody recorded; a night they later type in replaces it |
| The SAFTE phase stays at 18:00 local time | 4.1.1 | The paper's initial value; the owner keeps regular hours | Nil on a regular schedule; up to about 3 hours of phase after a week of unusual hours | Not judgeable from a regular schedule. Revisited only if recorded nights drift |

The two sleep estimates (sections 3.2 and 3.3) are on in the app: the owner
chose both on 2026-12-22. The three SAFTE estimates don't reach the screen. They
exist so that model can run and be compared (section 4.1.1).

## 2. Inputs

- **Sleep episodes**: `[SleepEpisode(start: Date, end: Date, source, quality)]`
  after merging (section 3).
- **Sleep need** `N` in hours. Default 8.0, user-adjustable 6.0–10.0.
  The [2015 AASM/SRS consensus statement](https://pmc.ncbi.nlm.nih.gov/articles/PMC4434546/)
  recommends at least 7 hours regularly for adults aged 18–60. The settings
  range is an app convention. Individual need varies and cannot be measured by the
  app. A later milestone may *suggest* a value from sleep on unconstrained
  days, but only the user sets it. `N` also sets the model's sleep-recovery
  rate (section 4), as the three-process model does for habitual sleep
  length.
- **Habitual schedule**: derived, median sleep onset, wake time and mid-sleep
  over the last 14 days with data (at least 5 required, otherwise defaults
  of 23:00–07:00).

### 2.1 Sleep plan

The [sleep regularity consensus](https://pubmed.ncbi.nlm.nih.gov/37684151/)
supports regular timing. The window calculation is a planning convention.
Use the weekday preference, otherwise a fixed wake time, otherwise the
median main wake in the last 14 calendar days with at least five completed
main intervals. When those intervals are missing, use the usual wake time
the user saved during setup, if any. Without a saved time or enough
history, show no suggested bedtime. The 07:00 picker starting value
becomes a preference only when the user saves. A wake answer never sets
circadian phase or sleep need. Count back the target and the user's
fall-asleep allowance from each local wake.
This protects elapsed duration across clock changes. Repeated wake times
use the first occurrence and skipped times use the next valid time.
Wake preferences never enter detection, forecasting or debt. See
[planning limitations](RESEARCH.md#planning-around-an-observed-routine).

The energy graph retains its habitual endpoint even when a plan differs.
Only the displayed wind-down event moves. A prompt before or at waking
is omitted from the waking schedule. The baseline CLI still shows the
habitual prompt. A target change, unlike a wake preference, changes both
debt and the recovery rate.

A manual or automatic zero resolves the night ending on that date. The
planner advances to the following wake date, even if the preferred wake
time is still ahead. Neither a zero nor an assumed night contributes a
wake time to the median.

**Trying a different night** (`EnergyForecaster.forecast(trying:)`). The plan
page answers "what if I went to bed then?" by running the ordinary forecast
with one supposed night added. No new equation or constant. The supposed night
is time in bed, so it loses the fall-asleep allowance and goes through the
section 3.2 estimate, exactly as a night the phone detects. The planned night
beside it is computed the same way, so the difference between the two comes
from the times alone. A recorded episode that ends after the supposed bedtime
is left out rather than counted twice. Limits to state in the app: this is a
group-average prediction for one night, and the model understates a run of
short nights (section 4.2). A trial never enters the log, the debt, the plan
or a reminder.

## 3. Sleep data handling

HealthKit `sleepAnalysis` samples arrive from several sources and overlap.

1. Prefer `asleep*` samples (`asleepUnspecified`, `asleepCore`,
   `asleepDeep`, `asleepREM`). Use `inBed` only for periods with no asleep
   samples from any source.
2. Union overlapping asleep intervals; subtract `awake` samples.
3. Join fragments separated by less than 30 min of wake into one episode;
   time asleep is the sum of asleep time, not episode span.
4. `inBed`-only episodes are marked `quality: .estimated` and keep their
   whole length here. Never apply an efficiency factor that has no
   source: section 3.2 derives the one that does, from pooled
   polysomnography, and the app applies it when it reads the nights, not
   here. Show the "estimated" flag in the UI.
5. Entries the user typed or edited by hand are the user's stated truth and
   override everything else for overlapping time.
5a. The owner has no wearable, so most nights come from two phone-only
   sources (section 3.1). Both record **time in bed, not time asleep**. They
   are treated exactly like `inBed`: `quality: .estimated`, turned into time
   asleep by section 3.2 and not here, used only where no `asleep*` samples exist, and
   preferred over HealthKit `inBed` for the same time. If the user edits one,
   it becomes a hand entry under rule 5.
6. An episode belongs to the calendar day (user's current time zone) in
   which it **ends**. Episodes shorter than 3 h that end between 10:00 and
   20:00 are naps: they count toward that day's total and feed the model
   normally. Key every date by its own local start of day. If a clock
   change skips midnight, the first valid time on that date can be 01:00.
   Use the next date's actual start for the following key. See the
   [Santiago regression](RESEARCH.md#local-dates-and-input-checks).
7. **"I didn't sleep"** (decided 2026-11-13). The user can mark the night
   ending on day D as not slept. This is a hand entry under rule 5: any
   main-sleep episode ending on D from another source is dropped, and naps
   on D are kept. The night counts as known: it is not filled (section 4),
   the debt ledger counts it with that day's naps as its only sleep, the
   regularity index treats it as awake, and the habitual schedule ignores
   it. Without this marker a real all-nighter is gap-filled as a normal
   night. Since the 3.1 revision the marker is normally set by motion
   detection ("no sleep detected"), not by the user; a hand-set marker
   and a detected one behave identically, and the user can remove either.
8. **Nap-only days** (decided 2026-11-13). A day on which only naps end
   (no main sleep, no rule-7 marker) does not know its night. The night is
   treated as missing: the model gets a filled habitual night plus the
   naps, output is low-confidence until the next recorded main sleep
   begins, the debt ledger skips the day unless section 3.3 fills it, and
   the regularity index skips it. A still phone during the day cannot establish a nap.

   **Quick entry.** Manual nap entry accepts minutes and a wake time. A duration with no time stays in the
   local journal, outside sleep, debt, regularity and energy. A quick entry
   that would join or overlap existing sleep or fall outside rule 6 stays
   out of the sleep log until the user resolves it. See
   [nap evidence](RESEARCH.md#timing-and-the-limits-of-a-nap-timer).

### 3.1 Phone-only sources

Revised 2026-11-13 at the owner's direction: tracking is **fully
automatic**, in the manner of commercial phone-only sleep apps. The user is
never asked to confirm a night. Wrong nights are corrected afterwards by
editing. This replaces the earlier "suggest and confirm" design.

**Evidence status.** [Borger et al.](https://pmc.ncbi.nlm.nih.gov/articles/PMC6662846/)
compared touchscreen events with wrist actigraphy and sleep diaries.
[Cuttone et al.](https://doi.org/10.1371/journal.pone.0169901) studied screen
events and compared their model to armband estimates. This app uses stored
motion and step history. A [2025 comparison of phone sensors,
diaries and actigraphy](https://pubmed.ncbi.nlm.nih.gov/40811800/) examined
bedtime, rise time and time in bed in young adults. The EARS app used
accelerometer, gyroscope and light data. Similar group averages still
allowed disagreement on individual nights. That study does not validate
our stillness and step rule or show that a still phone means its owner
is asleep. The rule below is therefore
a **display convention**, recorded in `DisplayConventions.swift`: it must
not be described as sleep detection or as scientifically validated, and
every night it produces is labelled "estimated time in bed".

Sources, highest rank first (all below hand entries and `asleep*` samples,
all above HealthKit `inBed`):

1. **Automation-logged**: bedtime and wake-up recorded by App Intents from
   iOS Shortcuts automations or the in-app control. Optional; the app must
   work fully without them.
2. **Motion-detected**: derived from the phone's stored motion and step
   history with no user action.

**Detection rule for the night ending on day D.** Applied only when D has
no night data from a higher-ranked source and no hand entry.

- Search motion history from 18:00 on D−1 to 14:00 on D, or to now if
  earlier. iOS keeps about seven days.
- Stationary counts as still. Walking, running, cycling or automotive
  flags take priority if Apple reports several flags. A record with every
  flag false is movement of no known type, per [Apple’s discussion](https://developer.apple.com/documentation/coremotion/cmmotionactivity).
  It counts as movement, except where it holds for **15 min or more without
  steps**, which counts as still. See "Second rule" below.
  An explicit [unknown state](https://developer.apple.com/documentation/coremotion/cmmotionactivity/unknown)
  means the OS cannot classify motion. It does not establish that a phone was off.
- An unknown interval between stationary intervals can maintain continuity
  if no steps conflict. The unknown time cannot supply the one-hour
  minimum, start or extend an edge, establish a wake-up on its own, or
  contribute to the 90% coverage requirement for automatic zero. The
  existing brief movement rule below still applies to short interruptions.
  This is a product convention to test. See [research notes](RESEARCH.md).
- The still signal is smoothed first: the phone is still where it was still
  for more than half of a centred **5 min** window. Shorter nudges vanish
  and longer spells keep their exact edges.
- Only still blocks **longer than 30 min** are kept (a block still under way
  when the search ends is kept whatever its length). Movement shorter than
  15 min between kept blocks is then bridged. Revised 2026-12-15; see
  "Choice of block and gap" below.
- Candidates are still stretches of at least **1 h** after subtracting
  explicit unknown time from the qualifying duration. Their midpoint falls
  between 22:00 and 10:00 local time. The longest is taken as the night.
- Three outcomes:

| Motion history for the window | Result |
|---|---|
| A candidate exists | Logged automatically as a motion-detected episode, `quality: .estimated` |
| History covers the window and there is no candidate | **No sleep detected**: a rule-7 marker with origin "detected". The phone moving all night is treated as evidence the user was awake |
| No history, or it does not cover the window (permission off, unavailable, gaps) | Missing: gap-filled as in section 4, low-confidence. Absence of data is never read as an all-nighter |

- "Covers the window" (agreed with the user 2026-11-13, a convention):
  motion history arrives as state changes. A known state lasts until the
  next record or the end of the search. For automatic zero, at least 90%
  of the elapsed search window must have a known state. A qualifying
  night can be logged even with less coverage of the full window.
- Step history can only be read as totals over a range, so it is read in
  5-minute slices. A complete group of 12 slices with zero steps can be
  resolved from a single query. Active or incomplete groups use individual
  queries. A positive slice counts as movement with one exception approved
  on December 25, 2026. Ignore exactly one step when explicit stationary
  activity covers the entire five-minute slice. A partial slice, missing
  start, unknown, unclassified or moving segment keeps the step. This
  convention addresses recurring one-step readings that fragmented
  stationary nights in a private replay. It may hide a real brief waking.
  It applies to new decisions and replays. Keep the migration counter at
  2 so the change does not reopen settled nights.
  An unavailable slice contributes
  no step evidence. Only the activity history supplies coverage. Steps and
  motion share the Motion & Fitness permission, and iOS keeps up to
  seven days of each.
- **Timing.** Choose the longest candidate before checking whether it
  has ended. Until 14:00 it needs a subsequent continuous 15 min of
  movement. Retained step slices can supply movement. Discarded brief
  still blocks and unknown time alone cannot. At 14:00 use the longest
  candidate even without a confirmed wake. "No sleep detected" is
  provisional from two hours after habitual wake time. A later candidate
  replaces it before the window closes at 14:00.
- **Opening the app in the morning** (approved by the owner 2026-12-25, a convention).
  The 15 min of movement above is why a night used to stay missing when the app was
  opened right after waking. Someone with the app open is up, so while it is in front an
  undecided night is shown as it stood when the app was opened: the longest
  candidate up to then, ending no later than the opening. It is labelled "Last night
  so far" and stays provisional. The app looks again every 5 min while open. Once movement
  confirms the waking the label goes, and if the owner sleeps again the longer night
  replaces it. Debt and predicted energy use the night so far in the meantime. An opening
  says nothing about waking, and the ordinary rule applies, when it comes **before the
  usual mid-sleep** (section 2), where it may be the last look at the phone before bed, or
  when the still stretch is **under 3 h**, the limit between a nap and a night (rule 6).
  Checked by replay on the phone's motion history of December 18 to 24: on the three mornings with
  an opening before the night was confirmed, it gave the start and end that detection
  later settled on, to within seconds. Three mornings are a check, not a validation.
- **Back-fill.** On first run and after any gap in use, every undecided
  night in the available history is evaluated in one pass. Resolve closed
  windows first. Use prior nights in the 28 loaded dates, including newly
  resolved nights, for the section 2 median that sets today's provisional
  deadline. Today's unfinished night cannot set its own deadline.
- **Corrections.** The user can edit or delete any detected night or
  remove a detected "no sleep" marker. Suppress the original detection
  even if the user moves it to a different day or turns it into a nap.
  Saving a new typed or automation main interval supersedes the motion
  estimate for that night even after permission is revoked, unless it is
  a short entry (below). Logging a
  separate nap preserves the night. Only a hand correction can override
  a hand-set zero. Deleting all data closes the seven wake dates ending
  today to detection, because iOS still holds their motion history.
  Detection resumes with the next wake date.
- **Short entries** (decided with the owner 2026-12-18, a convention).
  Typed sleep under 3 h that is not a nap, such as an evening doze,
  replaces the motion estimate of the date it ends on only if the two
  overlap. Sleep under 3 h logged with a bedtime and wake-up tap, which may
  be a mistaken tap, never replaces it. Otherwise both are kept, time they
  share is counted once, and the short entry doesn't stop detection for
  that night.
  Typed or logged sleep of 3 h or more always replaces the estimate. Three
  hours is the limit that already separates a nap from a night (rule 6).
  It applies to the joined episode, so entries less than 30 min apart count
  as one (rule 3). If a short typed entry lifts a hand-set "I didn't
  sleep", motion still doesn't fill that night.
- **Wake-up taps** (decided with the owner 2026-12-18, a convention). A
  bedtime tap sets the earliest start of a detected night. Motion may use it
  before the owner taps that they are awake. Until that night's search
  window closes at 14:00 the tap still counts: the two taps are logged as
  one automation entry, which ranks above motion. A wake-up tap forgotten
  until noon therefore counts the morning as time in bed.
- **Fall-asleep allowance.** An optional setting, default 0 min, that
  trims the start of automation-logged and motion-detected episodes. It is
  the user's own statement about themselves, not an estimate by the app;
  when non-zero the explainer says so.
- Naps are not detected (rule 8 stands): a phone lying still in the
  daytime is usually on a desk.

**Choice of block and gap (2026-12-15).** The first rule bridged every short
movement with no minimum block, so a phone on a table, picked up now and
then through the evening, made one stretch from 18:00 to morning (13 h for a
7.5 h night). The owner asked for the most accurate option. The order of
steps (drop short blocks, join across gaps, take the longest) and the 30 min
block follow van Hees 2018 (HDCZA), a **wrist** accelerometer method
compared with polysomnography. That validation does not carry over to a
phone. Their 60 min gap was not adopted: phones lie still in the evening far
more than wrists do. Options were compared on invented phone nights
(4,000 per scenario; the scenarios are assumptions, not data). Share of
nights more than 1 h off:

| Block, gap (min) | Typical | Phone very quiet in evening | Phone in bed, 4–9 disturbances | Up at night |
|---|---|---|---|---|
| none, 15 (old) | 55 % | 68 % | 55 % | 76 % |
| **30, 15 (used)** | 12 % | 42 % | 77 % | 64 % |
| 30, 60 (van Hees) | 47 % | 96 % | 49 % | 46 % |
| 60, 15 | 14 % | 33 % | 96 % | 69 % |

These historical simulation percentages are not reproducible from the
checked-in files. Among the displayed options, 30/15 has the lowest
unweighted average fraction over one hour off. This table cannot establish
the lowest mean absolute error or rank settings for a specific user. Weak spots: a phone disturbed often in bed, and more
than 15 min up in the night (only the longer part is kept). Real nights
compared with the owner's own record should replace this table.

The [single-interruption check](RESEARCH.md#single-interruption-check)
enumerates positions of one disturbance in a specified interval. It
reproduces the consequences of the rule, including false zeros against
short diary intervals. It cannot recover these historical percentages.

**Second rule (2026-12-17).** Real nights from the owner's phone showed two
faults. A nudge lasting seconds could cut a block below 30 min, and the
pieces were then dropped. And long unclassified records, up to two hours
without a step, were read as the user being up.

- **Smoothing.** van Hees 2018 (HDCZA, steps 3–5) takes a 5 min rolling
  median of wrist-angle change before applying the 30 min block. The first
  rule left that step out. We take the median of the still signal itself,
  which is our adaptation. Their validation used wrists.
- **Long unclassified records.** Our assumption, against Apple's wording.
  In the owner's data such records are short and change constantly while the
  phone is in use, and long while it lies in bed. Cut-offs of 10 and 15 min
  gave the same nights.
- **Check.** The rule was fixed on six nights, then compared on a seventh
  it had not seen. It came much closer than the first rule to the owner's
  reference, another phone app they consider roughly right. That is not a
  validation. Personal times are never recorded in this repository.
- **Still open.** A phone lying still while its owner is up, for example on
  a laptop, still reads as time in bed, unless they log a bedtime or open the
  app that evening (see "App use" below).
- Nights already decided are decided once more after a rule change, if their
  whole window is still in the phone's history. Hand entries, removed
  detections and older nights are left alone.

**Signals considered and not used (2026-12-17).**
- *Screen activity.* Apple's Screen Time tools need a capability that free
  developer teams do not get, and the [report extension](https://developer.apple.com/documentation/deviceactivity/deviceactivityreport)
  may not pass activity data to the app.
- *Microphone.* iOS does not let an app start recording from the
  background, so it needs an action every night. The apps that have been
  compared with polysomnography gave mixed results for sleep and wake.
- *Health.* Holds nothing here without a watch or another tracker.
- *Raw accelerometer recording* (`CMSensorRecorder`) is available on the
  owner's iPhone. It may help when the phone is on the mattress, but a
  nightstand hides body movement. Not built.

Staples 2017 estimated sleep from phone accelerometers: duration correlated
with self-report (r = 0.69) but was overestimated, with no polysomnography
or actigraphy to check against. It does not validate this rule.

Known failure cases to list in the explainer: lying still but awake counts
as sleep. A phone left in another room may appear still for hours.
Sleeping in a moving vehicle can look like no sleep, and
using the phone in bed shortens the detected night.

Actual time in bed includes time awake. Counting it as sleep can
understate debt. Phone estimates may err in either direction. The optional
fall-asleep allowance comes from the user and is 0 by default. Section 3.2
derives the estimate that fills the gap, and the app applies it. The next
improvement under section 1.1 is the detected start itself: the
owner's own corrections are data about their own sleep onset, and the largest
known errors of this rule are laptop evenings where the start is hours too
early. Any correction derived from their nights is a best estimate, carries its
range, and is kept only if it lowers the error on the held-out nights in
`private-sleep/analysis/`. See "M7 — Accuracy first" in [ROADMAP.md](ROADMAP.md).

A bedtime logged without a wake-up sets the earliest possible start for the
detected night (2026-12-17). Motion supplies the wake-up, and can still
move the start later. The night stays motion-detected, so the fall-asleep
allowance applies. It is ignored if it would leave less than an hour.

**App use (2026-12-18).** Asked for by the owner after a still phone beside a
laptop added hours to a night. Someone with the app open is up, so each
evening use sets the earliest possible start, as a logged bedtime does. The
app stores the moments it comes to the front and leaves it. Launches that iOS
makes in the background don't count. The moments stay on the phone for nine
days, are not exported, and go with "Delete all data".

- A use counts as evening until **1 h** after the usual bedtime (section 2
  median of the nights before), or within 1 h of the start found so far. With
  too few nights for a median only the second part applies. The hour is a
  convention (`DisplayConventions.appUseEveningMargin`), not from a paper.
- Later uses read as a check in the middle of the night and change nothing.
  At least 1 h of the night must remain.
- The detector itself is unchanged, and so is its rule version. No earlier
  night has a recorded use, so there is nothing to decide again.
- It can be wrong. On a night that starts much earlier than usual, checking
  the app before the usual bedtime cuts off the sleep before it. It does
  nothing on evenings when the app is not opened.

A bedtime logged by a Shortcuts action and still open after 16 h is closed
and discarded in favour of motion detection for that night (a display
convention: a missed wake-up is likelier than a 16 h sleep).

### 3.2 Estimated time asleep (2026-12-22)

**The mismatch.** Every automatic source this app has records time in bed, or
something close to it (section 3, rule 5a). Everything downstream is about
time asleep: the sleep need of 7–9 h in Watson 2015 and Hirshkowitz 2015 is
sleep, the debt ledger subtracts sleep from that need, and the three-process
model's recovery of S was fitted to sleep, not to lying down. Counting an
interval of lying still as sleep therefore overstates sleep and understates
debt, every night, by roughly a seventh of the time in bed. It was the largest
systematic error in the app, and it was left in place until then only because the old
rule forbade an unsourced efficiency factor. Section 1.1 step 3 allows a
sourced one.

**The source.** Boulos MI, Jairam T, Kendzerska T, Im J, Mekhael A, Murray BJ.
Normal polysomnography parameters in healthy adults: a systematic review and
meta-analysis. *Lancet Respir Med* 2019;7(6):533–543 (PII
S2213-2600(19)30057-8), Tables 2 and 3: 169 studies, 5273 healthy adults,
random-effects pooled means with 95% confidence intervals.

| Parameter | Whole sample | Age 18–34 |
|---|---|---|
| Sleep efficiency | 85.7% (84.8–86.6), k=147 | 89.0% (88.0–90.0), k=65 |
| Sleep onset latency | 15.4 min (14.2–16.7), k=124 | 14.3 min (12.5–16.1), k=58 |
| Wake after sleep onset | 48.2 min (43.8–52.6), k=94 | 32.1 min (28.2–36.1), k=42 |
| Total sleep time | 394.6 min (388.4–400.8) | 410.6 min (404.5–416.6) |

**The estimate.** Time asleep is the detected interval's duration times a
sleep efficiency of **0.857**, anchored at the observed wake time, so the
estimated onset moves later and the wake does not move at all.

- *Why the whole sample and not an age band.* The app does not ask the
  owner's age and has no published reason to (section 4). The two bands
  differ by 3.3 points of efficiency, 16 minutes on an eight-hour night,
  which the range below covers.
- *Why anchored at wake.* The wake end is the one the phone sees most
  directly — the first movement of the morning — and the errors measured on
  the owner's own nights are larger at the start than at the end. Putting the
  estimated wakefulness at the start also matches its two largest components:
  onset latency, which is at the start by definition, and the fact that wake
  after sleep onset is concentrated in the second half of the night, where it
  overlaps the morning the phone already sees.
- *Why one factor and not onset latency plus wake after sleep onset
  separately.* Efficiency is the pooled ratio the studies report directly.
  Adding 15.4 and 48.2 minutes to an eight-hour night gives 86.8%, which is
  within a point of the pooled 85.7%, so the two routes agree; the ratio
  needs no assumption about where in the night the waking falls.

**Likely range.** For eight hours in bed the estimate is 6 h 51 m asleep. The
pooled confidence interval gives 6 h 47 m to 6 h 56 m, and the age bands
widen that to about 6 h 51 m to 7 h 07 m. Take **6 h 45 m to 7 h 10 m** as
the honest range: a quarter-hour either side.

**What it rests on, and what it does not.** These are laboratory
polysomnography nights, where the first night in a sleep laboratory lowers
efficiency (84.2% first night against 89.3% later), and the owner sleeps at
home. They are group means, not a measurement of this person. And they are
measured from lights out, where this app measures from the phone lying still,
which is not the same boundary: a phone put down after getting into bed makes
the interval shorter than time in bed, and a phone left still after getting up
makes it longer. Both were seen in the owner's own nights. So this estimate
corrects a bias whose size is published but whose starting point is itself
uncertain by about half an hour (section 3.1).

**How it is judged.** Nothing can judge it from the phone alone — that is the
honest position, and the app says so. It would take a night measured another
way: the owner's own report of how long they lay awake, a check-in on waking,
or a wearable. Until then it rests on the studies, and either setting is a
claim: applying it claims the published bias, and not applying it claims a
sleep efficiency of 100%, which no study supports for anyone.

**On in the app since 2026-12-22**, the owner's choice after seeing what it does
to their own nights. `SleepEstimates.live` sets `applyEfficiency`, and the app
passes it. The package default stays `.off`, so a caller has to ask for it.

### 3.3 A night nobody knows (2026-12-22)

**Two answers to the same question.** Until 2026-12-22, a night with no data
gave the model a night of the **sleep target** at the habitual times, while the
debt ledger skipped the day and left the balance where it was. So the curve said
they slept and the debt said nothing happened, from the same missing night. One
of the two had to be wrong.

**The target is not an estimate of behaviour.** The sleep need is what the
person is aiming for, set in Settings and defaulting to 8 h. What they
actually do is in their own history. For someone who habitually sleeps six
hours with a target of eight, filling the gap with eight hours invents two
hours of sleep they have never had. The fill should be the best estimate of
what happened, and under section 1.1 the first rung of the ladder is their own
data.

**The estimate.** A night with no data **between two nights that were
recorded** is filled with the **median time asleep over up to 14 of the latest
recorded nights**, ending at the habitual wake, and the debt ledger fills the same
night rather than skipping it. Time asleep means after section 3.2, so a filled
night counts for exactly what a recorded night of the usual length does, in the
model and in the debt. Naps logged that day are added, as on any other day. The
day stays low-confidence in both, and the ledger marks the entry
`filledFromUsualNight` so the UI can say the balance rests on a guess.

- *Only a gap inside the history.* A day before the first recorded night is
  not a missing observation: the app was not watching, and filling it would
  extend the history backwards. Those days keep today's behaviour, the target
  in the model and nothing in the ledger. Without this the sparse fixture
  filled nine of fourteen days from five recorded nights, which is a debt made
  mostly of guesses.
- *The debt waits for a later night.* A day after the last recorded night may be
  a night still to come. The ledger skips it until a later night is recorded. The
  model can't wait, because it needs some sleep to run on, so it assumes the usual
  night there too.
- *And only while the window is mostly measured.* The fill applies only when at
  least `DisplayConventions.debtFillMinimumNights` of the fourteen days hold a
  recorded night. That is a convention, not science: the balance should rest on
  more measurement than guesswork, and seven of fourteen is the majority that
  `regularityMinimumDays` and `shortNightMinimumNights` already ask of the same
  window. Below it, the ledger skips unknown days and the model fills with the
  target, exactly as before.
- *Why the median and not the mean.* The same reason `HabitualSchedule`
  already takes medians for onset and wake: one 14-hour reading from a phone
  left on a desk should not move the usual night.
- *Why up to 14 nights.* It is what the habitual schedule already uses
  (section 2).
- *Where the target still rules.* The rested reference simulation in section 6
  keeps using the target, because "rested" is defined as sleeping the target,
  not as sleeping what they usually do.

**Likely range.** The whole difference between the target and the median
night: nothing when they coincide, and hours when they do not. For a user who
habitually sleeps short, it is the difference between a debt that grows while the phone misses nights and one that does not.

**Corrected 2026-12-23.** The first version, installed on December 22, differed
from this section in four ways. The ledger also filled days after the last
recorded night, so a night's debt appeared at midnight. The model was given the
usual time in bed rather than time asleep. The ledger charged the fall-asleep
allowance twice on a filled night. And it left out that day's naps.

**How it is judged.** On the days the fill covers, nothing can judge it —
that is what "no data" means. It is judged indirectly: the fill should make
the days around a gap continuous rather than stepped, and a night the owner
later types in replaces it outright.

**On in the app since 2026-12-22**, the owner's choice, through
`SleepEstimates.live`. The package default stays `.off`, where the ledger skips
unknown nights and the model fills with the target.

## 4. Alertness model (v1): Three-Process Model

Sources: Åkerstedt & Folkard 1997; Åkerstedt, Folkard & Portin 2004;
Åkerstedt et al. 2008 (sleep-recovery "brake"); Ingre et al. 2014, which
prints the full equation set (eqs 1.1–1.8) and was co-authored by Åkerstedt.
The model extends the two-process model (Borbély 1982) and was validated
against subjective alertness and performance. Output is on a 1–21 scale
(2004 abstract and p.A77; 2008 abstract; the 1997 paper used 1–16). On it,
"3" is extreme sleepiness, "14" high alertness, and "7" a sleepiness
threshold where EOG slow eye movements appear (2004 p.A77).

**Version implemented (v1):** S with the 2008 brake + C + U. Sleep inertia
W is implemented but **off by default**. The 2004 paper says W is "presently
excluded" from predictions, and the 2014 validation found that adding W
worsened the fit ("the default parameters of process W were exaggerated";
model 5c performed best among the default-phase component comparisons).
The paper also found better fits with adjusted phase and questioned U
once phase was individualized. Our midpoint rule with U is a separate
heuristic. It has no direct validation from that comparison.

Predicted alertness at time `t`:

```
A(t) = S(t) + C(t) + U(t)            (+ W(t) only if inertia is enabled)
```

**S — homeostatic component.** `τ` is hours since the last state change.

```
awake:   S(τ) = la + (S_wake − la) · e^(d·τ)                      Ingre eq 1.1; 2004 p.A76
asleep, S_sleep ≥ bl:
         S(τ) = ha − (ha − S_sleep) · e^(g·τ)                     Ingre eq 1.2
asleep, S_sleep < bl (brake):
         S(τ) = S_sleep + τ · g · (bl − ha)        for τ ≤ t_b    Ingre eq 1.3
         S(τ) = ha − (ha − bl) · e^(g·(τ − t_b))   for τ > t_b    Ingre eq 1.4
         t_b  = (bl − S_sleep) / (g · (bl − ha))                  Ingre eq 1.5
```

`S_wake` is S at the moment of waking, `S_sleep` is S at sleep onset. S is
integrated continuously across the whole sleep history, so short nights
carry into following days. Below `bl`, recovery is linear at the slope the
exponential has at `bl`. This stops the speed of recovery from growing
without limit after heavy sleep loss (2004 p.A77–78; 2008).

**Sleep need sets g.** The model handles habitual sleep need "by adjusting
the time constant of the S function to reach full recovery in the time
indicated as habitual sleep duration. The default value is 8 h" (2004
p.A78). The recovery constant is defined by recovery from 7.96 to 14.0 in
the habitual sleep length (Ingre 2014):

```
g(N) = ln( (ha − 14.0) / (ha − 7.96) ) / N        g(8) = −0.3813 /h
```

**C — circadian component** and **U — 12 h component**. `h` is local clock
time in hours, `p` the acrophase.

```
C(h) = Cm + Ca · cos( 2π (h − p) / 24 )             Ingre eq 1.7; 2004 p.A76
U(h) = Um + Ua · cos( 2π (h − p − 3) / 12 )         Ingre eq 1.8
```

The 2004 paper writes U as `mesor − Mu·cos(2π/12·(t − (p − 3)))`, "a 12-h
rhythm with an amplitude of 0.5 units … set 3 h before the acrophase of C".
That is the same curve, shifted by half a period. U's trough is at p − 3
(13:48 by default).

**W — sleep inertia** (off by default), `τ` hours since waking:

```
W(τ) = Wc · e^(Wd·τ)                                Ingre eq 1.6
```

The 2004 paper prints 0.65692. A log-base conversion is unconfirmed.
Use Ingre 2014’s −1.51 with its matching equation (see the parameter audit).
Tassi & Muzet 2000 report that, without major sleep deprivation, inertia
rarely exceeds 30 min. With these parameters W takes about 1 h 37 min to
rise above −0.5, which is another reason W is off.

Parameters (verified 2026-11-13; sources read are listed with each):

| Symbol | Value | Meaning | Source |
|---|---|---|---|
| ha | 14.3 | upper asymptote of S | 2004 p.A76; Ingre 2014 |
| la | 2.4 | lower asymptote of S | 2004 p.A76; Ingre 2014 |
| d | −0.0353 /h | decay of S while awake | 2004 p.A76; Ingre eq 1.1 |
| g | ln(0.3/6.34)/N, −0.3813 /h at N = 8 | recovery of S while asleep | 2004 p.A76 (0.381), p.A78; Ingre 2014 |
| bl | 12.2 | brake point: recovery linear below it | 2008 abstract; Ingre eqs 1.3–1.5 (2004 used 12.5) |
| Cm, Ca | 0, 2.5 | circadian mesor, amplitude | Ingre eq 1.7; 2004 p.A76 (M = 2.5) |
| p | 16.8 h | circadian acrophase (default) | Ingre 2014 (the 2004 paper gives no default) |
| Um, Ua | −0.5, 0.5 | 12 h component mesor, amplitude | Ingre eq 1.8; 2004 p.A77 (amplitude) |
| Wc, Wd | −5.72, −1.51 /h | inertia magnitude, decay (off by default) | Ingre eq 1.6 |
| 7 | — | sleepiness threshold on the 1–21 scale | 2004 p.A77; Åkerstedt & Folkard 1995 |

**Behaviour on a regular schedule.** With these parameters, a regular
23:00–07:00 sleeper's curve rises from waking to a single maximum in late
afternoon (about 16:40), then falls. U only flattens the late-morning slope.
**v1 produces no morning peak and no afternoon dip on a regular schedule.**
This is consistent with alertness being relatively stable across a rested
waking day (Goel 2013) and with the dip being modest and person- and
schedule-dependent (Monk 2005; Bes 2009). However, the literature does
describe a real post-noon dip, a late-morning high and an evening wake
maintenance zone in many people (Lavie 1986; Bes 2009). v1 does not
reproduce these: a model limitation, not evidence that they are absent. The
timing of the evening high relative to bedtime varies by hours between
people (Shekleton 2013).

**Initial condition.** The forecast includes the display date and the
14 previous dates. Start at the steady state of a regular `N`-hour
schedule. For a recorded or filled first night, use the steady-state
onset value at its start. If the first night is explicitly or automatically
marked zero, use the steady-state waking value at the previous date's
habitual wake. Count elapsed time from there, including across clock
changes, until an actual or filled sleep begins. This boundary assumption
adds no sleep to the history. It keeps the same starting point for the
curve, live point and check-ins even when no sleep intervals follow.
See [the numerical check](RESEARCH.md#leading-zero-sleep-nights).

**Nights with no data** (decided 2026-11-13). A day inside the simulated
range whose night is unknown (no main sleep and no "I didn't sleep" marker,
section 3 rules 7 and 8) is treated the same way; any naps on it are kept. The
model assumes a habitual night of exactly `N` hours ending at the habitual
wake time on that day, and output from that night until the next recorded
main sleep begins is marked `lowConfidence`. This is an assumption, not
data, and the UI says so. A real all-nighter is invisible unless marked by the
user or detector (rule 7). With the estimate in section 3.3 on, as it is in the
app, nights after the first recorded one use the usual time asleep instead of
`N`, and the debt ledger fills the gaps between recorded nights the same way. A
filled night ends at the habitual wake time and starts that many hours earlier. The same rule places the nights of the
rested reference simulation in section 6 (a display convention).

**Personalising phase.** The default `p = 16.8` assumes a conventional
schedule. Shift it by the user's habitual mid-sleep relative to a reference
mid-sleep of 03:00: `p_user = 16.8 + (midSleep − 3.0)`, clamped to ±4 h.
This is a **heuristic** in the spirit of chronotype-from-mid-sleep
(Roenneberg 2003), not a measured circadian phase. Use the 14-day median so
one late night does not move the curve. Label it as a heuristic in-app.

**Morning or evening question** (owner's decision, 2026-12-16). If the user
rates their own type, the forecast uses Ingre 2014 model 6d as published:
braked S + C, no U, with C at the phase for that group (14.61, 15.28, 15.95
or 16.62 h from morning through extreme evening type). This replaces the
midpoint heuristic. The two are never combined, since no source supports
that. "Not sure" keeps v1. The same model and phase set the rested peak.

- **Evidence.** Table 2, 5744 ratings from aircrew: residual SD fell from
  1.417 (5c, fixed phase) to 1.362 (6d) on the 1–9 sleepiness scale, about
  4%. Most of that came from moving the average phase to 15 h (6a, 1.373).
  The question itself added about 1%. Say "a little more accurate".
- **Limits.** Exploratory, fitted and tested on the same ratings, with few
  at night, and the authors ask for independent validation. It was never
  compared with our midpoint heuristic. The phase is fixed in local time,
  so it does not follow someone who sleeps at unusual hours.
- **Scale.** Table 2 maps a score of 7 to 6.46 (5c) and 6.55 (6d), so the
  low-energy level of 7 is kept.
- The paper's fifth answer, extreme morning type, had no reported phase.
  We don't offer it. Our wording is our own. The paper printed none.

**Inputs not in v1.** Age, caffeine and planned naps. We found no published
evidence that age improves this model. Published caffeine models address
several outcomes, including vigilance, subjective fatigue and sleep timing, and
none translates a caffeine timestamp into this alertness scale as published.
See the [model comparison](RESEARCH.md#caffeine-models-and-dose). Only a nap
placed on the sleep timeline enters the calculation, subject to section 3.

Section 4.W adds an estimate for known caffeine amounts. Meals and
exercise are queued as best estimates in "M7 — Accuracy first"
([ROADMAP.md](ROADMAP.md)): a published model reproduced in its own units and
then mapped to this scale with the mapping stated, or a size-and-timing
estimate derived from measured study results, in either case labelled, ranged,
switchable, and absent from the curve until this file derives it. Age stays
out while nothing supports a direction for it.

**Known limitation.** Under sustained restriction this model's S settles to
a new steady state within a few days, whereas laboratory data show deficits
still growing after two weeks (Van Dongen 2003). The 2008 brake was added to
reduce this gap but does not remove it. So v1 understates the cost of
long-running debt. That is why debt is shown as its own number (section 5)
and why the model sits behind a protocol.

**v2 candidates.** The unified model of performance (Rajdev 2013), designed to
reproduce chronic restriction and total deprivation together. McCauley 2013
does so too. It was reproduced and compared, and is used beside v1, not in
place of it (section 4.2). Also SAFTE (Hursh 2004), revised for "the unexpected
persistence of performance effects following chronic sleep restriction"; to
evaluate, from published equations only (section 4.1 says what has been
checked). Implement any of these only from the papers' published equations and parameters, as a second
`AlertnessModel`, and compare against v1 with the golden tests before
switching.

**Phase sensitivity.** The research command `sleep-curve --variants`
uses the component choices from Ingre 2014, Table 2, models 5c, 6c and 6d.
The four group phases in the Results near Figure 6 are 14.61, 15.28,
15.95 and 16.62 local hours from morning through extreme evening type.
Both the mesor and amplitude of U are removed for 6d. These are hypothetical
comparisons only. [See the results](RESEARCH.md#comparing-forecast-assumptions).

### 4.1 Planned evaluation: SAFTE as the schedule model

The owner wants a daily energy schedule with distinct zones (grogginess,
morning peak, afternoon dip, evening peak, wind-down), as commercial apps
show. v1 produces none of them on a regular schedule (see the literature note
above), and the literature says most people really have them, so v1 is the
inaccurate option here. The Today screen still uses v1.

Under section 1.1 the zones no longer wait for one model that yields them all.
In order of preference: a published model that produces a zone (SAFTE, below,
is the leading candidate, and its own equations give an afternoon dip from
declining reserves — see the [restricted waking
calculation](RESEARCH.md#a-check-that-avoids-guessing-the-sleep-rules)); then
a published component added to v1 in its own units (sleep inertia W is already
implemented and off, and Ingre 2014 gives its equation); then a best estimate
of a zone's size and timing from measured study results, labelled and ranged.
Nothing is drawn in to match another app's screen, and a zone the chosen method
does not produce is still not shown. "M7 — Accuracy first" in
[ROADMAP.md](ROADMAP.md) carries this work.

Why SAFTE: it is published with its equations, was developed for the US
military and validated against laboratory performance data and railroad
accident risk, includes sleep inertia and a chronic-restriction term, and
its output is predicted cognitive effectiveness as a percentage of a
rested baseline, which is a published quantity that could replace the
display convention in section 6.

The original fixed-capacity equations below were checked against Hursh
2004. See [RESEARCH.md](RESEARCH.md) for the distinction between model
versions. Phase adaptation, edge cases and independent reproduction remain
open. No SAFTE predictions are shown in the app.

- Reservoir of capacity 2880 units, depleted while awake at a constant
  rate and refilled in sleep at an intensity that depends on reservoir
  deficit and circadian phase.
- Circadian term with a 24 h and a 12 h cosine,
  `c = cos(2π(T − p)/24) + β·cos(4π(T − p − p′)/24)`, with `p` about 18:00,
  `p′` about 3 h and `β` about 0.5. The 12 h weight relative to the 24 h
  term is larger than in the three-process model. With the original
  fixed phase, a dip can arise from the interaction with wake depletion.
  See the [restricted waking calculation](RESEARCH.md#a-check-that-avoids-guessing-the-sleep-rules).
- Effectiveness `E = 100·(R/Rc) + C + I`, where the circadian amplitude
  grows with reservoir deficit and `I` is a sleep-inertia term decaying
  over roughly the first hours after waking.

Evaluation procedure:

1. Verify the equations and every parameter against the primary source;
   report confirmed / corrected / could not check, as in M1.
2. Implement as `SAFTEModel` behind `AlertnessModel`. Do not alter
   `ThreeProcessModel`.
3. Golden tests for whatever the source publishes (worked examples, figure
   values), plus the existing behavioural tests where they apply.
4. Extend the `sleep-curve` CLI to print both models side by side for the
   presets (regular, 6 h, deprived, shifted).
5. Report to the user, for a regular schedule: which zones each model
   produces under the section 7 prominence rule, at what times, and where
   the models disagree. The user chooses the model. If SAFTE cannot be
   verified from accessible sources, say so, and fall back to the next step of
   section 1.1 — published components added to v1, then best estimates for the
   zones — rather than to v1 unchanged.

Zones are shown only where the chosen method produces them, each labelled for
what it is. No zone is drawn in to match another app.

#### 4.1.1 The original model as implemented, and the three gaps

Steps 1 and 2 are done as of 2026-12-22. `SAFTEModel` implements the original
fixed-capacity equations on a one-minute grid, behind `AlertnessModel`, in its
own units (percent of a rested baseline). `ThreeProcessModel` is untouched and
still drives every number on screen.

```
R(t+1) = R(t) − K·Δt                        awake, K = 0.5 units/min     Eq 1
R(t+1) = R(t) + SI(t)·Δt                    asleep                       Eq 2
SI     = 0.0026564·D − 0.55·c,  D = 2880 − R,  capped above at 4.4      Eqs 3–4
SI     = 0 for the first 5 minutes of every sleep bout                  Eq 4 note
I(t)   = −5·exp(−0.04·t / SI_wake),  t = 0…120 minutes awake             Eq 5
c(T)   = cos(2π(T − p)/24) + 0.5·cos(4π(T − p − 3)/24),  p = 18:00       Eq 6
E(t)   = 100·R/2880 + (7 + 5·D/2880)·c + I                             Eqs 7–8
```

Hursh et al., *Fatigue Models for Applied Research in Warfighting* (2004),
checked line by line in
[RESEARCH.md](RESEARCH.md#safte-review-and-implementation). The revision on p. 7
(Eq. 10) is **not** implemented: it changes capacity during sleep, raises
feedback to 0.00312 and lowers the cap to 3.4, and mixing it with the original
constants would be neither version.

Three things the printed equations do not settle. Each is now a best estimate
under section 1.1 rather than a reason to leave the model out, each has a
switch in `Estimates.swift` that restores the literal printed behaviour, and
each is in the register in section 1.1.

**Gap 1: restoration can come out negative, and the level can pass capacity.**
Raw `SI` is negative whenever the deficit is small and the oscillator is high —
at full capacity at 20:00 with the initial phase it is −0.714 units/min — which
would mean sleep taking units out of the reservoir. The authors print an upper
cap of 4.4 and no floor, and the prose beside Eq. 4 states a range for `c` of
±1 that the printed Eq. 6 parameters exceed (the true extrema are ±3√3/4).

*Estimate:* bound restoration at both ends. The rate is floored at 0, so sleep
never depletes the reservoir, and the level is kept within the 0 to 2880 units
the paper defines, so it neither exceeds a full reservoir nor passes an empty
one. *Rests on:* the
model's own account of sleep as the only restorative process, and the fact
that the negative region exists only when the reservoir is nearly full, where
there is nothing left to restore; the authors' own cap shows they bound the
rate where the linear form runs past its meaning. *Likely range:* the
alternative is the literal negative rate, so the truth for a full sleeper lies
between no change and a loss of about 0.7 units/min, 42 units an hour, which is
1.5 points of effectiveness an hour. It only binds near a full reservoir.
*Judged by:* a test that a night of normal sleep never lowers the reservoir,
and by the owner's own nights once they are collected, where the two settings
can be compared directly.

**Gap 2: sleep inertia divides by zero.** Eq. 5 divides by the restoration rate
at waking. With gap 1's floor, or with a bout shorter than the five-minute
delay, that rate can be zero.

*Estimate:* take the limit of the published equation as the rate approaches
zero from above, which gives the full −5 point penalty at the moment of waking
and nothing after it. *Rests on:* Eq. 5 itself — the rate appears only in the
denominator of the exponent, so a lower rate already means faster dissipation,
and zero is the continuous limit of that. [Hursh and Balkin's response, p. A58](https://asma.kglmeridian.com/downloadpdf/view/journals/asem/75/3%3ASupplement/article-pA57.pdf#page=2)
describes exactly this shape: a constant initial penalty whose dissipation
depends on intensity. *Likely range:* between instant dissipation and the full
120-minute window the equation allows, so at a given minute after waking the
penalty is between 0 and 5 points. *Judged by:* grogginess is one of the zones
the owner asked for, so their own check-ins in the first hour after waking are
the measuring stick; until then the app states that the depth of grogginess is
an estimate.

**Gap 3: the phase does not move.** The 2004 paper gives an initial phase of
18:00 and describes adaptation only in words. The exact rule is in neither the
paper nor the authors' overview; the earlier patent gives a worked midpoint
algorithm as an example, which the paper never identifies as its own.

*Estimate:* hold the phase fixed at 18:00 in local time, as v1 holds its
acrophase fixed (section 4). *Rests on:* the paper's own initial value, and on
the owner's routine, which is neither shift work nor travel. *Likely range:*
the patent's algorithm moves phase at up to one hour per day for a delay and
one hour per 1.5 days for an advance, so after a week of unusual hours a moving
phase could sit up to about 3 hours from a fixed one; for someone sleeping at
their usual times the difference is nil. *Judged by:* it cannot be judged from
a regular schedule at all, which is the honest answer — the app says so, and
the estimate is reconsidered only if the owner's recorded nights drift.

**What is reproduced.** Two independent implementations — `SAFTEModel` in Swift
and `check_safte_model.py`, which transcribes equations 1–8 from the paper
rather than from the code — agree on all 48 numbers of the `sleep-curve --safte`
report ([the results](RESEARCH.md#implemented-december-22-2026)). The report's
turning points reproduce the December 18 hand check to the minute: 09:25, 14:30
and 19:13 on a regular schedule, with an afternoon dip about 3.4 points deep.

**What the first estimate is worth, measured.** Over a full day and night of
each preset the bounded form differs from the printed equations by at most
0.016 effectiveness points, because an ordinary sleeper is never near a full
reservoir for long. It keeps the equations inside their meaning; it does not
move predictions.

**What this model does not do.** Restriction settles within about three days,
not a fortnight: nine tenths of the fall over fourteen six-hour nights lands in
the first three, because the reservoir's own feedback balances the nightly loss.
McCauley 2013 (section 4.2) and the unified model (section 4.3) both keep
worsening through the second week. So the models carry different strengths —
SAFTE has the shape of the day, the other two the shape of the fortnight — and
a swap trades one for the other. That trade is part of the owner's choice in
step 5, not something to settle quietly in the code.

**What is still not done.** No golden test reproduces a published figure or
worked example, because the paper's examples do not state their inputs
([why](RESEARCH.md#can-we-reproduce-the-day-seven-minimum)); the bounds checks
there are what stands in place of one. Nothing from this model reaches the
screen, and the choice between models is still the owner's (step 5 above).

**Wind-down is a behavioral reminder.** A [study of 28 young adults](https://pubmed.ncbi.nlm.nih.gov/21188265/)
found roughly two hours on average between dim-light melatonin onset
and sleep onset. A [separate study of 72 adults](https://pubmed.ncbi.nlm.nih.gov/32894981/)
found proportional bias in fixed-offset estimates. These findings do not
justify a personal hormone window. The 90-minute reminder is a convention.

### 4.2 Repeated short nights: McCauley 2013

A second published model, used for one thing: how much short nights are
predicted to add up. v1 stops changing after a few of them (section 4, "Known
limitation"). It feeds nothing else. The energy curve, debt, events and
reminders don't use it.

Output p is the expected number of lapses, reactions over 500 ms, on a
10-minute psychomotor vigilance test. More is worse. Input is time in bed.
Table 1, with α, μ and g taking their wake or sleep values:

```
dp/dt = α·(p + β·u) + g                                    (2)
du/dt = ηw·u  awake        du/dt = ηs·u + 1  asleep        (3)
ηs    = Ac/(Ac − 1)·ηw                                     (4)
g     = κ·(c + μ),  plus αs·β/ηs asleep                    (5)
c     = sin(2π·(t − φ)/24)                                 (6)
dκ/dt = λw·κ·(1 − κ/ξ)  awake     dκ/dt = −λw·κ  asleep    (7)
```

| Symbol | Value | Meaning |
|---|---|---|
| αw, αs | −0.028, −0.26 /h | build-up awake and recovery asleep |
| β | −0.26 /h | weight of the slow process u |
| ηw | 0.0074 /h | growth of u while awake |
| Ac | 0.84 (p. 1988) | share of the day awake beyond which lapses escalate |
| μw, μs | 0.33, −1.5 | circadian offset awake and asleep |
| φ | 21.2 h | circadian phase, local clock |
| λw | 0.49 /h | change of circadian amplitude |
| ξ | 1.09 /h | ceiling of circadian amplitude |

All from Table 2 except Ac, checked against the paper on 2026-12-22
([results](RESEARCH.md#mccauley-results)). The start is the paper's: a routine
that repeats every day (supplement section 3).

**What the app shows** (`ShortNightTrend`). For each of the last 14 days, the
mean of p from 2 to 14 h after waking (Figs. 6 and 7), less the same for eight
hours in bed every night at the usual wake time. Eight hours is the control
group of study A1, not the user's target. The authors advise against reading
p as an absolute level (p. 1993), so it isn't shown. The figure is rounded to a
whole lapse, because the model misses group averages by 2.29 (p. 1992).

Conventions of this app, not from the paper:

- Every stored day up to 64 is used. Before the first known night the routine is
  eight hours. A missing night also counts as eight hours, ending at the usual
  wake time, which makes the figure too low if it was short. The caption counts them.
- The trend ends at the last known night, and appears once 7 of the days shown
  are known.
- Time in bed runs from the start to the end of a main sleep or nap, before the
  allowance for falling asleep. A typed or Health entry counts from its own
  start, so it can be a little short.
- After a night with no sleep, the waking day starts at the usual wake time.

**Limits to state.** It is a group average from laboratory studies of healthy
young adults. It ignores the nightly target, morning or evening type, travel,
caffeine and grogginess after waking. It hasn't been tested on phone estimates.

### 4.3 Sleep debt over weeks and caffeine: the unified model of performance (2016)

A third published model, implemented on 2026-12-22 under section 1.1 because it
covers two things v1 cannot: performance that keeps worsening through a fortnight
of short nights, and the effect of a caffeine dose. Section 4.W uses only the relative shape of its caffeine term.

Sources, both read in full on 2026-12-22:

- Ramakrishnan S, Wesensten NJ, Balkin TJ, Reifman J. A unified model of
  performance: validation of its predictions across different sleep/wake
  schedules. *Sleep* 2016;39(1):249–262 (doi 10.5665/sleep.5358) — Table 2,
  equations 1–5b, and the study T1 fit (p. 254).
- Ramakrishnan S, Wesensten NJ, Kamimori GH, Moon JE, Balkin TJ, Reifman J. A
  unified model of performance for predicting the effects of sleep and caffeine.
  *Sleep* 2016;39(10):1827–1841 (doi 10.5665/sleep.6164) — Table 2, equations
  1–6b, and Table 3, every parameter with its standard error.

The input is scheduled **time in bed**. The output is group-average performance
on a 10-minute psychomotor vigilance test, as lapses (responses over 500 ms) or
mean response time. Higher is worse.

```
P(t)      = S(t) + κ·C(t)                                        39(1) eq 1
C(t)      = Σ a_i · sin( i·2π/τ · (t + φ) ),  i = 1…5            39(1) eq 2
dS/dt     = (U − S)/τw      awake
          = (L(t) − S)/τs   asleep                               39(1) eq 3
L(t)      = U · Debt(t),  held at or above −0.11·U              39(1) eq 4; 39(10) eq 5
dDebt/dt  = (Loss(t) − Debt(t)) / τLA                            39(1) eq 5a
Loss(t)   = +1 awake,  −2 asleep                                 39(1) eq 5b
Pc(t)     = P(t) · gPD(t, c)                                     39(10) eq 1
gPD(t, c) = [ 1 + Mc·(ka/(ka − kc))·(e^(−kc·Δ) − e^(−ka·Δ)) ]⁻¹   39(10) eq 6a
Mc = M0·c,   kc = k0·e^(−z·c),   Δ = t − t0,  c in grams          39(10) eq 6b
```

| Symbol | Lapses | Mean RT | Meaning |
|---|---|---|---|
| U | 18.4 (0.7) lapses | 497 (31) ms | upper asymptote of S |
| τw | 40.0 (3.2) h | 23.0 (3.2) h | rise of sleep pressure awake |
| τs | 2.1 (0.1) h | 4.0 (1.0) h | fall of sleep pressure asleep |
| S0 | 0.5 (0.7) lapses | 176 (15) ms | starting S |
| κ | 3.3 (0.3) lapses | 75 (7) ms | circadian amplitude |
| φ | 2.3 (0.3) h | 2.5 (0.2) h | circadian phase, local clock |
| τLA | 7.0 (1.7) d | 7.0 (2.6) d | rise and fall of sleep debt |
| L0 | 0.0 (0.0) lapses | 140 (14) ms | starting lower asymptote |
| a₁…a₅ | 0.97, 0.22, 0.07, 0.03, 0.001 | same | the five circadian harmonics |
| M0 | 9.86 (1.80) g⁻¹ | 3.59 (0.66) g⁻¹ | size of a dose's effect |
| k0 | 0.49 (0.17) h⁻¹ | same | how fast the effect fades |
| z | 1.63 (1.61) g⁻¹ | same | how a larger dose lengthens it |
| ka | 2.06 (0.36) h⁻¹ swallowed, 3.21 (0.78) h⁻¹ gum | same | absorption |

All from 39(10) Table 3. Only the lapses column is checked against the papers'
own figures; the mean-response-time column is implemented and reproduced between
our two implementations, but nothing yet tests it against published output. The
earlier fit to study T1 (39(1) p. 254: U 18.35, τw 40.00, τs 2.11, S0 0.00,
κ 3.26, φ 2.31, τLA 7.00 d, L0 −4.96 lapses) is kept in the code for checking
only; its L0 sits below the floor the later paper added.

**Starting state.** The papers compute S0 and L0 from the habitual routine rather
than fitting them freely, so the app iterates one day of the routine until the
state repeats, exactly as it does for v1 (section 4, "Initial condition").

**What is reproduced.** Two independent implementations — `UnifiedPerformanceModel`
in Swift, stepping the states piecewise-analytically, and `check_ump.py` in
Python, integrating them with Runge–Kutta — agree to three decimals on every
number in the `sleep-curve --ump` report ([the results](RESEARCH.md#unified-model-of-performance-2016)).
The caffeine factor's strongest moment matches the analytic
`ln(ka/kc)/(ka − kc)`.

**What it is not used for.** It feeds no number on screen. In particular:

- **There is no published conversion to this app's alertness scale**, any more
  than for McCauley 2013 (section 4.2). Mapping lapses onto the energy curve
  would be a convention of ours. The approved estimate uses a separate
  subjective study for magnitude (4.W). No lapse count enters energy.
- **The level is not interpretable, only differences within one run.** Both papers
  add a per-study constant δ to the model's output before comparing it with data.
  With the published parameters a settled 8 h sleeper is predicted 1.7 lapses at
  waking and a late-rising 8 h sleeper −0.5, which is not a possible count. Never
  show a bare figure from this model.
- **Caffeine doses were capsules and gum, 100–600 mg, in sleep-deprived young
  adults** (mostly military studies). A cup of coffee is an unknown dose, so any
  use of this in the app has to carry both that uncertainty and the dose the user
  chose. The fit also assumes caffeine acts the same way during sleep.
- Time in bed is the input, travel and shifted phase are excluded, and it says
  nothing about an individual.

**Logging (December 25).** Caffeine can have a user-entered amount in
whole mg. Blank means unknown. A timestamp alone supplies no amount.
Context notes about light, alcohol or a waking are points in time with
no inferred duration. Only a timed caffeine entry with an eligible dose
can change the live forecast via section 4.W.

### 4.W — Short-term estimates on the live forecast

Owner approved. Switches in Forecast inputs restore the baseline independently.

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

Implementation and measurement. The production app enables both by default.
The package keeps both off for published-model runs. A snapshot includes up to
48 hours of doses so the preceding 24 hours are available at the start of a
late waking day. No events after the snapshot enter a simulation. Future
projections do not invent doses. A hypothetical bedtime uses the same wake
rule as a recorded forecast. Event reminders use the same effects. Phase
prompt selection compares curves with a common additive effect, so the
difference and choice of times are unchanged.

The optional sleepOnlyPrediction field freezes S+C+U at the same check-in.
CSV appends sleep_only_alertness. Older rows remain empty. tpm-v1.3-w,
-c and -wc distinguish waking, caffeine and both. Both disabled retains
tpm-v1.2. The normal phase suffix still applies. Stale log revisions and a
failed dose read leave a rating unpaired. The short-term comparison is
restricted to otherwise eligible consecutive pairs for which the original
and adjusted predictions disagree on direction (a tie can disagree with a
rise or fall). Counts describe that subset only. They cannot establish an
effect of one event, establish personal benefit, or fit parameters.

### 4.4 Which body clock is theirs (open, 2026-12-22)

The phase comes from the rated morning-or-evening answer whenever there is
one, and from recorded mid-sleep only when there is not (section 4,
"Personalising phase"). For a person whose recorded mid-sleep is far later
than the average of their rated group, the two disagree sharply: on one real
history the rated type put the daily peak in the early afternoon and the
person's own recorded timing put it in the early evening, **4 h 30 min**
apart, and the whole four-option question spans only 2 h of phase (14.61 to
16.62 h). Preferring the answer over eleven nights of their own data inverts
the ladder in section 1.1.

It is not a one-line fix, and the app has **not** been changed:

- The two numbers are not on one scale. The type phases come from Ingre's
  model 6d, which drops the 12 h term; the 16.8 h default that the mid-sleep
  heuristic shifts belongs to the model that keeps it. Only the curves they
  produce can be compared.
- The heuristic's 1 h of phase per 1 h of mid-sleep is too strong. Dim-light
  melatonin onset against mid-sleep gives r = 0.68 in one sample and 0.32 in
  another, with a standardised beta near 0.51. A defensible slope is below 1,
  and how far below is not settled.

Nothing already in the app can decide it, so the decision is deferred to
evidence from this person: check-ins, section 7.1. Until they accumulate, the
rated answer stands, because changing it would be swapping one group average
for a weaker rule.

## 5. Sleep debt

Laboratory definition: cumulative sleep lost relative to need over a period
of restriction (Van Dongen 2003 used 14 days). There is no agreed formula
for free-living data, so the app uses a transparent ledger and says so.

```
debt_0 = 0                                     (14 days before today)
debt_d = clamp( debt_{d−1} + (N − sleep_d), 0, 14·N/2 )
```

- `sleep_d` is total time asleep in episodes ending on day `d`, estimated from
  time in bed where that is all the phone can see (section 3.2).
- Surplus sleep pays debt down hour for hour but debt never goes below
  zero. Both are accounting choices. Prior extension affected recovery in
  Rupp 2009. In Banks 2010 some outcomes remained impaired after a long
  recovery opportunity. A zero balance cannot establish recovery.
- Days whose night is unknown (no data, or naps only; section 3 rule 8)
  are skipped (debt unchanged) and reduce confidence, except a gap between
  recorded nights, which section 3.3 fills. A night marked "I
  didn't sleep" is counted, with that day's naps as `sleep_d`.
- Window: 14 days. Display in hours and minutes, with the nightly
  contributions listed so the user can see where it came from.

This ledger is a **convention**, documented as such. It does not feed the
alertness model in v1; the model sees the same sleep history directly.

## 6. "Percent of maximal energy"

Not a scientific quantity. Display convention, defined as:

```
A_ref  = peak A(t) over a waking day in a reference simulation: the user's
         habitual schedule, sleeping exactly N hours for 14 days
now%   = clamp( (A(now)        − 1) / (A_ref − 1), 0, 1.05 )
today% = clamp( (peak A today  − 1) / (A_ref − 1), 0, 1.05 )
```

`1` is the bottom of the model's scale. `today%` is "the most you are
likely to reach today compared with a well-rested you"; `now%` is the
current point on the curve. Today shows `now%`, or the same figure for the time
under the ball while it is dragged. `today%` is the predicted peak in day details
and in the sleep plan's trial night. Today stopped printing it with the redesign
of 2026-12-24. Copy: "of your rested peak", never "of your
maximum potential" or anything implying measurement.

**The cat on Today** (`DisplayConventions.catRest`) is a drawing of the same
level, not a second estimate: 0 (sitting up) at the rested peak, falling in a
straight line to 0.7 (dozing) at the model's sleepiness level of section 4, and
1 (asleep) only outside the predicted waking day or after bedtime is noted. It
claims nothing about how the user feels, and it can be switched off.

## 7. Events and notifications

The event set below is for v1. It is revisited in M2b (section 4.1): if a
different model is chosen, this table is rewritten for that model's output
scale and thresholds before any UI is built on it.

From the predicted curve `A(t)` for the current waking day (wake time to
habitual bedtime), sampled every 5 minutes:

| Event | Definition |
|---|---|
| Daily peak | the highest point of `A` during the waking day |
| Low energy | first time `A ≤ 7` during the waking day: the published sleepiness threshold (2004 p.A77) |
| Morning peak | highest local maximum before 14:00 local (conditional, see below) |
| Afternoon dip | lowest local minimum between the morning peak and the evening peak (conditional) |
| Evening peak | highest local maximum after the dip (conditional) |
| Wind-down | 90 min before planned bedtime for the next wake date. Use habitual onset when the night has no plan. This is a habit prompt. |

A local extremum counts only at a prominence of at least 0.3 scale units.
For a peak, the curve must fall by that much on both sides before
reaching a higher point or the end of the window. Reverse the test for
a dip. A morning peak may stand alone. Show a dip and evening peak only
when both qualify after the morning peak. With v1
on a regular schedule none of the three conditional events qualify (section
4), so in practice the daily peak, low energy and wind-down are the events
users see. When a morning peak qualifies, the daily peak is still emitted
only once: if it coincides with a qualifying peak, emit the qualifying peak
and not a duplicate.

A rested regular example bottoms out near 8.8 before bed. Low energy marks
the first qualifying awake sample. Alertness may rise again later, as the
[short-night example](SCIENTIFIC_AUDIT.md#reproduced-examples) shows. Keep
copy local to that time ("Your predicted alertness may be low around this
time"). Never say "impaired" or give driving or safety advice.

"Inertia cleared" was removed with sleep inertia (section 4).

### 7.1 Check-in prompts: asking where the answer matters

A rating is worth asking for where the things we are unsure about disagree.
Section 4.4 leaves exactly one such question open, with two candidate body
clocks, so the prompts go where those two curves are furthest apart.

For each waking day in the reminder horizon, both candidate curves are
predicted at 15-minute steps and the prompts are placed, greedily, at the
times of largest disagreement:

| Rule | Value | Why |
|---|---|---|
| Not until after waking | 1 h | Waking effects can obscure phase even with the estimate in 4.W |
| Nothing near bedtime | 1 h | The last prompt of the day should not read as a bedtime nag |
| Minimum gap | 3 h | Ratings closer together say nearly the same thing |
| Most per day | 4 | Beyond this it is nagging |
| Default when switched on | 3 | Morning, afternoon and evening, which is what separating two phases needs |

With only one candidate — no rated answer, so recorded mid-sleep is already
what the app uses — there is nothing to tell apart, and the prompts spread
evenly across the waking day instead. Prompts are skipped in quiet hours, in
recorded or planned sleep, and in the past.

This is a **convention about when to ask**, not a model output: nothing on
screen depends on it, and a missed prompt costs nothing. The ratings
themselves are the Karolinska Sleepiness Scale as already used in the
check-in form, and they are never fed back into the forecast. The prediction
saved beside a rating is sampled from the same input as the curve on screen,
including the estimates in sections 3.2 and 3.3.

### Local reminders

Each enabled energy reminder uses an event from the same forecast as the
Today screen. The title says “Predicted”. Future dates use the model's
usual missing-night assumptions. A new reading can move or remove an
event. With no recent night data, a chosen wake time can still support a
wind-down prompt. It cannot support an energy prediction. A planned wake
changes wind-down and the quiet interval, without changing model phase.

These scheduling choices are product conventions. Consider only future
times within 48 elapsed hours, including the end of a waking day that
crosses midnight. Exclude known sleep fragments, planned sleep and the
learned habitual sleep interval. The default clock fallback alone does
not establish a person's habitual sleep. An open logged bedtime pauses
the queue. Optional extra quiet hours apply in local time, including the
start and excluding the end. Equal endpoints silence the entire day.

Use [one-shot local notifications](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app).
Refresh after edits, foreground updates, Shortcuts and Health changes.
After travel, the next refresh reinterprets local clock preferences.
An [iOS background request](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate)
asks for renewal after 24 hours. An open bedtime instead requests a refresh
at bedtime plus the nightly target, at least one hour from the request.
This is a scheduling convention. It does not close an entry or infer waking.
The system decides when it runs. Without
another refresh, the queue expires. Quiet hours filter scheduled times.
Focus and delayed delivery can affect when a notification actually appears.
Neither scheduling precision nor delivery verifies personal prediction accuracy.

## 8. Other metrics

- **Sleep regularity**: Sleep Regularity Index (Phillips 2017, Methods).
  `P` is the probability that any two minutes 24 h apart are in the same
  state (asleep/awake), computed minute by minute. `SRI = 200 · (P − ½)`,
  which ranges from −100 to 100: 100 is perfectly periodic and 0 is random.
  In practice values fall between 0 and 100, but negative values are
  possible and are shown as computed. Phillips collected 30 days of diaries
  and used complete weeks for final analysis. The app uses the last 14
  calendar days through yesterday and requires at least 7 with night data.
  Both instants must be on adjacent dates in the window with known nights.
  Compare exactly 24 elapsed hours apart, clipping pairs at clock changes.
  Report dates actually compared and the number of minute pairs. This
  adaptation assumes unrecorded minutes on eligible dates are awake, so
  missing naps and missing sleep before midnight can still bias the index.
- **Social jetlag** (deferred). [Wittmann et al. (2006), “Concept of
  Social Jetlag”](https://www.researchgate.net/publication/7094579_Social_Jetlag_Misalignment_of_Biological_and_Social_Time)
  define the magnitude as `|MSF − MSW|`, where MSF and MSW are mid-sleep
  on free days and workdays. [Roenneberg et al. (2019), equation 3](https://www.mdpi.com/2079-7737/8/3/54)
  distinguish this original measure from a signed difference and a
  sleep-corrected variant. The app does not collect actual free-day
  labels. Do not infer them from weekday wake preferences or weekends.
- **Patterns** shows mean daily duration including naps over the last 14
  dates with unknown nights excluded from the denominator. Bed and rise
  times use the schedule medians in section 2. The schedule uses the
  longest main sleep per eligible date, up to 14 among loaded records.

**Nightly history and CSV.** Use the merged episodes assigned in
section 3, with the current allowance applied once. A night's duration
is the sum of main-sleep fragments ending on the selected wake date.
The first start and final end describe the outer bounds. Gaps within
those bounds do not add minutes. Average only dates with known nights,
including logged or automatically estimated zeros. The daily average
in Patterns also includes naps, so the two figures can differ.

Export in ascending order, one row per local date, including missing
dates. The night status distinguishes recorded, estimated, logged zero,
estimated zero, nap only and missing. When the night is unknown, leave
night hours, night minutes and total minutes blank. Keep any recorded
nap minutes. For known nights, total minutes include naps. Round each
duration independently from elapsed seconds. Hours have four decimal
places for spreadsheet calculations. Times carry the selected local
zone's UTC offsets at each instant. A short wake gap across the end
of a requested range must not move the first fragment into that range.
Read through the fragment join gap before assigning wake dates.
`source_read_status` describes read failures only. A successful Health
query cannot distinguish absent data from denied permission.

The export has two forms from the same rows. The default spreadsheet has
eight columns: date, weekday, hours slept, bedtime, wake time, nap hours,
night status and source. Its times are local clock times without an offset,
because spreadsheets read those as dates. Subtracting them is therefore
wrong by an hour on a clock-change night, while hours slept is elapsed time
and stays right. Hours have two decimals. **Include every column** writes the
full form described above.

**Longer ranges.** The history chart shows one bar per night up to 45 nights,
the mean night in each calendar week up to 189, and in each calendar month
beyond that. Each is the same mean as the headline average over the known
nights inside it. Weeks or months with no known night have no bar. These
ranges are display choices.

**By day of the week.** The mean night for each wake weekday over the loaded
days. It is shown only when all seven weekdays have at least two known
nights. That minimum is a convention. It prevents a single night from
standing for a weekday and does not make the averages precise. Say nothing
about causes or about differences being meaningful.

**Sleep blanket.** A picture of the same merged main sleep. Each row spans
first to last sleep on an elapsed-hours axis, with gaps left open, and naps
left out. Yarn changes at 5, 6, 7 and 8 hours for everyone. The steps are a
drawing choice (`DisplayConventions.blanketHourSteps`). They are not
thresholds for good or bad sleep and do not depend on the target.

**Moon phase.** Scenery only, and not shown since the redesign of 2026-12-24.
The phase is the fraction of the way between successive mean new moons in
Meeus, *Astronomical Algorithms* (2nd ed., 1998), equation 49.1, without the periodic corrections. The mean
phase can differ from the true phase by up to about 14 hours, which is not
visible at this size. It enters no calculation, and the app makes no claim
about the moon and sleep.

### 8.1 Optional diary comparisons

The validation unit is a user-selected night. The in-app check compares
an independent diary interval with a new execution of section 3.1 on
the available motion history after the search window has closed. It
uses no Health data, hand edits, fall-asleep allowance or gap filling.
The command-line comparison accepts separately recorded pairs.
See [RESEARCH.md](RESEARCH.md#optional-comparison-on-iphone) for sampling
limitations and the distinction between a replay and a first-run estimate.

For each pair of intervals compute phone minus diary for each endpoint
and duration, in elapsed minutes. Report the arithmetic mean of the
signed differences, plus the arithmetic mean and median of their absolute
values. With an even number of observations, average the two central
absolute differences. Zero or missing outcomes never enter these timing
statistics. Report separately the number of missing estimates, zeros
against diary intervals, intervals against diary zeros and matched zeros.
Without interval pairs timing error is unavailable. These descriptive
statistics cannot demonstrate physiological sleep or predict individual
alertness. The app never uses them to automatically adjust the model.

**Paired interruption comparison.** For new diary checks only, use the
same closed search window, activity and step slices twice. Run section
3.1 as usual and repeat with a single substitution. Join kept blocks
across gaps strictly shorter than 60 minutes, as in
[van Hees 2018, step 8](https://discovery.ucl.ac.uk/id/eprint/10055119/1/s41598-018-31266-z.pdf#page=3).
This is a phone sensitivity check. The paper used wrist accelerometry.
Count missing results and zero disagreements on every night replayed
by both rules. Compare endpoint and duration errors only on the common
subset with a diary interval and two phone intervals. Keep older single
replays in the main report only. No new sensor history is requested or
stored. The alternative never supplies a night to automatic tracking,
debt, forecasts, planning or reminders.

### 8.2 Optional alertness check-ins

The nine ordered response positions and five-minute recall period follow
[Miley, Kecklund & Åkerstedt (2016), Methods](https://doi.org/10.1007/s41105-016-0048-8).
We shortened the version B labels for the phone, under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Higher numbers indicate more subjective sleepiness. We have not
validated this adaptation. A change of two positions need not mean
twice the change of one position.

At submission evaluate the current forecast inputs at that instant,
in the same time zone. Save raw A, the reference-relative fraction, the
waking date and the fixed-phase C component (Ingre eq. 1.7, p = 16.8 h).
The latter is a clock-only comparator. Preserve limited-history flags.
The limited-history flag follows the whole forecast input list on
Today. It includes any filled night or a default schedule even after
the latest sample regains normal confidence. The report describes five
minutes and the prediction describes a point in time. The snapshot must
have been created during those five minutes.
This freshness check is an app rule. A failed refresh, missing forecast,
a logged sleep interval, an open bedtime or a time outside the modeled
waking day leaves the rating without a prediction. Never backfill the
prediction.

**Paired timing comparison (December 25).** If a morning/evening answer
and a non-default sleep schedule both exist, save one further raw prediction
at submission. Use the same estimated sleep history and instant with the
published three-process parameters and the existing midpoint phase. The
other prediction is the rated-type forecast already saved. Compare each
on the identical subset of eligible pairs with both readings at both ends.
Show ties, number of waking days and pairs with limited history. Missing
alternative values exclude adjacent pairs from this comparison. Never
reconstruct them. The separate clock-only comparison keeps all its pairs.
The models also differ in their waveform. Directional matches describe
subjective changes at sampled times and cannot establish melatonin phase,
a personal peak time or causation. No automatic switch follows.

Compare successive eligible ratings in chronological order within one
waking date, zone, model version, target and fall-asleep allowance.
A change to either setting starts a new sequence. An unpaired entry breaks the
sequence. Keep the earlier entry when recall periods overlap. Equal
ratings become the next reference but have no direction. Tally agreement,
opposite direction and exact prediction ties on the same remaining pairs
for both predictors. A higher rating agrees with lower predicted alertness.
Use raw A before display rounding and clipping. Report the number of
waking dates and the count of pairs containing a limited-history forecast.
This is a descriptive check only. The app does not fit parameters,
estimate a sleepiness score from an energy percentage or infer safety.

**Forecast input integrity and check-in context**

When building history as of an instant, discard overlapping samples that end
later before merging episodes. Otherwise a later wake can extend a finished
interval. Keep samples ending exactly at the cutoff. The live check-in path
also checks the target, allowance and rhythm against the displayed snapshot.
When they differ, save the rating alone. This preserves the existing definition
of a contemporaneous prediction.

Between check-ins uses only the existing direction comparison's accepted
pairs. Show current timed Day log events strictly inside each pair, in the
recorded time zone. Boundary ties cannot establish ordering. This descriptive
view neither infers causation nor alters either forecast. Length-only notes
have no event time. See the research notes for possible future comparisons.

## 9. Golden tests

Each is a test in `SleepScienceTests`. They pin behaviour, not exact
decimals, unless a paper gives a figure to match.

1. Regular 8 h sleep 23:00–07:00 for 14 days: curve repeats day to day
   (steady state, day-to-day difference < 0.05); a single daily maximum
   between 15:30 and 18:00; no morning peak, afternoon dip or evening peak
   event is emitted (section 4, "Behaviour on a regular schedule").
2. (Removed 2026-11-13 with sleep inertia. A non-golden unit test checks the
   optional W against Ingre eq 1.6.)
3. One night of total deprivation after a regular baseline: the minimum of
   A during the deprived night (23:00–07:00) falls between 04:00 and 06:00
   and is below every point of the baseline waking day; the next day's
   peak is lower than the baseline peak. (The lowest point of the whole
   48 h window is the following evening, after ~40 h awake, so the test
   does not claim 05:00 is the global minimum.)
4. 6 h in bed for 14 days vs 8 h: daily peak lower every day in the 6 h arm;
   debt ledger rises by 2 h per day to 28 h (cap permitting).
5. Recovery: after test 4, three 9 h nights reduce debt by 3 h and raise
   the daily peak.
6. Phase shift: moving the schedule 2 h later moves all events ~2 h later
   once the 14-day median has caught up.
7. Parameters, from the published equations, to ±0.001:
   - Brake disabled: 8 h of sleep from S = 7.96 at N = 8 reaches 14.000.
     This is the definition of g in Ingre 2014.
   - Brake enabled (bl = 12.2): from S = 7.96 the linear phase lasts
     t_b = 5.294 h at 0.8008 /h, and 8 h of sleep reaches 13.552 (Ingre eqs
     1.3–1.5).
   - Wake decay: S − la falls by 3.47 % per hour (e^−0.0353; "3.5 % of the
     previous value per hour", Åkerstedt & Folkard 1995).
   No parameter may be adjusted to make these pass.
8. Data handling: overlapping sources, midnight-crossing episodes, a DST
   spring-forward night, a time-zone change, naps, a 3-day data gap.
9. `now%` is 1.0 ± 0.02 at the peak of the reference simulation itself.
10. Low energy: not emitted on the regular schedule of test 1; emitted on
    the day after the deprived night of test 3.
11. McCauley 2013 with the printed parameters, within 6% of the paper's own
    predictions: three daily peaks over 88 h awake, bedtimes after 1, 7 and 14
    nights of 4, 6 and 8 h and after a recovery night (Fig. 1), and daytime sleep
    (Fig. 6). Lapses settle at 19.5 h awake a day and escalate at 20.5 h. Endless
    sleep ends at zero. The 6% is the effect of rounding (section 4.2).

## 10. What we can claim

Allowed: "predicted", "estimated", "based on your last 14 nights",
"models of this kind describe the average person; you may differ".

Also allowed, for a best estimate under section 1.1: "our best estimate",
"roughly", "about an hour", "studies disagree on how long this lasts", "this
part is an estimate, not a measurement", and a stated range ("somewhere between
about 20 and 60 minutes"). An estimate may be shown as the app's own working
number as long as its label and its range are one tap away. Saying how
uncertain a number is counts as being accurate about it, not as hedging.

Not allowed: diagnosis; "you are impaired"; guidance on driving or other
safety decisions; claims of accuracy for the individual; "optimal" wake
times from sleep cycles; anything implying the phone measured alertness;
and, for an estimate, any wording that hides that it is one, or a range
narrower than the studies support.

The app carries a persistent "How this is calculated" screen that states
the model, the debt ledger, the conventions in sections 5–6, the
limitations in sections 1 and 4, and the references below. It also names every
best estimate in use, from the register in section 1.1, with what it rests on
and how uncertain it is, and keeps the three kinds of value visibly apart:
published, estimated, and a drawing or bookkeeping convention. Each part of the
curve the model may miss is listed there, including an afternoon dip or
evening high the user may personally have.

For repeated short nights (section 4.2): say "predicted" and "for an average
person", always as a comparison with eight hours a night, and give the model's
typical error beside the figure. Never turn it into an energy percentage or
hours of debt.

## References

The November 13 project handoff reports full-text review for Åkerstedt 2004, Ingre 2014, Åkerstedt & Folkard 1995, Phillips
2017, Goel 2013, Bes 2009 and Shekleton 2013; the others were checked from
their abstracts.

- [Banks et al. 2010. Recovery after sleep restriction](https://pubmed.ncbi.nlm.nih.gov/20815182/).
- [Rupp et al. 2009. Banking sleep](https://pubmed.ncbi.nlm.nih.gov/19294951/).
- Borger JN, Huber R, Ghosh A. Capturing sleep-wake cycles by using day-to-day smartphone touchscreen interactions. NPJ Digit Med. 2019;2:73.
- Cuttone A, et al. SensibleSleep: a Bayesian model for learning sleep patterns from smartphone events. PLoS One. 2017;12(1):e0169901.
- Åkerstedt T, Folkard S. Quantitative model for vigilance regulation and its application in transport operations. In: Vallet M, Khardi S, eds. Vigilance et transports. Presses universitaires de Lyon; 1995:199–206.
- Åkerstedt T, Folkard S. The three-process model of alertness and its extension to performance, sleep latency, and sleep length. Chronobiol Int. 1997;14(2):115–123. (Uses a 1–16 scale.)
- Åkerstedt T, Folkard S, Portin C. Predictions from the three-process model of alertness. Aviat Space Environ Med. 2004;75(3 Suppl):A75–83.
- Åkerstedt T, et al. Accounting for partial sleep deprivation and cumulative sleepiness in the three-process model of alertness regulation. Chronobiol Int. 2008;25(2):309–319.
- Belenky G, et al. Patterns of performance degradation and restoration during sleep restriction and subsequent recovery. J Sleep Res. 2003;12(1):1–12.
- Bes F, Jobert M, Schulz H. Modeling napping, post-lunch dip, and other variations in human sleep propensity. Sleep. 2009;32(3):392–398.
- Borbély AA. A two process model of sleep regulation. Hum Neurobiol. 1982;1(3):195–204.
- Borbély AA, Daan S, Wirz-Justice A, Deboer T. The two-process model of sleep regulation: a reappraisal. J Sleep Res. 2016;25(2):131–143.
- Daan S, Beersma DG, Borbély AA. Timing of human sleep: recovery process gated by a circadian pacemaker. Am J Physiol. 1984;246(2 Pt 2):R161–183.
- Depner CM, et al. Ad libitum weekend recovery sleep fails to prevent metabolic dysregulation during a repeating pattern of insufficient sleep and weekend recovery sleep. Curr Biol. 2019;29(6):957–967.e4.
- Goel N, Basner M, Rao H, Dinges DF. Circadian rhythms, sleep deprivation, and human performance. Prog Mol Biol Transl Sci. 2013;119:155–190.
- Hirshkowitz M, et al. National Sleep Foundation's sleep time duration recommendations: methodology and results summary. Sleep Health. 2015;1(1):40–43.
- Hursh SR, et al. Fatigue models for applied research in warfighting. Aviat Space Environ Med. 2004;75(3 Suppl):A44–53.
- Ingre M, Van Leeuwen W, Klemets T, et al. Validating and extending the three process model of alertness in airline operations. PLoS One. 2014;9(10):e108679.
- Kitamura S, et al. Estimating individual optimal sleep duration and potential sleep debt. Sci Rep. 2016;6:35812.
- Lavie P. Ultrashort sleep-waking schedule. III. 'Gates' and 'forbidden zones' for sleep. Electroencephalogr Clin Neurophysiol. 1986;63(5):414–425.
- McCauley P, et al. Dynamic circadian modulation in a biomathematical model for the effects of sleep and sleep loss on waking neurobehavioral performance. Sleep. 2013;36(12):1987–1997.
- Monk TH. The post-lunch dip in performance. Clin Sports Med. 2005;24(2):e15–23.
- Phillips AJK, et al. Irregular sleep/wake patterns are associated with poorer academic performance and delayed circadian and sleep/wake timing. Sci Rep. 2017;7(1):3216.
- Rajdev P, et al. A unified mathematical model to quantify performance impairment for both chronic sleep restriction and total sleep deprivation. J Theor Biol. 2013;331:66–77.
- Roenneberg T, Wirz-Justice A, Merrow M. Life between clocks: daily temporal patterns of human chronotypes. J Biol Rhythms. 2003;18(1):80–90.
- Shekleton JA, Rajaratnam SMW, Gooley JJ, Van Reen E, Czeisler CA, Lockley SW. Improved neurobehavioral performance during the wake maintenance zone. J Clin Sleep Med. 2013;9(4):353–362.
- Staples P, et al. A comparison of passive and active estimates of sleep in a cohort with schizophrenia. NPJ Schizophr. 2017;3:37. (Read 2026-12-15 from PMC5643440: methods and results passages on accelerometer sleep estimates, not the supplement.)
- Tassi P, Muzet A. Sleep inertia. Sleep Med Rev. 2000;4(4):341–353.
- Van Dongen HPA, Maislin G, Mullington JM, Dinges DF. The cumulative cost of additional wakefulness. Sleep. 2003;26(2):117–126.
- Van Dongen HPA, et al. Systematic interindividual differences in neurobehavioral impairment from sleep loss. Sleep. 2004;27(3):423–433.
- van Hees VT, et al. Estimating sleep parameters using an accelerometer without sleep diary. Sci Rep. 2018;8:12975. (Read 2026-12-15 from PMC6113241: algorithm description only.)
- Watson NF, et al. Recommended amount of sleep for a healthy adult. Sleep. 2015;38(6):843–844.
- Windred DP, et al. Sleep regularity is a stronger predictor of mortality risk than sleep duration. Sleep. 2024;47(1):zsad253.
- Wittmann M, Dinich J, Merrow M, Roenneberg T. [Social jetlag: misalignment of biological and social time](https://doi.org/10.1080/07420520500545979). Chronobiol Int. 2006;23(1-2):497–509.
- Roenneberg T, Pilz LK, Zerbini G, Winnebeck EC. [Chronotype and Social Jetlag: A (Self-) Critical Review](https://doi.org/10.3390/biology8030054). Biology. 2019;8(3):54.
