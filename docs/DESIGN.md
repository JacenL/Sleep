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
- **Accurate first, and open about it.** The app shows its best estimate of
  what is true for this person rather than leaving a number blank for want of
  one paper (SCIENCE.md section 1.1). The cost of that is a standing duty: an
  estimate always looks like an estimate and says how sure it is, in one tap
  and in plain words. Uncertainty is shown calmly — a range or a short
  sentence, never a warning colour, a badge or a disclaimer banner.
- **Native.** System components, SF Pro, SF Symbols, standard navigation,
  iOS 26 materials. Keep decorative art separate from the charts.

## Visual language

- Mood: cosy and unhurried, like a room with one lamp on. Warm linen paper
  in light mode, deep obsidian-indigo in dark mode. Quiet surfaces, large
  figures and very few colours. If a screen needs a second card style, cut
  content first.
- Surfaces: elevated one step lighter than the background, 24 pt corners.
  Light mode uses a soft ambient shadow and subtle border; dark mode uses a
  directional top-leading specular edge gradient. `Card` for cards, `CozyList`
  for lists, `RowLinks` for grouped links (with soft icon medallions),
  `TabScreen` for the three tabs, `SegmentedPillPicker` for sliding pill
  switchers.
- **The sky** (`Sky.swift`) is the app's one piece of scenery. It runs edge
  to edge at the top of Energy and Sleep, blends continuously through the
  day with subtle horizon radiance, atmospheric cirrus bands by day and
  layered starlight at night, and tracks the live or scrubbed cursor azimuth.
  It is always dark enough for white text (`PaletteTests` checks every half
  hour). The curve's two guide labels are 90% white, because Apple's contrast
  audit fails dimmer ones over a day sky. That audit always checks one day
  sky and one night sky.
- **The moon** is drawn at its real phase for the date, from Meeus's mean
  new moon (`MoonPhase.swift` in the science package), with subtle
  Earthshine on the unlit limb and lunar maria shading. It is scenery. The
  app makes no claim that the moon affects sleep.
- Two data hues only, defined once in `DesignSystem/Palette.swift` as asset
  colours with light and dark variants:
  - **Sleep**: blue.
  - **Energy**: amber at high alertness shading to a cool blue at low
    alertness. The curve uses the same gradient everywhere, by height.
- The main button is ink on paper (`Palette.ink`), not the accent colour.
  One per screen at most.
- Text: primary from the system label colour. Secondary text uses
  `Palette.secondaryText`, because the system secondary label measures
  about 3.4:1 on a light surface. Check 4.5:1 contrast for all text and
  3:1 for chart marks against their surface (`PaletteTests`). One
  exception: section headers and footers in system lists keep the system
  grey, which darkens with the Increase Contrast setting.
- Controls and links use the blue accent, set at the root.
- App icon: the predicted curve as a layered hill with stars and the crescent
  moon on its peak, with dark and tinted versions. `swift Tools/make_icon.swift`
  redraws all three.
- Type: SF Pro for words, SF Pro Rounded for figures only. Large figures
  use monospaced digits so values do not jitter, with small units beside
  them (`DurationText`).
- Spacing on a 4 pt grid; 16 pt screen margins; 12 pt between cards.
- Motion explains something or is left out. The curve draws from waking to
  bedtime and carries the sun along it. Bars grow from their start time. The
  blanket knits itself from the first night up. Each plays once. Dragging
  along the curve moves the sun, the sky and the headline together. Pressed
  cards give slightly. Selections have a light haptic. Reduce Motion shows
  the finished state at once and stops the stars twinkling. Check motion on a
  recording (`simctl io recordVideo`), since stills hide most faults.
- The bar title steps aside while a hero slides behind it, and takes the
  page's own colours once the hero is gone. The sky is drawn from the first
  frame, before any data has loaded.
- Never encode meaning by colour alone: peaks and dips also get a symbol
  and a label.

## Measured vs predicted

- Recorded sleep from manual entries or Health asleep samples uses a solid
  bar with the source available in the day detail.
- All points on the energy curve are model predictions, including past
  points. They are always a line over a sky, and recorded sleep is always a
  bar, so the two cannot be confused. The sun or moon marks the current time.
  What is left of the day is brighter than what has passed.
- The curve runs from the published sleepiness level to the rested peak, not
  from zero, so both ends are always labelled on the chart.
