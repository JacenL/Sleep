# Sleep — personal iOS sleep & energy app

A native iPhone app, for one user (the owner), that records sleep, shows a
calendar/timeline of it, and predicts daytime alertness ("energy") from
published biomathematical sleep models. Runs entirely on-device: no server,
no account, no analytics.

`AGENTS.md` and `GEMINI.md` are links to this file, so every coding agent
follows the same rules. Edit `CLAUDE.md` only.

Read these before touching the matching area. They are the source of truth:

- `docs/SCIENCE.md` — the models, equations, parameters, citations, and what
  we may and may not claim. Read before any change in `Packages/SleepScience`.
- `docs/DESIGN.md` — screens, visual language, copy rules. Read before UI work.
- `docs/ROADMAP.md` — the current handoff, then build order and the
  definition of done for each milestone. Work on one milestone at a time, in
  order.
- `docs/RESEARCH.md` — the evidence and numerical checks behind the science,
  with commands that reproduce them. Read it when a rule or a number is
  questioned.

## Product direction

The owner wants this app to work like commercial energy-schedule sleep apps
(RISE is the reference they named) in two respects: how sleep is tracked
(automatically, from the phone, with no confirmation step) and the general
UI method (home screen is today's energy schedule as named zones; sleep
debt is the headline sleep number). Two limits on that:

- **Method, not appearance.** Never copy another app's name, wording, icons,
  colours, illustrations, screen layouts or assets. The visual design is
  this app's own, defined in `docs/DESIGN.md`.
