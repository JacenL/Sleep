# Naps and daily activities

The specification the first version was built from. [PROGRESS](PROGRESS.md)
lists what was built and where it differs. Energy, Sleep and Insights are now Today,
Nights and Patterns, and the quick row sits above the tab bar
([DESIGN.md](DESIGN.md#screens)). Since December 25 caffeine can have an optional
amount, notes about light, alcohol and waking can be logged, and three controls open
the forms.
[Evidence](RESEARCH.md#timing-and-the-limits-of-a-nap-timer) ·
[Number meanings](SCIENTIFIC_AUDIT.md) · [Engineering](TECHNICAL_PLAN.md)

**The first release should let someone log a nap in minutes, then put the
phone down.** It should also be useful to someone who never logs a nap.
Keep nights automatic. No new onboarding question, daily obligation,
forecast adjustment or permanent Lock Screen display.

| Priority | Deliverable | Why this order |
| --- | --- | --- |
| First | Log a nap by length, optionally place it, find and correct it in Day log | Solves recall directly. Conversion and data integrity come first. |
| Next | Fast activity entry, check-in access and opt-in workouts | The same history view can show context without collecting an entire diary. |
| Dec 22 | Sleep counted as time asleep, estimated from time in bed, and a gap between recorded nights filled from the usual night | Both were comparing the wrong things against a target that means sleep. Labelled estimates, switchable, SCIENCE.md 3.2 and 3.3. |
| Dec 22 | Check-in prompts, a few a day, opening the rating form when tapped | The only way to settle which body clock is the owner's (SCIENCE.md 4.4). Times are placed where the candidate curves disagree, SCIENCE.md 7.1. |
| Then | Start Nap with a finish time, optional system alarm and an optional rest receipt | Adds convenience after a safe way to record actual sleep exists. |
| Optional | Pin a shortcut, then consider a native Lock Screen control or private Live Activity | A configured shortcut can satisfy the need without another signed target. Add the extension only if it removes friction in device testing. |
| Next, under accuracy first | Activity effects on the curve, a nap's lift and grogginess, a likely time for a length-only nap, a suggested nap window | Deferred in this file for want of validation. [SCIENCE.md section 1.1](SCIENCE.md#11-how-a-number-is-chosen-accuracy-first) now asks for the best estimate the studies support instead, labelled and ranged. Queued as "M7 — Accuracy first" in [ROADMAP.md](ROADMAP.md). |
| Still deferred | Automated nap inference from the phone alone, scored habits, push prompts | A still phone by day is a desk as often as a sleeper, so inference would lower accuracy; scores and prompts are design choices the owner didn't ask for. |

## Entry points

On **Energy**, keep the forecast and next event first. Use the existing
compact row below the hero with **Nap**, **Log** and **Day log**. On
**Sleep**, keep last night and debt prominent and use the same actions.
Show them in the empty and denied states too. No new tab. Before the
timer ships, Nap opens the length form directly. When Start Nap ships,
offer **Log a nap** and **Start a nap** from that action and a direct
Start Nap shortcut. While a rest is running the row shows its end time
and **End rest**. Keep logging a past nap reachable from Day log.

Day log is also a safe place to start from a prior date. Its add menu
offers a nap or activity for the selected date. Give a visible route to
today. “Check in now” always rates the present. Show it on today only.
Keep the existing direct Patterns route so someone can rate without seeing
the forecast or past ratings. Preserve the launch preference.

## Remembered sleep

1. **Only the length is known.** Open on “About how long did you sleep?”
   with no duration selected. Keep the draft's convenience choices of
   10, 20, 30 and 60 minutes and a picker for any 1–179 whole minutes.
   These are input shortcuts. No choice is recommended. Choose **Length
   only** by default. The civil date defaults to the selected day. Explain
   “Saved in Day log. Add a wake time to include this in your sleep log.”
   **Save note** returns a receipt linking directly to the saved date.
2. **Just woke.** For a new entry offer **Just woke** using the time the
   form opened. Show that fixed time as the person edits. Show actual start
   and end, both dates if needed, and **Save sleep**. Explain “This assumes
   you slept continuously until the time shown.” A choice of **Pick time**
   uses one editable wake date and time. Changes must be visible before
   saving. Never preselect a routine nap time or add the phone allowance.
3. **I remember more now.** Tap the nap note under **Time
   unknown**. Keep length and original day. Offer **Add wake time** on that
   day. Hide Just woke on an older note. Moving dates is a deliberate edit
   with both dates visible. Save replaces the note once. Cancellation or
   failure leaves the original available. An alternative for broken sleep
   is the existing detailed sleep editor. Do not compress known gaps.
4. **A boundary or conflict.** Provide the reason inline. If the interval
   would count as a night, show “Sleep would count this as part of a night.”
   Offer **Keep length only** and **Review in Sleep**. For 180 minutes or
   longer route to the regular form without rounding down. For overlap or
   a gap under 30 minutes show the neighboring record with source and
   times. If a matching nap already exists, offer **View saved sleep** and
   an explicit **Remove note**. Never silently delete a note or create a
   second interval. An unavailable source offers retry or a note. An empty
   Health read cannot prove that everything was visible.
5. **After placement.** Show the resulting interval with **View in Sleep**,
   where normal edit and delete work for app records. For Health-only rows
   show source and read-only detail. If a known night exists, explain
   “Included in today’s sleep total” using the actual selected date when
   in the past. If the night is unknown, explain “Nap saved. Debt skips
   this date until the night is known.” A zero marker is a known night.
   If there is no forecast, do not promise one. When relevant explain
   “The prediction leaves out grogginess after waking.” Never promise a
   specific rise, immediate recovery or a fixed debt reduction.

**A correction worth making in the same pass.** The low event is one
predicted time. Replace the continuing-low claim in the detail screen with
the [point-in-time wording](SCIENTIFIC_AUDIT.md#reproduced-examples).
Leave the curve, time and notification threshold alone.

## Day log and quick activities

- **Log** opens a small menu. One selection saves at the current instant.
  Offer Meal, Light meal, Usual meal, Large meal, Caffeine and Exercise.
  A plain Meal skips size. Sizes mean relative to the person's usual meal.
  No grams, dose, calories, intensity, scores or required follow-up. A
  fixed shortcut can go directly to a favorite choice. Provide a persistent
  edit route even after the short “Meal saved” announcement disappears.
- **Correct a mistake.** Offer an inline Undo for the entry just saved.
  Remove only that exact unedited entry. Repeat taps on the same save
  control while pending are ignored. Distinct completed entries can be
  legitimate. Do not collapse two drinks merely because they are close.
  Tapping an existing manual item opens its kind and date/time editor.
  Confirm destructive deletion. On a previous day require a time choice
  before saving an activity. Reject future instants.
- **Review a day.** Show times in the current zone, newest first. A timed
  nap and a Health workout are positioned by end with a start in detail.
  A manual Exercise is just a reported moment. Show both if a workout and
  manual report coexist, with explicit origin and no summation. Check-ins
  show the original rating and label with a route to existing history.
  Keep duration notes in a separate section so they never look like
  midnight observations. An empty list says “Nothing logged for this day”
  with a working add action. Distinguish loading or partial history.
- **A useful comparison without a score.** Selecting a check-in can reveal
  the adjacent logged items on that date in chronological order, including
  items after the rating. Use “Earlier that day” and “Later that day”.
  Use the saved timestamps and show the actual times, without a guessed
  exposure window. If no items exist, omit the comparison. This is optional
  polish after the list works. Keep the rating form itself free of cues.
- **Workouts.** Offer **Show workouts from Health** only within Day log,
  off by default. Explain that the app displays completed workouts while
  this page is open and does not copy them into its journal or export.
  A person can decline and continue manually. If enabled with no results,
  say “No workouts available for this day. You can log exercise by hand.”
  An actual read error offers retry. Turning it off clears visible results
  and stops queries. It does not change system permission.
- **Privacy.** While activities are only a diary, say “Activities don’t change
  the prediction. Events close together may be unrelated.” When M7 gives one of
  them an effect on the curve, that sentence becomes untrue for it: replace it
  for that kind with the estimate's own label and range, and keep it for the
  kinds that still change nothing. Keep manual entries local. Explain the raw
  Day log export separately from nightly history. Erase removes local
  items and display preferences. It leaves Health and Clock untouched.

## Starting a rest

**Start Nap** plans a rest opportunity. Use a duration or **Finish by**,
showing the corresponding end before starting. Offer manual minute entry
in the same short-rest range. No duration selected on first use. A person
may pin a duration in a shortcut. An end in the past or outside the range
needs correction. A rest can cross midnight or lie outside the nap window.
Warn before starting if its planned end would normally require the full
sleep editor. Keep it separate from an open overnight bedtime.

- **No alarm** is explicit. The running card says “Rest until [time] · No
  alarm”. No promise of a reminder. **Wake alarm** is an explicit opt-in
  per start, unless specified in the user's configured shortcut. Explain
  possible conflicts and hidden or separately locked app failures before
  first use. Obtain authorization in the app. Never substitute an ordinary
  notification. On denial or scheduling failure offer **Retry** or **Rest
  without an alarm**. A user who requested an alarm must not accidentally
  start a silent rest. Say “Alarm scheduled for [time]” only on success.
- **Already resting.** A second start returns the current status. Offer
  **End rest** without replacing the first alarm. An active overnight
  bedtime links back to Sleep for review, with no automatic closing.
  If a bedtime later starts elsewhere, keep its normal behavior and
  preserve the rest alarm. Do not let either infer a sleep interval.
- **Finish.** Early end cancels the app's alert or reports a cleanup
  problem. The planned end, a dismissal and an early end are all distinct
  from a wake report. Retain a quiet, dismissible receipt with the window
  labelled “Planned rest” and **Log sleep** or **Dismiss**. No recurring
  prompts. If ignored it has no effect. Starting another rest can retire
  the previous clean receipt. Explain that the app keeps only the latest
  rest, while saved notes and sleep remain.
- **Log sleep** opens the same blank length form. Show the old window for
  recall only. Never copy its duration or stop time into sleep. Choosing
  **Just woke** means now, never the scheduled end. Allow a reported nap
  to differ from the plan. A saved note or sleep closes the receipt.
  Dismiss means no sleep report, with no zero or suppression record.
- **Clock preference.** A combined Shortcut can request minutes once, start
  the silent rest, then start a Clock timer only on a new successful start.
  Label the receipt “Clock timer managed in Clock”. Explain that Sleep
  cannot tell whether it started and cannot stop it. Never watch Clock or
  infer intent from an unrelated alarm.
- **Optional surfaces.** A configured shortcut is the first fast path.
  A native control can open the start sheet or activity menu after unlock.
  A bounded Live Activity can show “Rest”, the end and a route back to the
  app. Use a generic label, no scores, meal history, sleep debt or Health
  details. Keep the in-app flow complete when disabled or dismissed.

**Nap suggestions.** Let the person answer “How much time do I have?”
by choosing a finish time. Compare it with the existing wind-down or
planned bed only to flag a calendar overlap. Show “Your rest overlaps
your planned bedtime” when true. Without a plan show only the interval.
No automatic nap alerts from low energy, no optimal length, fixed bedtime
buffer, sleep-cycle promise or automatic rescheduling. A review of
[post-nap measurements](RESEARCH.md#timing-and-the-limits-of-a-nap-timer)
supports explaining uncertainty about grogginess on demand.

## Presentation checks

Follow [DESIGN.md](DESIGN.md). Use the existing card, list, text styles
and symbols. Keep activity markers off the predicted curve. At large text
sizes switch to stacked controls and whole readable date ranges. Provide
44 pt targets, selected-state semantics, source and time in VoiceOver,
announced save and failure messages, and a visible route to undo mistakes.
Do not announce a ticking countdown every second. Honor Reduce Motion,
increase contrast, locale and 12/24-hour preferences. Make a repeated hour
unambiguous with its offset. A hidden or redacted glance must never be the
only way to stop a rest.