- Forecast inputs show the exact simulated dates, estimated intervals,
  automatic zeros and assumed nights. The default schedule is labeled.
- Estimated sleep (in-bed only, see SCIENCE.md section 3): hatched bar when
  estimates and recordings appear together. When every bar is an estimate,
  as on a phone-only log, hatching tells you nothing, so bars are solid and
  one caption says they are all estimates.
- Low-confidence output (under 14 days of data): a small "Limited data"
  caption on the card. Do not hide the chart.
- **Three kinds of number, kept apart.** Published (a cited model's own
  output), estimated (our best estimate under SCIENCE.md section 1.1), and a
  convention (a drawing or bookkeeping choice). Where a screen shows more than
  one kind, each says which it is, and "How this is calculated" lists them in
  those three groups. A part of the curve that comes from an estimate is drawn
  in the same line, not as a second style — splitting the line would suggest a
  precision we don't have about where it begins — and the estimate is named in
  the explanation for that time, with its range.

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

Tab bar: **Energy**, **Sleep**, **Insights**. The gear on every tab opens
**Settings**, the only place for options.

### Sleep plan

Energy links to a seven-day plan, including with no history. Label both the bed and wake dates so late nights are clear.
Ask whether to follow recent wake times or choose a recurring wake time.
Offer optional exceptions by wake weekday. Let the owner preview the week
before saving. The nightly target and fall-asleep allowance are shared
with Settings. Keep planned times distinct from the predicted curve
and from actual sleep. The planner never writes a sleep entry.

### Energy (home)

Top to bottom:

1. **The sky** holds one answer: what comes next, when, and how long until
   then. Before waking it says when the day starts. Under it is the smooth
   Catmull-Rom predicted curve over a layered terrain hill with a soft
   remaining-day aura, the sun or moon at the current time, a wake-to-bed
   horizon track, and a balanced two-column metric dock: now, and today's
   predicted peak. Drag sideways along the curve and the headline, beam,
   and sky horizon radiance follow together. Vertical drags still scroll.
   There are no axis numbers, only two dashed labelled guides. The line
   under the sun stops at the lower guide, clear of its label.
2. **The quick row** (`JournalBar`): Nap, Log and Day log. It is there from
   the first frame and with no history. See "Naps and Day log".
3. **Good night** appears from wind-down until waking in a softly tinted
   nocturnal card. It is optional and can be undone. It says you were still
   up until then (SCIENCE.md 3.1). Having the app open in the evening says
   the same without a tap, so never present the button as needed.
4. **Today's schedule**: one row per event in time order, like a timetable.
   Past rows step back, and the next one has a glowing dot and a
   countdown. Tapping a row opens a short explanation with its source.
5. **Sleep plan** for the next night.
6. **Last night**: one line with the times, which opens the night for
   editing. If the night is unknown it says the usual one is assumed. It
   never asks a question.
7. **Forecast inputs** and the method.

The zones shown are exactly those the chosen model emits (SCIENCE.md
section 7). If the model produces only a daily peak and a wind-down, the
schedule shows two zones. Do not add zones for symmetry or to resemble
another app.

There is no confirm list, prompt card, or badge asking the user to verify
sleep anywhere in the app.

### Sleep

1. **Last night**, under the night sky: the moon arcs cleanly above the
   overnight duration, target progress capsule, bedtime-to-wake horizon span,
   and one line naming the source. If today has no known night, show
   the latest one with its date. Tap to review or edit.
   The quick row from Energy follows it.
2. **Your nights**, one card with three views. The last one used is
   remembered.
   - **Timeline**: one row per day, newest first, over a clock axis cut to
     the nights shown. Scale by elapsed time, including on short and long
     days. A shaded band marks the usual night. A detected no-sleep night
     says so and looks different from a night with no data.
   - **Month**: a ring per day, full at or above the target, with the
     duration beneath. Go back through any past month. Month and Timeline
     round to the same nearest minute. No data is an empty outline.
   - **Blanket**: every night as one knitted row, newest at the top, for up
     to a year. The shape is when, the yarn is how long (SCIENCE.md section
     8). Missing nights stay as plain knitting. Tap a row to name the night
     and open it. Share it as a picture.
3. **Sleep history** shows the week's average and opens every night. Offer
   7, 30 and 90 days, one year, and any custom range through today. Show the
   average, coverage, longest and shortest nights, and the nights grouped by
   month, newest first. Use one bar per night up to 45 nights, then one per
   week, then one per month. Keep this link even when the log is empty.
