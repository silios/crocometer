# Walkpad (Android app)

Copies the walks that the crocometer ESP32 recorded into Android Health Connect, with one tap.
No accounts, no cloud, no analytics: the phone talks to the pad over your home Wi-Fi (plain HTTP).

What it does:

- **Live tab:** speed, a 10 minute speed graph, this walk's steps, distance, time and cadence, today's totals, and the **Sync** button. A small "Reset current walk" link drops a walk you started by mistake.
- **History tab:** every walk stored on the pad, newest first. Tap one for the details. A small icon shows whether it is already in Health Connect. **Export JSON** and **Export CSV** open the Android share sheet with the data as text.
- **Sync** writes each waiting walk as a walking exercise session, plus its steps and distance, then tells the pad (`POST /ack?id=N`) so it is not offered again. The pad is only told after Health Connect accepted the write.
- Syncing twice never makes copies: every record carries the client record id `walkpad-<session id>` (`:steps` and `:distance` for the other two), and Health Connect replaces a record it already has. Tested on a phone.
- **Settings** (gear): the pad's address, an optional IP fallback, and an opt-in "Sync when the app opens" switch (off by default).
- **About** ("i"): app version, the pad's firmware version, credits.

It asks Health Connect for three write permissions only: exercise, steps, distance. It never reads anything back.

## Build

You need Flutter 3.44 or newer (tested with 3.47), the Android SDK with platform 37 and JDK 17.
The `health` plugin requires `compileSdk` 37 and AGP 9.1+, which the project already sets.

```sh
cd app
flutter pub get
flutter test
flutter build apk --release
```

The APK is `build/app/outputs/flutter-apk/app-release.apk`. It is signed with the debug key, which is fine for
sideloading to your own phone.

## Install on the phone (tested target: Realme GT 7, Android 15+)

1. Copy the APK to the phone (USB cable, or any file transfer), open it, and allow "install unknown apps"
   for the app you opened it from. Or with a cable and USB debugging on: `adb install -r app-release.apk`.
2. Health Connect is built into Android 14 and later. On Android 9 to 13, install it from Google Play first.
3. Open Walkpad, tap **Sync** (it opens Health Connect's own permission screen the first time), and allow the three permissions on the Health Connect screen.
4. Check the result in Settings, Health Connect, Data and access.

## Settings

Tap the gear. The address defaults to `http://walkpad.local`. mDNS names are flaky on Android, so there is an
optional **IP fallback** (the pad's address on your router): it is tried when the name does not answer.

The manifest sets `usesCleartextTraffic`, because the pad speaks plain HTTP. The pad has no login and is meant
for the home network only.
