# Design specification

## Principles

- **One answer per screen**, in the largest type on it. Today answers "what
  comes next and how much energy will I have?". Nights answers "how did I
  sleep?". Patterns answers "what is usual for me?".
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
- **Native underneath.** System navigation, menus, lists, sheets and pickers,
  SF Pro for words and SF Symbols where a symbol helps. The character comes from
  one idea carried through the drawings, not from restyled controls.
- **Nothing decorative that says nothing.** If a shape, colour or movement
  doesn't carry information or answer a touch, leave it out.

## Visual language

The owner asked for a complete redesign on 2026-12-23, away from the look of
generated apps: gradients, glow, a page of identical rounded cards, icons in
tinted squares, dotted kicker labels. None of those may come back.

**The idea: recorded sleep is knitted, and the predicted day is loose yarn.**
Everything follows from it, and it tells measured from predicted at a glance.

- **Stitches** (`Knit.swift`) are sleep. A night is a band or a bar of stocking
  stitch in wool blue. An estimate has flecks of a paler yarn. A planned night
  is the empty outline of the stitches it would add.
- **The thread** is the prediction, always marigold (rust in light mode), and
  used for nothing else. `YarnDay` hangs it down the page from the end of last
  night's knitting to the start of tonight's. Time runs down, predicted alertness
  runs across. What has passed is plied yarn, what is ahead is a running stitch
  in the same colour, and a ball of yarn marks now, with "Now" and its level written
  beside it. The ends that join it to the two nights predict nothing, so they are one thin
  strand. The ball gets smaller as the
  day is used up.
- **Readable before it is wool.** (2026-12-25.) The owner likes the theme and found parts
  of it hard to read or crowded. A drawing has to answer its question at a glance to someone who
  doesn't know the idea behind it: name both ends of a scale where the scale starts, label
  now, put dates or hours beside rows, and give a chart a scale. The smaller the stitch, the
  flatter its shading (`Wool.course`, `relief`). Leave room between one subject and the next. When the
  material and the reading disagree, the reading wins.
- **Wool and wood have weight; the page doesn't.** (2026-12-24.) Stitches, plied
  yarn, the ball, needles and the cat are lit from above with a soft shadow, so they
  look like things lying on the page (`Wool.swift`). Shading may only describe a
  material. Text, buttons, lists and backgrounds stay flat.
- **The ground** is lichen by day and loden green at night, flat. No gradients,
  glass or glow behind content. The system's bars keep theirs.
- **The cat** (`Cat.swift`, `TodayCat.swift`) sits on last night's knitting with its
  tail over the edge. It is the predicted level again, as a posture: upright near the
  rested peak, a loaf as the level falls, asleep outside the waking day. It follows
  the ball while that is dragged, blinks, now and then swishes its tail, and purrs
  when stroked. It never speaks, asks, scolds, celebrates or looks unhappy with the
  user. With no history it sits on the setup button. Four coats, or no cat, in
  Settings. Hidden at accessibility text sizes, where the text needs the room. Its
  ginger coat is duller than the thread, which stays the only saturated orange.
  **Felt is expensive to draw.** The body, tail, head and face are separate pictures,
  each redrawn only when it changes, and nothing moves most of the time. Check
  processor use at rest after any change to it (about 3% of a core in the simulator
  on 2026-12-24, and none with no cat).
- **No cards.** `Block` sets a subject on the page itself, under a running
  stitch. `Patch` is the only filled shape, sewn on with a stitched edge and kept
  for something to act on. A `Block` that is a link needs `.contentShape(Rectangle())`,
  or its blank parts don't respond. Lists use `CozyList`, and links at the foot of a page
  use `RowLinks`.
- **Type.** Rockwell Bold for statements, headings and figures; SF Pro for
  everything else. Each tab opens with one large statement. Sizes and weights are
  in `Typography.swift` and follow Dynamic Type. Large figures have small units
  beside them (`DurationText`).
- **Colour.** Ground, wool blue for sleep, thread for predictions, green for
  links and controls. The main button is `Palette.ink`, one per screen at most.
  The blanket's five yarns are its own scale. A thread-coloured word may sit on
  the background or a surface, never on `inset`, where light mode falls under
  4.5:1.
- **Contrast.** Secondary text uses `Palette.secondaryText`. List headers and
  footers go through `ListCaption`, because the system draws them too faintly on
  this ground. 4.5:1 for text and 3:1 for marks (`PaletteTests`).
