# Claude's handoff

Folder `sleep-claude`, branch `claude/work`, on top of `c6ba856`. December 22, 2026.
Everything below is **uncommitted**. Science tests 181, app tests 209, the app
builds for the iPhone 17 Pro Max simulator, and `testShortNightCard` and
`testSecondaryScreensAccessibilityAudit` pass. Both verification scripts match
the app's reports.

## Accuracy first (the owner's rule of December 22)

The owner replaced "published science only" with **accuracy first**: the most
accurate number available for them — their own data, then a published model, then
a best estimate from study results — left out only where it would be a random
guess, and always labelled with its range. They approved the plan that set this
out and said to start.

Done in this folder:

- `CLAUDE.md`: product direction, the rigor rules (a new rule 5 on measuring an
  accuracy change before keeping it), and the working agreement.
- `docs/SCIENCE.md`: section 1.1, "How a number is chosen", with the four steps,
  the labelling duty, where each kind of value lives, and a register of best
  estimates that is still empty. Section 10 allows the wording an estimate needs.
  Sections 3.1, 4 ("Inputs not in v1") and 4.1 (zones) now point at the new rule
  instead of ruling the features out. Section 4.3 is the new model below.
- `docs/DESIGN.md`: the principle, the three kinds of number kept apart, copy
  rules for an estimate, and what "How this is calculated" must open with.
- `docs/FEATURES.md`: the deferred row split into what M7 now covers and what
  stays out.
- `docs/ROADMAP.md`: "M7 — Accuracy first", the backlog of 11 items in order with
  how each is judged, plus the four questions waiting on the owner.
- `App/Features/Insights/InsightsView.swift`: "How it works" opens with what
  these numbers are. The scroll budget in the UI test went from 14 to 22 swipes
  because the screen is longer.

## The unified model of performance, added today

`Packages/SleepScience/Sources/SleepScience/UnifiedPerformance.swift`, with
`Tests/SleepScienceTests/UnifiedPerformanceTests.swift` (11 tests),
`Sources/SleepCurve/Unified.swift` (`sleep-curve --ump`) and
`Verification/check_ump.py`. Written up in `docs/SCIENCE.md` section 4.3, which
holds the equations, the parameter table and the limits.

Ramakrishnan et al. 2016, both papers, read in full from the authors' PDFs:
Sleep 39(1):249–262 (equations 1–5b) and Sleep 39(10):1827–1841 (equations 1–6b,
Table 3's parameters, the caffeine factor). It is the first model here that
covers performance still worsening through a fortnight of short nights *and* the
effect of a caffeine dose, both with published parameters.

- Two independent implementations agree to three decimals: the Swift one steps
  the states piecewise-analytically, the Python one integrates them with
  Runge–Kutta. Run `swift run --package-path Packages/SleepScience sleep-curve
  --ump | python3 -I Packages/SleepScience/Verification/check_ump.py`.
- Nothing on screen uses it. It feeds no number in the app.
- Two things to know before it ever does: there is no published conversion from
  its lapses to this app's alertness scale, and its level is not interpretable at
  all — both papers add a per-study constant before comparing with data, so a
  settled 8 h sleeper comes out at 1.7 lapses and a late riser at −0.5.
- `swift test --package-path Packages/SleepScience --filter UnifiedPerformanceTests`
  covers the closed-form waking branch, the debt floor, the settled state,
  restriction that keeps worsening, recovery, the caffeine factor's shape and
  dose response, and independence from the integration step.
- Not yet written: the matching results section in `docs/RESEARCH.md`, near
  `### Rajdev 2013`, with the reproduction output in full. Section 4.3 stands
  without it, but RESEARCH.md is where a questioned number is meant to be
  checked, so it is the next documentation job.

## SAFTE, implemented the same day

`Packages/SleepScience/Sources/SleepScience/SAFTEModel.swift` with
`Estimates.swift`, 21 tests in `SAFTEModelTests.swift`,
`Sources/SleepCurve/SAFTE.swift` (`sleep-curve --safte`) and
`Verification/check_safte_model.py`. Specified in `docs/SCIENCE.md` 4.1.1,
results in `docs/RESEARCH.md`, "Implemented, December 22, 2026".

This is the model the owner's zones need: its own equations give a morning peak,
an afternoon dip and an evening peak, at 09:25, 14:30 and 19:13 on a regular
schedule, the dip about 3.4 points deep. Neither the three-process model nor the
unified model produces a dip at all — the unified model's five-harmonic term has
exactly two turning points a day, which a test pins.

It had been on hold since December 18 for three things the 2004 paper does not
settle. Under the accuracy-first rule those are now labelled best estimates with
derivations, ranges and off-switches, and they are the first three rows of the
register in SCIENCE.md 1.1:

1. Restoration is bounded — the printed rate goes to −0.714 units a minute at a
   full reservoir, which would mean sleep emptying it. Measured against the
   printed form: 0.016 effectiveness points at most, so it keeps the equations
   inside their meaning rather than changing predictions.
2. Grogginess after a bout that restored nothing is the limit of Eq. 5, which
   divides by zero there.
3. The phase stays at 18:00 local time. With this one switched off the model
   returns no samples for a drifting history rather than a prediction it cannot
   defend — that is what the empty row in the report's last section means.

Two independent implementations agree on all 48 numbers of the report; the
Python transcribes equations 1–8 from the paper, not from the Swift.

**The finding that matters for the model choice.** SAFTE's response to
restriction settles within about three days — nine tenths of the fall over
fourteen six-hour nights lands in the first three — because the reservoir's own
feedback balances the nightly loss. McCauley and the unified model keep
worsening through the second week. No model has both the shape of the day and
the shape of the fortnight, so adopting one trades away the other. That is the
owner's decision (SCIENCE.md 4.1, step 5), and it is now a choice between three
working, reproduced models.

## Next step

M7 item 1, which starts with the owner's real nights: copy the phone's database,
compare the detected start and end with what they remember, and write the result
in `private-sleep/analysis/NOTES.md`. Collect those nights before changing the
detection rule — they are both the acceptance test for M2 and the measuring stick
for every later change.

Waiting on the owner: whether a small Mac helper may tell the app when the Mac was
last used; whether logged activities should move the main energy number or sit
beside it; whether they will do two or three check-ins a day for a fortnight; and
whether the app may set their sleep need itself or only suggest it.
