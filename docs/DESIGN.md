# Design specification

## Principles

- **One answer per screen.** Energy answers "how much energy do I have and
  when does it change?". Sleep answers "how have I been sleeping?".
- **Dark first.** This app is opened at night and on waking. Design in dark
  mode, then verify light mode. No pure white on pure black for large areas.
- **Calm, not gamified.** No streaks, scores out of 100, badges, or red
  alarm states. Low sleep is shown plainly, without scolding.
- **Honest numbers.** Every predicted value is visually distinct from every
  measured value (see "Measured vs predicted"), and every number has a path
  to its definition.
- **Native.** System components, SF Pro, SF Symbols, standard navigation,
  iOS 26 materials. Custom drawing only for the charts.

## Visual language

- Background: near-black indigo. Surfaces: one step lighter, 20 pt corner
  radius, no borders, no drop shadows.
- Two data hues only, defined once in `DesignSystem/Palette.swift` as asset
  colours with light and dark variants:
  - **Sleep**: indigo/violet family.
  - **Energy**: warm amber at high alertness shading to a cool desaturated
    blue at low alertness. This one gradient is reused everywhere energy
    appears (curve fill, ring, calendar tint) so the mapping is learned once.
- Text: primary, secondary, tertiary from system label colours. Check 4.5:1
  contrast for all text and 3:1 for chart marks against their surface.
- Type: SF Pro. Large numerals use the rounded design with monospaced
  digits so values do not jitter as they update.
- Spacing on a 4 pt grid; 16 pt screen margins; 12 pt between cards.
- Motion: charts draw in once on first appearance (about 0.5 s); value
  changes use numeric text transitions. Respect Reduce Motion.
- Never encode meaning by colour alone: peaks and dips also get a symbol
  and a label.

## Measured vs predicted

- Measured (sleep you actually had, the curve up to now): solid line, full
  opacity fill.
- Predicted (curve after now, events not yet reached): same hue, dashed
  line, lighter fill.
- Estimated sleep (in-bed only, see SCIENCE.md section 3): hatched bar.
- Low-confidence output (under 14 days of data): a small "Limited data"
  caption on the card. Do not hide the chart.

## Screens

**Approach** (owner's direction, 2026-11-13): the app follows the general
method of commercial energy-schedule sleep apps. Sleep is tracked with no
effort from the user; the home screen is today's energy schedule, read as
a sequence of named zones with clock times; sleep debt is the one headline
number for sleep; history and explanation sit behind those. This is a
similarity of *method only*. The visual design, names, wording, icons,
colours and layouts are this app's own (see "Visual language"); never
copy another product's look, copy or assets. Unlike those apps, every
figure here traces to SCIENCE.md.

Tab bar: **Energy**, **Sleep**, **Insights**. Settings is reached from a
toolbar button on Energy.

### Energy (home)

Top to bottom:

1. **State line**: the current zone and what comes next, in words:
   "Morning peak · until about 11:50" then "Afternoon dip from about
   13:30". This is the first thing read.
2. **Energy schedule** (the centrepiece): the predicted curve from today's
   wake time to tonight's habitual bedtime, extended lightly into the
   night. The curve is divided into its zones, each a labelled segment
   with a start time on the axis. A vertical "now" rule. Last night's
   sleep is a sleep-hued band at the left edge. Scrubbing shows time,
   zone and value. No y-axis numbers; two faint guides, "rested peak" and
   "low".
3. **Zone list**: one row per zone in time order, each with a symbol, a
   name, its time range and one plain line of meaning ("Good window for
   demanding work"). Past zones are dimmed, the current one highlighted,
   upcoming ones show a countdown. Tapping a row opens a short
   explanation with its source.
4. **Two figures**: now, and today's capacity (per SCIENCE.md section 6 or
   its M2b replacement), each with an info button.
5. **Last night line**: one quiet line stating what was recorded and how,
   with an Edit link: "Last night: 23:40 to 07:10 · detected from phone
   motion · Edit", or "No sleep detected last night · Edit", or "Last
   night unknown, using your usual night · Add". It never asks a question
   and never blocks the screen.

The zones shown are exactly those the chosen model emits (SCIENCE.md
section 7). If the model produces only a daily peak and a wind-down, the
schedule shows two zones. Do not add zones for symmetry or to resemble
another app.

There is no confirm list, prompt card, or badge asking the user to verify
sleep anywhere in the app.

### Sleep

1. **Sleep debt** (headline): hours and minutes as a large numeral with a
   14-day trend line beneath and "over the last 14 nights" as its label.
   No verdict words such as "high" or "bad": thresholds for those would be
   invented. An info button opens the nightly contributions.
2. **Last night card**: time asleep (or "estimated time in bed"),
   start to end, origin, against sleep need, with Edit.
3. **Segmented control**: Timeline | Month.
4. **Timeline** (default): one row per day, newest first. Each row is a
   24-hour horizontal axis running noon to noon, so a night is one unbroken
   bar; sleep episodes drawn as rounded bars in the sleep hue, naps
   included. Duration at the row's right edge. A faint vertical guide marks
   habitual onset and wake so irregularity is visible at a glance. This is
   the "daily map". A detected no-sleep night is an explicit "No sleep"
   row, visually distinct from a night with no data.
5. **Month**: calendar grid. Each day cell holds a filled circle whose fill
   level is sleep relative to need (full at or above need), with the
   duration beneath. Days with no data are an empty outline, never zero.
6. Tapping a day opens **Day detail**: that night's episodes (with stages
   if HealthKit supplied them, attributed to the source), its origin line,
   that day's energy schedule as it was predicted, and edit/add/delete.