- **App icon**: knitted rows with one stitch of the thread worked in, in light,
  dark and tinted versions. `swift Tools/make_icon.swift` redraws all three.
- Spacing on a 4 pt grid, 20 pt screen margins, 28 pt either side of a running
  stitch. Bands and the thread run to the edges of the screen.
- **Motion** comes from the material or is left out. The ball rolls from waking to
  now, turning by the distance it covers. Rows are knitted from bedtime on, never
  stretched. The tape measure is pulled out to its value. The blanket knits itself
  from the first night up. Each plays once. Dragging the ball moves it and the
  headline together with a light tick each half hour and a softer one at each
  event, and letting go rolls it back to now. The headline doesn't animate while it
  is dragged, because the digits smear. Two needles lead the edge of last night's band
  as it is knitted. The first time a night is seen it is knitted at half the speed,
  with a soft tap every few stitches, none quite alike. Reduce Motion shows the finished state at
  once. Check motion on a recording (`simctl io recordVideo`), since stills hide
  most faults.
- Never encode meaning by colour alone.

## Measured vs predicted

- Recorded sleep from manual entries or Health asleep samples uses a solid
  bar with the source available in the day detail.
- All points on the energy curve are model predictions, including past
  points. They are always thread, and recorded sleep is always stitches, so the
  two cannot be confused. Solid yarn means the time has passed, not that it was
  measured.
- The curve runs from the published sleepiness level to the rested peak, not
  from zero, so both ends are always labelled on the chart.
- Forecast inputs show the exact simulated dates, estimated intervals,
  automatic zeros and assumed nights. The default schedule is labeled.
- Estimated sleep (in-bed only, see SCIENCE.md section 3): flecked stitches when
  estimates and recordings appear together. When every bar is an estimate,
  as on a phone-only log, flecks tell you nothing, so bars are solid and
  one caption says they are all estimates.
- Low-confidence output (under 14 days of data): a small "Limited data"
  caption beside it. Do not hide the chart.
- **Three kinds of number, kept apart.** Published (a cited model's own
  output), estimated (our best estimate under SCIENCE.md section 1.1), and a
  convention (a drawing or bookkeeping choice). Where a screen shows more than
  one kind, each says which it is, and "How this is calculated" lists them in
  those three groups. A part of the curve that comes from an estimate is drawn
  in the same line, not as a second style — splitting the line would suggest a
  precision we don't have about where it begins — and the estimate is named in
  the explanation for that time, with its range.

## Screens

