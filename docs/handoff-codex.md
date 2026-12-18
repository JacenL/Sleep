# Codex handoff · December 18, 2026

Job 1 of 6 on `codex/safte-check` extends `e6acbfe`. Local commits only.
The [additional checks](RESEARCH.md#two-hour-restriction-and-daytime-sleep)
give 69.2% at 04:51 for noon sleep and 83.4% or 87.4% overnight. The noon
and 23:00 examples cross unresolved boundaries. Two-hour sleep gives a
wide range. None of these comparisons fully verifies the published result.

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

**Next step.** Create `codex/review` from this branch. Review tracking,
add seeded tests, audit parameter citations and evaluate McCauley and
Rajdev. Reproduce only fully specified models in Python. No push or merge.