7. A "+" toolbar button adds a night or nap by hand. A secondary "Going to
   sleep" / "I'm awake" control lives here for users who want to log
   explicitly; it shares its logic with the Shortcuts actions.

Estimated nights (automation-logged or motion-detected) carry the
"estimated" hatching and an origin line: "Detected from phone motion ·
time in bed" or "Logged by automation · time in bed". Wording for
detection is always "detected from phone motion", never "you slept" or
"sleep detected" as a claim.

### Insights

- 14-day averages: time asleep, onset, wake.
- Sleep debt over time (line), with nightly surplus/deficit bars beneath.
- Regularity index with a one-sentence explanation.
- **How this is calculated**: plain-language description of the model,
  the debt ledger, the percentage convention, the limitations, and the
  reference list from SCIENCE.md. Linked from every info button in the app.

### Settings

Sleep need (stepper, 15-minute steps, with the guidance ranges shown),
notification toggles per event type plus quiet hours, data sources
(HealthKit status, link to the Health app's permissions), **Automatic
tracking** (see below), export data as CSV, delete all data.

**Automatic tracking** shows how nights are being recorded: Motion &
Fitness permission state with a link to fix it, when detection last ran,
the optional fall-asleep allowance, and the known failure cases from
SCIENCE.md section 3.1 in plain words (phone in another room, lying awake,
sleeping in a vehicle). Below that, an optional short guide to adding
Shortcuts automations for Sleep Focus and the alarm, for users who want
bedtime and wake-up logged at the exact moment.

### Onboarding

Three screens at most: what the app does and that its energy figures are
predictions; sleep need; permissions, each
requested at the moment its value is explained. The app must be fully
usable with both denied. Permissions are Motion & Fitness first (it is what
makes tracking automatic), then notifications, then Health. Onboarding says
plainly that the phone should stay within reach of the bed overnight.

## Copy rules

- Sentence case. Plain words. Times in the user's locale format.
- Durations as "7 h 25 min". Debt as "3 h 10 min", never negative.
- Predictions always carry "predicted", "likely", or "about".
- Notifications: title states the event, body gives one useful fact.
  "Likely at your morning peak" / "Good window for demanding work until
  about 12:30." No exclamation marks, no emoji.
- See SCIENCE.md section 10 for claims that are off limits.

## Accessibility

Dynamic Type to the largest accessibility sizes without truncating key
numbers; VoiceOver labels and audio-graph descriptors on every chart;
minimum 44 pt touch targets; Reduce Motion and Increase Contrast honoured.
