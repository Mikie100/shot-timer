# Shot Timer

A free range shot timer: random start beep, listens for shots, records shot times and splits, drill presets
(Bill Drill, El Presidente, Mozambique, F.A.S.T., Blake, 5×5, Casino, 1-Reload-1, draw, controlled pair) with
pars and pass/over results, and a history you can copy out as CSV.

## Layout

| Path | What |
|---|---|
| `web/index.html` | The whole app UI. Runs in a browser on its own, and is bundled inside the iPhone app. |
| `web/fonts/` | Barlow fonts (SIL Open Font License, `OFL.txt`), bundled so the app works offline. |
| `ios/` | iPhone app: a Swift shell that shows `web/` and does the audio natively. |
| `ios/ShotTimer/ShotEngine.swift` | Native beeps (exact timing on the audio clock) and shot detection from the mic. |
| `ios/project.yml` | XcodeGen spec; generates `ShotTimer.xcodeproj`. |
| `.github/workflows/ios.yml` | Manual-only GitHub Actions build that produces an unsigned `.ipa`. |
| `tools/screens.mjs` | Renders simulated iPhone screenshots on Windows with Edge (no Mac). |

In the app, the page talks to Swift through `window.webkit.messageHandlers.timer` and Swift answers through
`window.stNative`. In a plain browser the same page falls back to Web Audio and `getUserMedia`.

## Screenshots without a Mac

```
cd tools
npm install
node screens.mjs      # writes ../screenshots/*.png
```

The script stubs the native bridge, so the page runs the same code paths it runs inside the app.

## Building the iPhone app

### With a Mac and Xcode
```
brew install xcodegen
cd ios && xcodegen generate && open ShotTimer.xcodeproj
```
Set your team under Signing & Capabilities, plug in the phone, press Run.

### With GitHub Actions (no Mac)
1. Push this folder to a GitHub repo.
2. Actions tab → **iOS build** → **Run workflow**. It never runs on push.
3. A cheap Linux job checks syntax first; only if that passes does the macOS job run (about 5–8 minutes).
   macOS minutes count 10× against a private repo's free allowance; standard runners are free on public repos.
4. Download the `ShotTimer-unsigned-ipa` artifact.

### Getting the unsigned .ipa onto an iPhone
iPhones only run signed apps. From Windows, Sideloadly or AltStore can sign the `.ipa` with your Apple ID and
install it. A free Apple ID's signature lasts 7 days (then re-sign). A paid developer account ($99/yr) lasts a year
and allows TestFlight.

## Privacy
- Policy: `web/privacy.html`, live at https://mikie100.github.io/shot-timer/privacy.html (use this URL in App Store Connect).
- App Store privacy label: **Data Not Collected**.
- `ios/ShotTimer/PrivacyInfo.xcprivacy`: no tracking, no data collected; declares the system boot time API
  (reason 35F9.1, measuring elapsed time) used by `ShotEngine` to time shots.

## Not yet done
- Untested on a real iPhone: shot detection levels and beep loudness need tuning at the range.
- History lives on the device only (no sync or backup yet).
- Bundle id `com.rangetimer.shottimer` is a placeholder; change it in `ios/project.yml`.

## License
All rights reserved; see `LICENSE`. The source is public to read, not to reuse. Fonts are under the SIL OFL.
