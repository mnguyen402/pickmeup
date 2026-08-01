# Moan When Pick Up Phone

A novelty Android app: **arm it, and your phone plays a sound when you pick it up
and another when you put it down — even with the screen off and the app closed.**

This is the Android-first build. iOS can't do the always-on background version
(iOS suspends closed apps and won't wake them on motion), so Android is where the
real magic lives.

## How it works

- A **foreground service** (persistent notification) keeps a background isolate
  alive while the screen is off. This is the only OS-sanctioned way to keep
  listening — hence the notification you'll see while it's armed.
- That isolate subscribes to the **accelerometer** (`sensors_plus`), feeds the
  motion into a small state machine (`lib/pickup_detector.dart`), and plays a
  sound (`audioplayers`) on pick-up / put-down.
- **Detection logic** (orientation-agnostic, no calibration):
  - *Pick up* = motion spikes above a threshold while resting.
  - *Put down* = motion falls to near-zero and stays there for ~1s while held.
  - A single **Sensitivity** slider scales the thresholds.

## Project layout

| File | Purpose |
|---|---|
| `lib/pickup_detector.dart` | Pure Dart state machine (unit-tested) |
| `lib/service.dart` | Foreground `TaskHandler`: sensors → detector → audio |
| `lib/main.dart` | UI: first-run permissions, arm/disarm, sensitivity, sound preview |
| `assets/sounds/*.mp3` | Placeholder pick-up / put-down tones (replace with your own) |
| `test/pickup_detector_test.dart` | Detector unit tests |

The sounds are generated placeholder chirps — drop in your own `pickup.mp3` /
`putdown.mp3` (same names) to replace them.

## Run it on your phone

1. Plug in your Android phone with **USB debugging** enabled
   (Settings → Developer options → USB debugging).
2. Confirm it's seen: `flutter devices`
3. `flutter run` (or install the built APK from
   `build/app/outputs/flutter-apk/app-debug.apk`).

## Test the core feature

1. Open the app → tap **Arm it**.
2. Grant the two first-run prompts: **notifications**, then **disable battery
   optimization** (both are required so it survives the screen being off).
3. You'll see a persistent "Listening…" notification.
4. **Lock the phone, set it face-down on a table, wait a second, then pick it
   up.** You should hear the pick-up sound with the screen still off; set it
   down and after ~1s you'll hear the put-down sound.
5. Adjust **Sensitivity** if it triggers too easily or not enough (updates live).
6. Leave it armed ~10–15 min to confirm it survives Android Doze.

If nothing plays with the screen off, the usual culprit is an aggressive OEM
battery manager (Xiaomi/Huawei/OnePlus/Samsung) — allow "Auto-start" / lock the
app in recents / set battery to "Unrestricted".

## Not yet built (planned next)

- Two-tier monetization (preset sound packs / custom upload) via RevenueCat.
- Record-your-own custom sounds.
- iOS "session" version (works while the app is open).
