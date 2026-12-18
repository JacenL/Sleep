# Codex handoff · December 18, 2026

Branch `codex/safte-check` started at `codex/work` (`aa01bf5`). The owner
requested M2b step 1 only. The local verification commit includes this
handoff, [RESEARCH.md](RESEARCH.md#safte-review-in-progress) and
[`check_safte.py`](../Packages/SleepScience/Verification/check_safte.py).
The branch is unpushed. App and Swift sources are unchanged.

**Hold implementation.** The five-minute restoration delay starts again
when sleep resumes. The original 2004 intensity and inertia equations
leave nonpositive intensity unresolved. The exact phase algorithm and
the inputs behind the day-seven 64% claim could not be verified. The
script gives conditional bounds only. No patent settings or revised
capacity equations enter it.

**Checked.** After switching branches, ran `xcodegen`. Before and after
the work, all 125 tests passed with `swift test --package-path Packages/SleepScience`
and the Sleep scheme built for iPhone Air in the simulator. Ran
`python3 Packages/SleepScience/Verification/check_safte.py`. A separate
calculation in deficit units agreed on all 2,880 fixed-phase bounds to
within 1e-12 percentage points. No app or UI tests or device install.

**Next step.** Wait for the owner. If verification resumes, look for an
original fixed-capacity specification or author reference run that gives
the missing rules, exact sleep schedule, initial state and sample times.
Keep v1 pending that evidence and the owner’s decision.