4. **Export** previews the last rows as they will look in a spreadsheet,
   then offers a CSV or a copy to paste. The default has eight plain columns.
   A switch adds the rest. Say that the file holds private data.
5. **Estimated sleep debt** has its 14-day trend. Its info button opens
   nightly contributions.
6. Tapping a day opens **Day detail**: that night's episodes (with stages
   if HealthKit supplied them, attributed to the source), its origin line,
   an estimated energy curve for that day, and edit/add/delete. The app
   doesn't store past forecasts. The curve is recalculated from the
   current log and settings using nothing later than that day, and the
   screen says so. Leave out wind-down, because the plan in force on a past
   day isn't stored either.
7. A "+" toolbar button adds a night or nap by hand.

Estimated nights (automation-logged or motion-detected) carry the
"estimated" treatment above and an origin line: "Detected from phone motion ·
time in bed" or "Logged by automation · time in bed". Wording for
detection is always "detected from phone motion", never "you slept" or
"sleep detected" as a claim.

### Naps and Day log

Nothing here is ever asked for. Someone who never opens it loses nothing.

- **Log a nap** asks for the length first, with nothing selected. The four
  lengths offered save scrolling and are not recommendations. "Length only" is
  the default and keeps a note with a date and no time. "Just woke" uses the
  moment the form opened. "Pick time" counts only once a time is picked. Show
  the resulting start and end before saving. If the nap can't be placed, give
  the reason in the form, with Keep length only and a link to that day. The
  receipt's View opens the note in Day log, or a placed nap on its day in Sleep.
- **Log** saves an activity at once, with one tap in a menu. The receipt has
  Undo and goes away by itself.
- **Day log** shows one date, newest first: activities, check-ins, naps and,
  if turned on, workouts from Health. Notes with no time have their own
  section, so they never look like something seen at midnight. Say when some
  sleep couldn't be read. The link to check in shows on today only. A check-in
  opens the check-in history.
- **Start a nap** asks how much time there is. It plans a rest and records no
  sleep. No alarm is the default and is stated. The wake alarm is a separate
  switch each time, and the row says "Alarm set" only after iOS has it. If an
  alarm can't be stopped, say it may still sound and keep the button. A
  finished rest offers Log sleep and Dismiss, sends nothing, and leaves by
  itself after 12 hours. Its form shows the plan and fills in nothing from it.
- Never put activities on the predicted curve, score them, or suggest that one
  caused another. No nap reminders and no ideal nap length.

### Insights

- Show average daily duration over 14 days with the number of known nights.
  The bars here include naps. Sleep history shows nights separately.
  Keep the check-in above the chart if Open on Insights is enabled.
  Show the median bedtime and wake time separately, matching the habitual
  schedule calculation. Those nights may span more than 14 calendar days.
- Regularity index with a one-sentence explanation, on a plain calibrated
  0 to 100 ruler with quarter ticks and no zones, because no cutoff is
  established.
- Average night by day of the week, once every weekday has two nights.
- Sleep debt over time (line), with nightly surplus/deficit bars beneath.
- **Repeated short nights**: how many more slow reactions a second model predicts
  than after eight hours a night, as a whole number, with a 14-day line above
  a dashed "8 h a night". "About the same" when it rounds to zero. The caption
  gives the model's typical error and counts missing nights. The scale never
  zooms in past four reactions, so a small difference looks small. No colour or
  word for good or bad. Hidden until 7 of the last 14 nights are known.
- **How this is calculated**: plain-language description of the model,
  the debt ledger, the percentage convention, the limitations, and the
  reference list from SCIENCE.md. Linked from every info button in the app.
  It opens with what these numbers are — published, our best estimate, or a
  way of presenting something — and names every best estimate in use with how
  sure we are, from the register in SCIENCE.md section 1.1. While the register
  is empty it says so, and it lists what the app deliberately leaves out.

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

**Prompts (December 22).** The app may ask for a rating a few times a day,
switched on in Settings, Reminders. Tapping the notification opens the form
itself, as a sheet over whatever is on screen, rather than landing the person
on a tab to go looking. The times are chosen where a rating settles something
(SCIENCE.md 7.1), never on the hour or at a tidy "three times a day".

