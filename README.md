<p align="center">
  <img src="App/Resources/Assets.xcassets/KnitIcon.appiconset/AppIcon.png" width="76" alt="">
</p>

<h1 align="center">Sleep</h1>

<p align="center">
  <strong>Last night in stitches. Today in yarn.</strong><br>
  Automatic sleep estimates and a daily energy forecast, using just your iPhone.
</p>

<p align="center">
  <a href="#try-it-in-the-simulator">Demo</a> ·
  <a href="#install-on-your-iphone">iPhone setup</a> ·
  <a href="#how-it-works">How it works</a>
</p>

<p align="center">
  <a href="docs/screenshots/today.png"><img src="docs/screenshots/today.png" width="31%" alt="Today in light mode. A ginger cat sits on a knitted strip showing last night's sleep. Below, a ball of yarn marks the current energy estimate at 95% of rested peak."></a>
  <a href="docs/screenshots/nights.png"><img src="docs/screenshots/nights.png" width="31%" alt="Nights in light mode. Knitted bars line up a week of bedtimes and wake times, including one day with only a nap."></a>
  <a href="docs/screenshots/patterns.png"><img src="docs/screenshots/patterns.png" width="31%" alt="Patterns in light mode. Fourteen knitted bars show daily sleep, with an average of 6 h 54 min."></a>
</p>

Sleep is a personal project for tracking sleep without a watch. There's no button to remember at bedtime and nothing to confirm in the morning.

**Today** follows a thread from waking to bedtime. Drag the ball of yarn to see when your energy might peak or dip. The cat follows the same prediction.

**Nights** lines up a week of sleep. See the little patch of blue on Monday? That's a nap. Tap a night to see where its estimate came from or correct it.

**Patterns** shows your usual hours and how regularly you sleep. Scroll down to see your estimated sleep debt or log an alertness check-in to compare how you feel with the forecast.

<p align="center">
  <a href="docs/screenshots/plan.png"><img src="docs/screenshots/plan.png" width="31%" alt="Sleep plan in dark mode. Two knitting needles mark a night from 23:00 to 07:00 above tomorrow's predicted energy curve."></a>
  <a href="docs/screenshots/month.png"><img src="docs/screenshots/month.png" width="31%" alt="Month in dark mode. Each day's knitted square fills toward the sleep target."></a>
  <a href="docs/screenshots/blanket.png"><img src="docs/screenshots/blanket.png" width="31%" alt="Blanket in dark mode. Rows of stitches show when sleep happened over four weeks, with colour showing its duration."></a>
</p>

On **Today**, scroll below the yarn and tap **Sleep plan**. Drag a needle to try a different bedtime and see how tomorrow's forecast changes. Trying one saves nothing and sets no alarm.

In **Nights → Month**, a square fills when your estimated time asleep meets your target. The label shows the time recorded, which can include time awake in bed. **Blanket** knits one row per night, with colour showing duration.

*All six screenshots show invented data in the iPhone 17 simulator. Select an image to see it full size.*

## How it works

- **Detecting nights.** With Motion & Fitness access, Sleep looks for long stretches when your iPhone stayed still and checks them against your step history. Opening the app in the evening tells it you're still up. You can also log sleep by hand or let Sleep read sleep records from Apple Health.
- **Estimating sleep debt.** Sleep uses a study average to convert time in bed to time asleep. In the Nights screenshot, 8 h 30 min in bed becomes about 7 h 17 min of estimated sleep. Over 14 days, shortfalls against your target add to your estimated debt and extra sleep reduces it.
- **Forecasting energy.** The Three-Process Model of Alertness combines your sleep history with daily rhythms. The percentage compares predicted alertness with a simulated well-rested peak. You can switch off the extra estimates for grogginess after waking and for caffeine with a known dose.

### What's unproven

If you leave your phone on a desk while you work, Sleep can mistake that stillness for time in bed. It can also miss a waking or a whole night. With enough history, it can fill gaps between recorded nights using your usual sleep, and those nights are estimates too.

The forecast hasn't been validated for individual use. It can understate the effects of several short nights in a row. Check-ins let you see where your experience differs.

> [!IMPORTANT]
> Sleep is a personal project and does not provide medical advice or diagnose sleep problems. Never use the forecast to decide whether it's safe to drive or work.

