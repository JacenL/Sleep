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
  iOS 26 materials. Keep decorative art separate from the charts.

## Visual language

- Mood: cosy and unhurried, like a bedroom at dusk. Warm cream in light
  mode, deep plum in dark mode, rounded type everywhere.
- Surfaces: one step lighter than the background, 24 pt corners, a soft warm
  shadow in light mode and a faint top edge in dark mode. `Card` for cards,
  `CozyList` for every list, `RowLinks` for grouped links.
- **The sky** (`SkyScene.swift`) frames the energy curve. It follows the
  local hour: dawn, day, dusk, night. On Energy the predicted curve is a
  hill and the sun or moon sits on it at the current time. It is decorative
  and always dark enough for white text. Stars stay clear of text.
- Each tab has a soft colour wash behind its title that fades out.
- Two data hues only, defined once in `DesignSystem/Palette.swift` as asset
  colours with light and dark variants:
  - **Sleep**: indigo/violet family.
  - **Energy**: warm amber at high alertness shading to a cool desaturated
    blue at low alertness. This one gradient is reused everywhere energy
    appears (curve fill, ring, calendar tint) so the mapping is learned once.
- Text: primary from the system label colour. Secondary text uses
  `Palette.secondaryText`, because the system secondary label measures
  about 3.4:1 on a light surface. Check 4.5:1 contrast for all text and
  3:1 for chart marks against their surface (`PaletteTests`). One
  exception: section headers and footers in system lists keep the system
  grey, which darkens with the Increase Contrast setting.
- Controls and links use the violet accent, set at the root.
- App icon: a night bar and the energy curve that follows it, with dark and
  tinted versions. `swift Tools/make_icon.swift` redraws all three.
- Type: SF Pro Rounded, including navigation titles. Large numerals use
  monospaced digits so values do not jitter as they update.
- Spacing on a 4 pt grid; 16 pt screen margins; 16 pt between cards.
- Motion: charts draw in once on first appearance (about 0.5 s); value
  changes use numeric text transitions. Respect Reduce Motion.
- Never encode meaning by colour alone: peaks and dips also get a symbol
  and a label.

## Measured vs predicted

- Recorded sleep from manual entries or Health asleep samples uses a solid
  bar with the source available in the day detail.
- All points on the energy curve are model predictions, including past
  points. Use a dotted line and mark the current time separately.
- The curve runs from the published sleepiness level to the rested peak, not
  from zero, so both ends are always labelled on the chart.
- Forecast inputs show the exact simulated dates, estimated intervals,
  automatic zeros and assumed nights. The default schedule is labeled.
- Estimated sleep (in-bed only, see SCIENCE.md section 3): hatched bar.
- Low-confidence output (under 14 days of data): a small "Limited data"
  caption on the card. Do not hide the chart.

## Screens