Missing a prompt costs nothing and the screen must say so. No streaks, no
counts of what was missed, no catching up, no second prompt for the same
moment. A person who answers one rating in a week has given us one useful
rating, and the copy treats it that way.

### Check phone estimates

Settings links to an optional diary comparison. Enter independent notes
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

Sections in order: **Tracking** (Motion & Fitness and Health status, with a
way to fix each), **Going to sleep**, **You** (target, time to fall asleep,
Personalize sleep), **Reminders**, **Your data** (Sleep history, Sleep log,
Export or delete data) and **How it works**. Each section has one short
footer at most.

**Sleep log** lists hand entries and every day as stored, with add, edit and
"No sleep last night". It is for checking records. Sleep history is for
reading them.

**Export or delete data** opens from Settings. Sleep history exports one row per
date using the same merged records as the screen, including available
Health data. Show the row count and a privacy notice before opening the
system share sheet. The separate raw CSVs for the sleep log, check-ins,
phone comparisons, day log and planned rest include only the app's own
records. The last one is listed only while there is a rest to export.
Deleting everything needs a second,
differently worded button. It also resets settings, the plan and reminders,
and says that past nights stay empty and Health is untouched.

**Reminders** opens from Settings. Every event starts off.
Only saving an enabled event can open the notification prompt. The three
less common events sit under Other predicted events. Optional extra quiet
hours use the same local time controls as the weekly plan. Show the saved
schedule for the next 48 hours, including the weekday. Explain when
reminders are paused, blocked by iOS, missing data or awaiting a refresh.
Offer a link to iOS notification settings when blocked. Turning off all
reminders clears the queue and keeps the quiet hours preference.

**Tracking** shows how nights are being recorded: the Motion & Fitness
state, where to turn it on if it is off, and when detection last ran. Its
footer says that nights are estimated time in bed, and that having the app
open in the evening counts as being up. The known failure cases from
SCIENCE.md section 3.1 (phone in another room, lying awake, sleeping in a
vehicle) are in plain words under How this is calculated.

Not built: an optional short guide to Shortcuts automations for Sleep Focus
and the alarm. The "Log bedtime" and "Log wake-up" actions exist and appear
in the Shortcuts app.

### Onboarding

Personalize sleep opens by itself once, on the first launch. After that it
opens from the empty state or Settings. It is optional and repeatable, and
shows which of its four steps you are on. Ask only questions whose answer
changes the plan or the forecast through a method this app can defend
(SCIENCE.md sections 1.1 and 4): a published model, the owner's own data, or a
derived estimate. Choose a usual wake time while the planner learns, or a
fixed wake time. Add exceptions by weekday. The second page asks whether
you are a morning or evening person, with "Not sure" as a full answer. The
third asks how long you sleep when free to, and how long you take to fall
asleep, and previews the next night. Only Save commits these choices.

The fourth page offers Motion & Fitness and Health independently. Opening
the app, skipping setup or visiting Settings never triggers the Motion
prompt. Access requests are user initiated. Logging by hand stays available
with both sources off. The same controls remain available in Settings.
Notification permission is separate, in Reminders.

## Copy rules

- Sentence case. Plain words. Times in the user's locale format.
- Durations as "7 h 25 min". Debt as "3 h 10 min", never negative.
- Predictions always carry "predicted", "likely", or "about".
- A best estimate says so once, in its own words, with its range within a tap:
  "our best estimate", "roughly 30 minutes", "studies disagree on how long it
  lasts". Don't stack hedges — one honest qualifier reads as confidence, three
  read as an excuse. SCIENCE.md section 10 lists the allowed wording.
- A request for the person's own input says what it costs and that skipping it
  is fine: "takes a few seconds, and missing one is fine". Never imply a duty,
  a streak or a quota.
- Notifications name the prediction in the title and explain it in one
  sentence. Avoid unsupported time windows, scores, sleep history and
  sensitive details on the lock screen. Wind-down is a planning prompt.
- See SCIENCE.md section 10 for claims that are off limits.

## Accessibility

Dynamic Type to the largest accessibility sizes without truncating key
numbers. Labels inside a chart stop growing at XL, where they would collide,
so every value in a chart must also appear as ordinary text nearby; VoiceOver labels and audio-graph descriptors on every chart;
minimum 44 pt touch targets; Reduce Motion and Increase Contrast honoured.