### Privacy

Sleep stores its records on your iPhone. The app has no accounts, server or analytics. Reminders are local. If you export your sleep history, you choose where the file goes.

Apple Health access is optional and read-only. If you opt in to seeing workouts in Day log, Sleep reads them only while it's open and never stores or exports them.

## Try it in the simulator

You'll need a Mac with Xcode 26, an iOS 26 simulator and [XcodeGen](https://github.com/yonaskolb/XcodeGen#installing). Open Xcode once to finish setup. If you need a simulator runtime, install iOS 26 under **Xcode → Settings → Components**. If you use Homebrew, install XcodeGen with `brew install xcodegen`.

```sh
git clone https://github.com/JacenL/Sleep.git
cd Sleep
xcodegen
open Sleep.xcodeproj
```

The Xcode project is generated from `project.yml`, so it appears only after running `xcodegen`.

1. Select the **Sleep** scheme and an iPhone 17 simulator.
2. Choose **Product → Scheme → Edit Scheme → Run → Arguments**. Under **Arguments Passed On Launch**, add each line below as a separate checked entry.

   ```text
   -setupOffered YES
   -fixture irregular
   -tab sleep
   -nightsView Blanket
   -previewDark YES
   ```

3. Close the scheme editor and press **⌘R**. You'll see a blanket made from four weeks of invented nights. Then open **Today** and drag the yarn.

The demo keeps its records in memory. **Uncheck all five arguments before running on a real phone.**

## Install on your iPhone

You'll need the Mac setup above, an iPhone running iOS 26 or later and a free Apple Account (Apple ID). [Apple supports HealthKit](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) with a free developer account. Leave the capability enabled even if you plan to decline Health access on the phone.

1. **Get the code.** Use the [clone instructions above](#try-it-in-the-simulator). If the project is open in Xcode, close it. Open [`project.yml`](project.yml) in a text editor and find the value after `bundleIdPrefix:`.
2. **Choose your identifiers.** Replace that prefix **everywhere** in `project.yml`, `App/SleepApp.swift` and `Controls/SleepControls.swift` with a unique prefix of your own, keeping all the suffixes. For example, `org.example.starlight42` gives the app `org.example.starlight42.sleep` and its extension `org.example.starlight42.sleep.controls`. This also keeps the background reminder identifier in sync.
3. **Regenerate the project.** Remove the `DEVELOPMENT_TEAM` line from your local `project.yml`. Run `xcodegen` again, then `open Sleep.xcodeproj`. XcodeGen recreates the project and updates the app's Info.plist.
4. **Set up signing.** Sign in under **Xcode → Settings → Apple Accounts**. Select the blue project icon, then **Sleep → Signing & Capabilities**. Enable **Automatically manage signing** and select your **Personal Team**. Repeat for **SleepControls**. If you regenerate the project later, select the team again.
5. **Run it.** Connect and unlock your iPhone. Trust the Mac if prompted and follow Apple's [Developer Mode instructions](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device). Choose your iPhone as the destination for **Sleep** and press **⌘R**.
6. **Turn on automatic estimates.** Choose **Set up Motion & Fitness** during setup and allow access. If you skipped it, look in the app under **Settings → Sleep log**. If you denied access, use **Settings → Privacy & Security → Motion & Fitness** on your iPhone.

> [!WARNING]
> **Free signing lasts about a week.** [Apple's Personal Team profiles](https://developer.apple.com/help/account/basics/about-your-developer-account) expire seven days after issue. The app and controls have separate profiles. If either expires, build and run again using the same team and identifiers. **Keep the app installed.** Deleting it removes its local records.

## Explore the code

The [SwiftUI app](App) handles the screens and device permissions. The [SleepScience package](Packages/SleepScience) contains the calculations and runs without a simulator. To test it with Swift 6.2 or later on macOS 26, run this from the repo root.

```sh
swift test --package-path Packages/SleepScience
```

- [Model notes](docs/SCIENCE.md) cover the equations and assumptions.
- [Research checks](docs/RESEARCH.md) work through examples.
- [Design notes](docs/DESIGN.md) explain the knitting.

## License

No open-source license has been granted. You can view and fork this public repository on GitHub. Please ask before reusing or redistributing the code or artwork.