Today leads with the next event on the day's schedule. See the
[RISE energy schedule](https://help.risescience.com/hc/en-us/articles/6654243671191-What-is-my-Daily-Energy-Energy-Schedule)
for the interaction that inspired this sequence. Nights opens with the
latest night and its history, then the 14-day debt estimate.
[Apple Health](https://support.apple.com/guide/iphone/view-your-sleep-history-iph72b370881/ios)
and [Oura Trends](https://support.ouraring.com/hc/articles/360055983614-Using-Trends)
informed the date range controls and the path from an overview to one
night. All illustrations, layouts and wording are original. SCIENCE.md
defines the calculations and limits on what we can claim.

Tab bar: **Today**, **Nights**, **Patterns**. The gear on every tab opens
**Settings**, the only place for options. In code and launch arguments the tabs
are still `energy`, `sleep` and `insights`.

**The quick row** (`QuickRow`: Nap, Log, Day log) sits just above the tab bar on
the three tabs, from the first frame and with no history. Pages opened from a tab
don't have it, because there it covers rows and gets tapped by mistake. (iOS 26.0
can't take it away; 26.1 and later can.) At accessibility text sizes it moves to the
top of the page. What it opens is a sheet over the current screen. `JournalNotice`
shows what was just saved, with Undo, and a rest while it lasts, on every page.

### Sleep plan

Tonight's band on Today links to a seven-day plan, and so does the empty state. Label both the bed and wake dates so late nights are clear.
Ask whether to follow recent wake times or choose a recurring wake time.
Offer optional exceptions by wake weekday. Let the owner preview the week
before saving. The nightly target and fall-asleep allowance are shared
with Settings. Keep planned times distinct from the predicted curve
and from actual sleep. The planner never writes a sleep entry.

The page opens with the next planned night held between two wooden needles
(`TonightTrial`). Dragging either one, in quarter hours with a tick for each, tries a
different night: tomorrow's predicted thread moves with it, over the planned night
dotted behind, on a clock that stays put. It is a trial. It says that nothing is saved
and no alarm is set, "Back to the plan" undoes it, and only a wake time can be kept,
which changes the plan and still waits for Save. Nothing below it moves while a needle
is dragged. The needles are adjustable for VoiceOver.

### Today (home)

Top to bottom:

1. **The statement**: what comes next, when, and how long until then, with the
   predicted level now. Before waking it says when the day starts. While the ball
   is dragged it gives that time and its predicted level instead.
2. **Good night** appears from wind-down until waking, as a patch. It is optional
   and can be undone. It says you were still up until then (SCIENCE.md 3.1). Having
   the app open in the evening says the same without a tap, so never present the
   button as needed. While a bedtime is open, show **I'm awake** and **Undo**
   together, even without a forecast. Explain the reminder pause and let the
   user log waking now or pick the actual earlier date and time.
3. **Last night**, its duration and times over a knitted band across the page, which opens
   the night for editing. Until movement confirms the waking it is headed "Last night so far"
   (SCIENCE.md 3.1). If the night is unknown it says the usual one is assumed. It never asks
   a question.
4. **The day** (`YarnDay`). A line above it says what moving across means, from "Lower" to
   "Rested peak". The clock starts at waking, and each hour shown is ruled across to
   the yarn. Each event is written at its own time in the left
   column, with a fine line to its knot on the thread. Labels move down only as far
   as they must to clear each other. Tapping one opens a short explanation with its
   source. The clock is marked every three hours where no event is near. Only the
   ball can be dragged, so the page scrolls everywhere else. VoiceOver adjusts it by
   half hours. At accessibility text sizes the day becomes `YarnStrip` and a plain
   list of the same events.
5. **Tonight**, an empty band on the same clock as last night's, so the two can be
   compared by eye. It opens the sleep plan. The thread runs into it.
6. **Forecast inputs** and the method. A disclosure explains which entries
   change predicted energy and which stay in Day log for comparison.

The zones shown are exactly those the chosen model emits (SCIENCE.md
section 7). If the model produces only a daily peak and a wind-down, the
day shows two events. Do not add zones for symmetry or to resemble
another app.

There is no confirm list, prompt card, or badge asking the user to verify
sleep anywhere in the app.

### Nights

1. **Last night**: its duration in the largest type in the app, the times, the
   estimated time asleep against the target, and one line naming the source. If
   today has no known night, show the latest one with its date. Tap to review or
   edit.
2. **Every night** in three views, chosen by word. The last one used is
   remembered.
   - **Timeline**: one row per day, newest first, over a clock axis cut to
     the nights shown. Scale by elapsed time, including on short and long
     days. A shaded band marks the usual night. A detected no-sleep night
     says so and looks different from a night with no data.
   - **Month**: a square per day, knitted up from the bottom and full when naps and
     estimated time asleep reach the target, with the recorded duration beneath.
     Go back through any past month. Month and Timeline round to the same nearest
     minute. No data is an empty outline.
   - **Blanket**: every night as one knitted row on a plain ground, with dates down the side, newest at the top, for up
     to a year. The shape is when, the yarn is how long (SCIENCE.md section
     8). Missing nights stay as plain knitting. Tap a row to name the night
     and open it, or hold and slide to read along the rows, with the row under the
     finger lifted off above it. Share it as a picture.
3. **Estimated sleep debt** has its 14-day trend. Each night opens the nightly
   contributions.
4. **Sleep history** shows the week's average and opens every night. Offer
   7, 30 and 90 days, one year, and any custom range through today. Show the
   average, coverage, longest and shortest nights, and the nights grouped by
   month, newest first. Use one bar per night up to 45 nights, then one per
   week, then one per month. Keep this link even when the log is empty.
5. **Export**, from Sleep history, previews the last rows as they will look in a
   spreadsheet, then offers a CSV or a copy to paste. The default has eight plain
   columns. A switch adds the rest. Say that the file holds private data.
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
  lengths offered save scrolling and are not recommendations. Custom duration
  opens the same hours and minutes wheels as Start a nap. Show the current
  total, require a positive duration below three hours, and leave the old
  value alone on Cancel or dismissal. "Length only" is
  the default and keeps a note with a date and no time. "Just woke" uses the
  moment the form opened. "Pick time" counts only once a time is picked. Show
  the resulting start and end before saving. If the nap can't be placed, give
  the reason in the form, with Keep length only and a link to that day. The
  receipt's View opens the note in Day log, or the day of a placed nap.
- **Log** saves an activity at once, with one tap in a menu. The receipt has
  Edit for correcting the time, type or amount, and Undo. Both disappear
  with the receipt. Group caffeine and meal choices in the quick menu. Caffeine with amount opens a time and
  optional mg field. More groups outdoor daylight, bright light, alcohol
  and waking during the night. These are editable notes only.
- **System controls** use a cup, a sleep symbol and a sun to open the
  caffeine, nap and check-in forms. A control never shows private data or
  records anything before Save. iOS can require unlocking. The separate
  Log caffeine Shortcut accepts an optional mg amount and authenticates.
- **Day log** offers Nap, Caffeine, Meal, Exercise and More directly from
  the add menu. For a past day the suggested time requires explicit choice.
  The log shows one date, newest first: activities, check-ins, naps and,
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

### Patterns

- Show average daily duration over 14 days with the number of known nights.
  The bars here include naps. Sleep history shows nights separately. Tap a bar, or
  hold and slide along them. Use `HoldAndSlide` for this, because a SwiftUI drag
  inside a chart stops the page from scrolling.
  Keep the check-in above the chart if Open on Patterns is enabled.
  Show the median bedtime and wake time separately, matching the habitual
  schedule calculation. Those nights may span more than 14 calendar days.
- Regularity index with a one-sentence explanation, on a tailor's tape
  from 0 to 100 with no zones, because no cutoff is established.
- Average night by day of the week, once every weekday has two nights.
- Sleep debt over time (line), with nightly surplus/deficit bars beneath. Both have a scale in
  hours.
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
  sure we are, from the register in SCIENCE.md section 1.1. It also lists what
  the app deliberately leaves out.

### Short-term estimates

Today links to Forecast inputs and labels active estimates. Waking
grogginess and Logged caffeine are independent switches. Compare the
current percentage to sleep and rhythm alone when awake. Include a
dose count, missing-data message, and the range and limits of both
estimates. Leave debt unchanged. Check-in history compares directions
only on pairs where the two versions differ, with a limited-history count.

### Alertness check-in

Patterns opens an optional rating form. It has no preselected answer.
Keep prior ratings and predictions off the form. Save shows a receipt,
and only opening history reveals the stored predictions. Offer a launch
preference for Patterns so the user can enter a rating before visiting
Today. Today remains the default. Allow deletion with confirmation.
A missing forecast leaves a usable journal entry.

History compares directions of change against the same clock-only
baseline for the same pairs. Show ties and missing inputs. Keep the
limitations and sources accessible from the form and report.
A second comparison uses only pairs with both the morning/evening and
sleep-midpoint predictions. Show how many pairs, days and limited-history
pairs contributed. Neither forecast is declared the winner.

**Between check-ins** appears in history only when comparable ratings
bracket a timed Day log entry. Keep it collapsed and off the rating form.
Show both sleepiness ratings, intervening events with local times and any
recorded caffeine amount, the frozen prediction direction and any limited
history warning. Day log edits update the context. Make no causal claim.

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
Personalize sleep), **Reminders** with the choice of cat, **Your data** (Sleep
history, Sleep log, Export or delete data) and **How it works**. Each section has
one short footer at most.

Settings and setup share the same duration wheels. Nightly target uses
15-minute increments from 6 to 10 hours. Time to fall asleep has one
minutes wheel from 0 through 60 in five-minute steps. Changes take effect
on Done in Settings and on saving the full setup in onboarding.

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

**Reminders** opens from Settings. The owner chose all six event types in
this upgrade. Apply once alongside enabled check-ins. Preserve later changes,
including turning everything off. Check-in prompts start on,
three a day, but nothing is sent until iOS allows notifications.
Only saving an enabled event, or Allow notifications, can open the system's
prompt. The three less common events sit under Other predicted events. Optional extra quiet
hours use the same local time controls as the weekly plan. Show the saved
schedule for the next 48 hours, including the weekday. Explain when
reminders are paused, blocked by iOS, missing data or awaiting a refresh.
Only show requests retained in the iOS queue. Explain banner, sound, Lock Screen
or summary restrictions and offer a link to notification settings. A test
check-in uses the regular tap route. Only report receipt upon the iOS foreground
callback. A pending test alone does not establish delivery. Turning off all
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
knits one square for each of its four steps. The empty state shows a needle with
its first stitches cast on. Ask only questions whose answer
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