- **Accuracy first** (owner's decision, 2026-12-22, replacing "published
  science only"). Use whatever is most accurate for the owner, in this order:
  their own data, a published model, then a best estimate from study results.
  Leave a feature out only if it would be a random guess. Label every estimate,
  and write down its reason and likely range. Don't copy a commercial app's
  undisclosed formula. Comparing results with it is fine.

## Stack

- Swift 6, SwiftUI, iOS 26 deployment target, Xcode 26. iPhone only.
- Swift Charts for every chart. SwiftData for local storage.
- HealthKit: read sleep analysis. The app may write only the user's manual
  entries, and that is not built yet, so today it only reads. Day log can
  also read workouts, only after the owner turns that on there, and only while
  it is open. They are never stored or exported.
- The owner has no Apple Watch or other wearable. Phone-only tracking is the
  main path and is fully automatic: nights are detected from the phone's
  motion and step history (CoreMotion), and can't start before the app was
  last open that evening. There is nothing for the user to confirm. Nights
  are corrected by editing afterwards. Shortcuts automations are
  an optional extra. HealthKit is kept so a wearable added later works with
  no changes.
- UserNotifications, local only. No push, no server.
- AlarmKit, only for a wake alarm the owner switches on when starting a nap.
- WidgetKit, only for three Control Center and Lock Screen controls. Each opens a form in
  the app. They hold no data and save nothing.
- No third-party dependencies. If one seems necessary, stop and ask.
- XcodeGen: `project.yml` is the source of truth for the Xcode project.
  Never hand-edit `Sleep.xcodeproj`; edit `project.yml` and run `xcodegen`.
  The `.xcodeproj` is git-ignored.

## Layout

```
project.yml                 XcodeGen spec
App/                        app target: SwiftUI views, view models, app wiring
  SleepApp, RootView        launch, tabs, refresh on return, app-use recording
  Features/Today/           Today, the home screen: the day as yarn, its events, sleep plan.
                            Also the quick row, nap and rest forms, and Day log
  Features/Sleep/           the Nights tab: last night, timeline, month, blanket, history, day
                            details, export sheet, entry editor
  Features/Insights/        the Patterns tab: averages, regularity, check-ins, phone comparison,
                            how-this-is-calculated
  Features/Settings/        settings, setup, reminders, sleep log, delete data
  Services/                 stores, motion history, detection pass, reminders,
                            day journal, planned rest and its alarm, export. AppEnvironment wires them together
  DesignSystem/             wool, knitting, the cat, colours, type, shared components
Controls/                   the controls extension. Shares only App/Services/QuickEntry.swift with the app
AppTests/, AppUITests/      app tests, and UI tests with accessibility audits
Packages/SleepScience/      pure Swift package. No UIKit/SwiftUI/HealthKit imports.
  Sources/SleepScience/     models, debt ledger, night detection, parameters
  Sources/SleepCurve/       command-line tool for curves and research reports
  Tests/SleepScienceTests/  unit + golden tests
  Verification/             Python checks that don't use the app's code
Tools/make_icon.swift       redraws the app icon
docs/                       SCIENCE.md, DESIGN.md, ROADMAP.md, RESEARCH.md
private-sleep/              git-ignored real data and notes. Never commit it
```

The hard boundary: **all science lives in `Packages/SleepScience`** and takes
plain value types in (sleep intervals, a sleep-need setting, a time range) and
returns plain value types out (alertness samples, events, debt). The app
target never contains a model constant or an equation. This keeps the science
testable with `swift test` in seconds, with no simulator.

## Commands

```
swift test --package-path Packages/SleepScience      # science tests; run after every science change
xcodegen                                             # regenerate project after project.yml or file adds
xcodebuild -project Sleep.xcodeproj -scheme Sleep \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
xcodebuild ... test                                  # app-level tests
```

A change is not done until the science tests pass and the app builds for the
simulator. For UI changes, also launch in the simulator and look at the screen
in both a data-rich and an empty state before calling it finished.

The full app and UI suite takes about 8 minutes split over two simulators.
Run `build-for-testing` once, then `test-without-building` on each with
`-only-testing:` and `-skip-testing:`. The UI tests are much the slowest part,
so run only the ones a change touches while working.

**Invented data in the simulator.** Debug builds take launch arguments:

```
xcrun simctl launch --terminate-running-process booted com.jasonliang.sleep \
  -setupOffered YES -fixture regular -tab sleep -previewHour 14.5
```

| Argument | Effect |
| --- | --- |
| `-fixture regular\|short\|irregular\|sparse\|empty` | an invented history, kept in memory |
| `-fakeMotion YES`, `-completedMotionWeek YES` | runs detection on an invented week, up to now or with every night decided |
| `-justWoke YES`, with `-previewHour 6.9` | an invented week, with the app opened two minutes after waking: "Last night so far" |
| `-tab sleep`, `-nightsView Month` | opens on a tab (`energy` is Today, `sleep` is Nights, `insights` is Patterns) or a view of Nights (`Timeline`, `Month`, `Blanket`) |
| `-previewHour 14.5`, `-previewDark YES` | a time of day, or dark mode. `NO` forces light |
| `-setupOffered YES` | skips the first-launch setup |
| `-cat ginger` | the cat's coat: `grey`, `ginger`, `black`, `cream`, or `none` |
| `-sampleCheckIns YES` | with `-fixture`, adds invented check-ins to a regular history |
| `-motionChoice grant` | with `-fixture`, how the Motion & Fitness question gets answered. Any other value denies it |
| `-reminderDeliveryTest YES` | with `-fixture`, sends real notifications in the simulator |

### On the owner's iPhone

Install only when the owner asks or agrees. The phone must be unlocked, and on
USB or the same Wi-Fi. Find `<id>` with `xcrun devicectl list devices`. Other
people's devices can appear there, so check that it is the owner's.

```
# 1. Back up first, every time, into the git-ignored folder
mkdir -p private-sleep/phone/<name>
xcrun devicectl device copy from --device <id> --domain-type appDataContainer \
  --domain-identifier com.jasonliang.sleep --source "Library/Application Support" \
  --destination private-sleep/phone/<name>
# 2. Build and install over the top. Never uninstall: that deletes their data
xcodebuild -project Sleep.xcodeproj -scheme Sleep -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath <temp folder> \
  -allowProvisioningUpdates build
xcrun devicectl device install app --device <id> \
  <temp folder>/Build/Products/Release-iphoneos/Sleep.app
```

Copy the database again afterwards and check that the rows of `ZSLEEPENTRY` in
`default.store` are unchanged. If a change adds or alters a stored model, first
open a private copy of the backup in the simulator with the new build, then
uninstall it there.

Don't launch the app on the phone from here to check it. In the evening each launch
counts as the owner still being up, which can move that night's start. Look at
screens in the simulator.

The free developer account's signing lasts 7 days. After that the app won't
open until it is built and installed again, and its data stays. A rebuild
reuses the old profile and keeps the old date for as long as Xcode has it cached.
The controls extension, `com.jasonliang.sleep.controls`, has a profile and a date of its
own, so check both. The earlier one counts.
To get a new one, an Apple account must be signed in to Xcode. With the owner's
yes, move the files for `com.jasonliang.sleep` and its controls out of
`~/Library/Developer/Xcode/UserData/Provisioning Profiles`, then build into a new
folder. An old build folder gets the new profile without being signed again. Check
the signature with `codesign --verify --deep --strict`, read the date from the
build and put it in the handoff:

```
security cms -D -i <temp folder>/Build/Products/Release-iphoneos/Sleep.app/embedded.mobileprovision \
  | plutil -extract ExpirationDate raw -
# and the same for Sleep.app/PlugIns/SleepControls.appex/embedded.mobileprovision
```

## Scientific rigor rules

These exist because the app's whole value is that its numbers are both as
accurate as they can be and honest about what they are. A number presented as
more certain than it is, is worse than no number. A feature left out because no
single paper covers it whole is a lost chance at accuracy: see "accuracy first"
above and `docs/SCIENCE.md` section 1.1, which says how a number is chosen.

1. **Every constant has a source or a stated reason.** Published parameters live
   only in `Parameters.swift`, each with a doc comment naming the paper and the
   table or equation it came from. Best estimates live only in `Estimates.swift`,
   each with the study results behind it, a likely range and a way to switch it
   off. Never present one as the other. A value tagged `UNVERIFIED` in `docs/SCIENCE.md`
   was written from memory and must be checked against the primary paper
   before it ships. None has the tag now. If you add a value and cannot access
   its paper, tag it and tell the user; do not silently treat it as confirmed.
2. **Estimate openly, never guess.** Where no published model covers a case,
   build the best estimate the study results support and write it in
   `docs/SCIENCE.md` first. If nothing supports even a direction or a rough size,
   leave it out and say so. Where the app
   needs a display convention that is not science (for example mapping the
   alertness scale to a percentage), it goes in `DisplayConventions.swift`,
   labelled as a convention, and is described as such in the in-app
   "How this is calculated" screen.
3. **Models sit behind the `AlertnessModel` protocol** so the v1 model can be
   replaced by a better one without touching the UI.
4. **Golden tests encode published behaviour**, listed in `docs/SCIENCE.md`.
   If a golden test fails after your change, the change is wrong until shown
   otherwise; do not loosen the test to make it pass. An estimate gets tests of
   its own: its direction, its size at stated inputs, and that it stays inside
   the range written in `docs/SCIENCE.md`.
5. **Measure an accuracy change before keeping it.** Where the owner's own
   record can judge a change (night detection above all), compare it with the
   held-out nights in `private-sleep/analysis/` and keep it only if the error
   drops. Don't tune on the nights used to judge it. Where their data can't
   judge it yet (the energy curve, until check-ins exist), say exactly that:
   the change is justified by the studies behind it, not shown to fit them.
6. **Claims in UI copy are limited** to what `docs/SCIENCE.md` section
   "What we can claim" allows. Predictions are estimates from group-average
   models: say "predicted", "estimated", "likely". An estimate that is not a
   published model also carries, within one tap, what it rests on and how
   uncertain it is. No medical claims, no diagnosis, no sleep-stage scoring of
   our own.
7. **Time is handled with `Date` and `Calendar` only.** No arithmetic on
   hour-of-day doubles outside the science package's own circadian phase
   maths. Sleep that crosses midnight, DST changes, and time-zone travel all
   need tests. A sleep episode belongs to the day on which it ends.

## Code conventions

- Swift 6 strict concurrency on. `@Observable` view models, `@MainActor` UI.
- Views stay small and dumb: they render view-model state. No HealthKit or
  science calls from a `View` body.
- Services are protocols with a real and an in-memory fake implementation so
  previews and tests never need HealthKit or the notification centre.
- Every screen has SwiftUI previews for: typical data, no data, and
  permission denied.
- HealthKit read permission cannot be queried; an empty result may mean
  "denied". Always design the empty state to offer manual logging.
- Keep the pending notification count well under iOS's limit of 64: schedule
  at most the next 48 hours and reschedule whenever sleep data changes.
- Comments explain why, not what. No commented-out code.

## Usage limits

This project is built by one person on a single Claude Pro subscription.
There is no second account and no API budget.

- Never suggest, enable, or rely on paid extra usage, API billing, or a plan
  upgrade. If the usage limit is reached, the work simply pauses until the
  limit resets, and continues in the next session.
- Because a session can end abruptly at the limit, keep work resumable:
  finish one small step at a time, leave the build and tests passing between
  steps, and when a milestone is partly done, state exactly what is finished
  and what is left so a fresh session can pick it up from the docs and the
  code alone.
- Be economical: read only the files a task needs, and do not spawn
  subagents or run broad searches where a targeted read will do.
- **Near or at a limit, finish up, then restart after it refreshes.** This
  applies to any agent working here (Claude, Codex, Gemini). When you know the
  limit is close, start nothing new. Finish the step in hand, leave the build
  and tests passing, and write your handoff (see "Working across agents"):
  what is done, what is uncommitted, what is left, and the exact next step.
  If you can schedule your own continuation, set it for just after the reset
  and carry on from that handoff. If you can't, tell the owner when the limit
  resets and that "continue" is enough to pick the work up. The rules on
  asking before a commit, a push or a change of meaning still apply after a
  restart.

## Working across agents

Claude, Codex and Gemini can work at the same time, each in its own git
worktree. Git carries the code, the docs carry the reasoning, and the handoff
says where things stand. Nothing needed to continue may live only in one
agent's own memory or chat.

| Agent | Folder | Branch | Simulators |
| --- | --- | --- | --- |
| Gemini | `Sleep` (the main folder) | `m2-data-layer` | iPhone 17 Pro |
| Claude | `Sleep/sleep-claude` | `claude/<task>` | iPhone 17 Pro Max, iPhone 17e |
| Codex lead | `~/orca/workspaces/Sleep/lead` | `JacenL/lead`, then `codex/<task>` | iPhone 17 |
| Codex (inactive) | `Sleep/sleep-codex-clock` | `main` | — |

The owner's own phone is an iPhone 17. They asked for testing on that size, not
on the iPhone Air.

The lead workspace sits outside `Sleep`. All worktrees share its repository, so a commit made
in one is visible in all. Uncommitted changes are not. `sleep-codex` is Codex's old
folder, with first drafts that newer code replaced. Don't merge them, and don't
delete them without the owner's yes.

Git in the main folder ignores them because `.git/info/exclude` lists them by name.
That file is local and never pushed. Add any new worktree to it, or its folder can be
committed by mistake. `grep -r` and `find` run from `Sleep` also search the other
agents' copies, so use `git grep` there. If a folder is ever moved, delete its
`Packages/SleepScience/.build`, which has the old path built in.

- **Stay in your own folder.** Read another agent's work through git
  (`git log --all`, `git show <branch>:<file>`). Never edit, switch or clean
  its folder.
- **Claim an area first.** The owner gives each agent a task. Two agents don't
  edit the same files at once. If your task needs a file that another branch
  has changed, stop and ask.
- **Use only your own simulators,** also when splitting the test suite. Put the
  name in place of `booted` in the commands above, and in `-destination`. All
  three builds share one app identifier, so on a shared simulator each launch
  ends the other agent's test run. It looks like a crash with no crash report.
- **Combine one branch at a time,** when the owner asks. First merge
  `m2-data-layer` into your branch, fix conflicts there, and run the science
  tests and a build. Then merge your branch into `m2-data-layer` from the
  folder that has it checked out, only while that folder is clean.
- **Keep your handoff in `docs/handoff-<agent>.md`** while you work on your own
  branch, or every merge conflicts in `docs/ROADMAP.md`. When the branch is
  combined, move what still matters into "Status and handoff" there and delete
  the file.
- **Never use a bare `git stash`.** The stash is shared by every folder.
- **Keep the Mac awake for long runs** with `caffeinate -is -t <seconds>`. It
  sleeps after a minute without input, which freezes every agent and makes
  tests look stuck or time out.
- **The iPhone takes one build at a time.** Install only from `m2-data-layer`
  or `main`, so a half-finished branch never replaces the owner's app.
- `private-sleep` in the extra folders is a link to the one real copy in
  `Sleep`. A change there changes it for everyone. A new worktree needs the
  link (`ln -s ../private-sleep private-sleep`) and its own `xcodegen` run.

**Picking up:**

1. Read this file, then "Status and handoff" at the top of `docs/ROADMAP.md`,
   then your own `docs/handoff-<agent>.md` if there is one.
2. Run `git status` and `git log --oneline -10`. Treat uncommitted changes as
   work in progress. Continue them. Never discard or overwrite them.
3. If `private-sleep/` exists, read `private-sleep/analysis/NOTES.md` before
   any work on night detection. It holds the owner's real nights and the test
   results. It is git-ignored and must stay that way.
4. Run the science tests and a simulator build before changing anything, so
   you know what was already broken. After switching branches or merging, run
   `xcodegen` again first.

**Handing over** (at the end of a session, and near a usage limit):

1. Leave the build and tests passing, or say exactly what fails.
2. Update your handoff: what changed, what is uncommitted or unpushed, what was
   checked and how, what was not, and the next step. Replace what is out of
   date. Don't append a diary.
3. Put decisions where the next agent will look: science in
   `docs/SCIENCE.md`, design in `docs/DESIGN.md`, and the owner's standing
   preferences in this file.
4. Only one agent edits in a folder at a time. If files change under you, stop
   and ask.

Credit the agent that wrote a commit with its own `Co-Authored-By` line.

## Git and GitHub

The remote is `origin`, https://github.com/JacenL/Sleep (public). The default
branch is `main`. This is a solo project: no pull requests or reviews are
required.

- **The repo is public.** Never commit anything personal or secret: real
  sleep data, CSV exports, HealthKit dumps, screenshots containing real data,
  signing certificates, provisioning profiles, tokens, or `.env` files. Test
  fixtures use invented data only, and invented times must not sit close to
  the owner's real ones. If a file like that needs to exist locally,
  add it to `.gitignore` first.
- **Commit identity** is already set for this repo to GitHub's private
  noreply address. Do not change `user.email`, and do not write the owner's
  real email address into any file or commit message.
- **Branching:** do each milestone on a branch named `m<n>-<short-name>`
  (for example `m2-data-layer`). When the user accepts the milestone,
  fast-forward `main` to it, push `main`, and delete the branch. Keep `main`
  always building with tests passing. Agents working side by side use
  `<agent>/<task>` branches off the milestone branch, as described in
  "Working across agents".
- **Commits:** small, one concern each, in the order the work makes sense to
  read. Subject line in the imperative, under about 70 characters ("Add debt
  ledger"), with a body only when the why is not obvious. Run the science
  tests and the simulator build before committing.
- **Commit only when asked. Push only when asked.** "Commit this" does not
  mean push.
- **Never rewrite pushed history:** no force-push, no amend or rebase of
  commits already on `origin`. Fix mistakes with a new commit. If something
  private is pushed by accident, stop and tell the user immediately rather
  than trying to hide it.
- **Never commit generated files:** `Sleep.xcodeproj`, `.build/`,
  `DerivedData/` (already git-ignored).

## Working agreement

- Ask before: adding a dependency, changing a published parameter, adding a
  HealthKit data type, or anything that changes what a number on screen means.
  The owner approved the accuracy-first programme in `docs/ROADMAP.md`
  ("M7 — Accuracy first") on 2026-12-22, so the items listed there don't need
  asking again; a change to what a number means still does, and so does
  anything that sends their data off the phone.
- When the owner has to do something by hand, give one step at a time, and
  don't list the later ones. They asked for this on 2026-11-13.
- Commit and push only when asked; see "Git and GitHub" above.
- The owner wants tracking hands-free. Don't add a step they must remember.
- When a milestone in `docs/ROADMAP.md` is complete, say what was verified
  and how, and what was not.