Energy leads with the next event on today's schedule. See the
[RISE energy schedule](https://help.risescience.com/hc/en-us/articles/6654243671191-What-is-my-Daily-Energy-Energy-Schedule)
for the interaction that inspired this sequence. Sleep opens with the
latest night and its history, then the 14-day debt estimate.
[Apple Health](https://support.apple.com/guide/iphone/view-your-sleep-history-iph72b370881/ios)
and [Oura Trends](https://support.ouraring.com/hc/articles/360055983614-Using-Trends)
informed the date range controls and the path from an overview to one
night. All illustrations, layouts and wording are original. SCIENCE.md
defines the calculations and limits on what we can claim.

Tab bar: **Energy**, **Sleep**, **Insights**. Settings is reached from a
toolbar button on Energy.

### Sleep plan

Energy and Insights both link to a seven-day plan, including with no
history. Label both the bed and wake dates so late nights are clear.
Ask whether to follow recent wake times or choose a recurring wake time.
Offer optional exceptions by wake weekday. Let the owner preview the week
before saving. The nightly target and fall-asleep allowance are shared
with Sleep data. Keep planned times distinct from the predicted curve
and from actual sleep. The planner never writes a sleep entry.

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

1. **Last night** leads with overnight duration, first bedtime and last
   wake. Identify estimates in the source line. If today has no known
   night, date the latest available night. Tap to review or edit it.
   The lakeside illustration is decorative and carries no sleep data.
2. **Sleep history** opens a log by wake date and a single CSV export.
   Keep this link available even if all entries are older than the
   dashboard window. Offer 7, 30 and 90 days, one year, and any custom
   range through today. Show the average overnight duration, coverage,
   estimate count and individual nights grouped by month, newest first.
   Each row opens the same day editor as Timeline. Allow chart selection
   and horizontal browsing over long ranges.
3. **Estimated sleep debt** retains its 14-day trend and target. Its
   info button opens nightly contributions. Follow with Timeline | Month.
4. **Timeline** (default): one row per day, newest first. Each row is a
   horizontal axis running from local noon to local noon. Scale bars and
   the midnight guide by elapsed time, including on short and long days.
   Draw sleep episodes as rounded bars in the sleep hue, naps included.
   Duration at the row's right edge. A shaded band marks the usual night
   so irregularity is visible at a glance. This is
   the "daily map". A detected no-sleep night is an explicit "No sleep"
   row, visually distinct from a night with no data.
5. **Month**: calendar grid. Each day cell holds a filled circle whose fill
   level is sleep relative to need (full at or above need), with the
   duration beneath. Go back through any past month, loaded when shown.
   Month and Timeline round to the same nearest minute.
   Days with no data are an empty outline, never zero.
6. Tapping a day opens **Day detail**: that night's episodes (with stages
   if HealthKit supplied them, attributed to the source), its origin line,
   an estimated energy curve for that day, and edit/add/delete. The app
   doesn't store past forecasts. The curve is recalculated from the
   current log and settings using nothing later than that day, and the
   screen says so. Leave out wind-down, because the plan in force on a past
   day isn't stored either.
7. A "+" toolbar button adds a night or nap by hand. A secondary "Going to
   sleep" / "I'm awake" control lives here for users who want to log
   explicitly; it shares its logic with the Shortcuts actions.

Estimated nights (automation-logged or motion-detected) carry the
"estimated" hatching and an origin line: "Detected from phone motion ·
time in bed" or "Logged by automation · time in bed". Wording for
detection is always "detected from phone motion", never "you slept" or
"sleep detected" as a claim.

### Insights

- Show average daily duration over 14 days with the number of known nights.
  The bars here include naps. Sleep history shows nights separately.
  Keep the check-in above the chart if Open on Insights is enabled.
  Show the median bedtime and wake time separately, matching the habitual
  schedule calculation. Those nights may span more than 14 calendar days.
- Sleep debt over time (line), with nightly surplus/deficit bars beneath.
- Regularity index with a one-sentence explanation.
- **How this is calculated**: plain-language description of the model,
  the debt ledger, the percentage convention, the limitations, and the
  reference list from SCIENCE.md. Linked from every info button in the app.

### Alertness check-in

Insights opens an optional rating form. It has no preselected answer.
Keep prior ratings and predictions off the form. Save shows a receipt,
and only opening history reveals the stored predictions. Offer a launch
preference for Insights so the user can enter a rating before visiting
Energy. Energy remains the default. Allow deletion with confirmation.
A missing forecast leaves a usable journal entry.

History compares directions of change against the same clock-only
baseline for the same pairs. Show ties and missing inputs. Keep the
limitations and sources accessible from the form and report.

### Check phone estimates

Insights links to an optional diary comparison. Enter independent notes
before showing the reconstructed estimate. The report separates missing
history and disagreements about zero sleep from timing errors. Keep
comparisons local and separate from the sleep log. Editing the diary
leaves the original comparison result intact. Deleting a comparison
requires confirmation and leaves sleep entries unchanged.

**Compare interruptions** shows the usual under-15-minute and
experimental under-60-minute gap rules side by side for new checks.
Explain the tradeoff and show missing and zero disagreements before
timing. Timing differences use identical matched dates. Older single
replays stay in the main report. The comparison offers no control to
change the active detector.

### Settings

Sleep need (stepper, 15-minute steps, with the guidance ranges shown),
notification toggles per event type plus quiet hours, data sources
(HealthKit status, link to the Health app's permissions), **Automatic
tracking** (see below), export data as CSV, delete all data.

**Your data** opens from Sleep data. Sleep history exports one row per
date using the same merged records as the screen, including available
Health data. Show the row count and a privacy notice before opening the
system share sheet. The separate raw CSVs for the sleep log, check-ins
and phone comparisons include only the app's own records.
Deleting everything needs a second,
differently worded button. It also resets settings, the plan and reminders,
and says that past nights stay empty and Health is untouched.

**Reminders** opens from Insights or Sleep data. Every event starts off.
Only saving an enabled event can open the notification prompt. The three
less common events sit under Other predicted events. Optional extra quiet
hours use the same local time controls as the weekly plan. Show the saved
schedule for the next 48 hours, including the weekday. Explain when
reminders are paused, blocked by iOS, missing data or awaiting a refresh.
Offer a link to iOS notification settings when blocked. Turning off all
reminders clears the queue and keeps the quiet hours preference.

**Automatic tracking** shows how nights are being recorded: Motion &
Fitness permission state with a link to fix it, when detection last ran,
the optional fall-asleep allowance, and the known failure cases from
SCIENCE.md section 3.1 in plain words (phone in another room, lying awake,
sleeping in a vehicle). Below that, an optional short guide to adding
Shortcuts automations for Sleep Focus and the alarm, for users who want
bedtime and wake-up logged at the exact moment.

### Onboarding

Personalize sleep opens by itself once, on the first launch. After that it
opens from the empty state or Insights. It is optional and repeatable, and
shows which of its four steps you are on. Ask only questions that change
the plan or the forecast and have a source (SCIENCE.md section 4). Choose a usual wake time while the planner learns, or a
fixed wake time. Add exceptions by weekday. The second page asks whether
you are a morning or evening person, with "Not sure" as a full answer. The
third asks how long you sleep when free to, and how long you take to fall
asleep, and previews the next night. Only Save commits these choices.

The fourth page offers Motion & Fitness and Health independently. Opening
the app, skipping setup or visiting Sleep data never triggers the Motion
prompt. Access requests are user initiated. Logging by hand stays available
with both sources off. The same controls remain available in Sleep data.
Notification permission is separate, in Reminders.

## Copy rules

- Sentence case. Plain words. Times in the user's locale format.
- Durations as "7 h 25 min". Debt as "3 h 10 min", never negative.
- Predictions always carry "predicted", "likely", or "about".
- Notifications name the prediction in the title and explain it in one
  sentence. Avoid unsupported time windows, scores, sleep history and
  sensitive details on the lock screen. Wind-down is a planning prompt.
- See SCIENCE.md section 10 for claims that are off limits.

## Accessibility

Dynamic Type to the largest accessibility sizes without truncating key
numbers; VoiceOver labels and audio-graph descriptors on every chart;
minimum 44 pt touch targets; Reduce Motion and Increase Contrast honoured.
