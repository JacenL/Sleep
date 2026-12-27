# Public README

On `codex/public-readme` from `025dc2c`. Commit `c1f3d02` adds the README and
six simulator captures in `docs/screenshots/`. The follow-up documents the lead
workspace in `CLAUDE.md` and records these checks. Both commits are local.
No app, science, signing or storage changes. No push or merge. Keep the repo
unlicensed unless the owner changes that decision.

- Both public branches shared the same 161 commits at review. Existing identifiers
  and personal observations in earlier docs were reported to the owner. No
  redactions or history changes were requested. Keep local setup notes private.
- Xcode 26.6 and XcodeGen 2.46.0 generated and built a fresh public clone for
  iPhone 17 Simulator. The example prefix was also tested without the original
  team in a separate checkout, including an unsigned iPhone build. The app and
  controls IDs and the reminder identifier matched the instructions. No new
  account, provisioning or physical device test. The exact five demo arguments
  opened the 28-night Blanket in dark mode via simctl. Xcode's GUI steps were
  not exercised.
- On December 26 the package tests and simulator build passed. Xcode's full
  iPhone 17 run passed all 521 tests (233 science, 242 app and 46 UI) with
  none skipped. Existing actor-isolation warnings remain in Card and TodayCat.
- Light images use the regular and irregular in-memory fixtures. Dark images
  use the irregular fixture with the sleep planner open or Nights scrolled.
  Claude edited the draft once. Gemini reviewed the presentation and install
  guide and rechecked the corrections. The local preview was checked at
  desktop and phone widths. The live GitHub rendering is still unverified.

Next, wait for the owner's approval before merging or pushing. Keep
GitHub metadata suggestions separate from the files. Renew device signing only
with separate approval, following the procedure in `CLAUDE.md`.
