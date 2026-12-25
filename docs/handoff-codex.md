# Codex handoff, December 25, 2026

Uncommitted UI changes on codex/logging-ui in sleep-codex-clock, based on
47be065. No push or iPhone install for this UI pass. The phone still has
7948f1b. Do not merge the older drafts from sleep-codex.

- DurationChoice.swift is new. Regenerate with xcodegen. The nap log and
  rest timer share a duration sheet with an explicit Done and Cancel,
  preserving presets and no initial selection. Settings and setup use
  the same wheels with the original increments and bounds.
- Activity receipts have Edit and Undo. Day log offers direct choices.
  Sleep entry offers Just woke up. Sleep log shows both dates overnight.
  Forecast inputs explains which events count. See DESIGN.md.
- No model, data schema or permissions changed. Timed naps already
  influence the forecast. Length-only notes, rest plans, caffeine, meals,
  exercise, context notes and check-ins do not change the curve.
- iPhone Air built. 221 package tests, 224 app tests and 14 distinct UI
  tests passed across runs. logflow.xcresult covered the main, secondary
  and journal audits, large text, manual sleep, activity, nap and rest.
  logfinal.xcresult covered the final menu and copy, setup, dashboard,
  duration pickers, caffeine and direct edits. Empty, populated, light,
  dark and large text screenshots reviewed. These bundles are in
  /private/tmp. No full suite, physical alarm, manual VoiceOver or device
  testing. The system alarm test was updated for wheels but not run.
- Next step on owner approval is integrating the UI and testing on device.
  Any change to the live alertness model requires separate approval.
