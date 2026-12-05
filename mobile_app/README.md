# SmartHome Mobile App (Flutter • HC-05 Classic + BLE)

Companion Android application for the **TM4C123GH6PM SmartHome** firmware (CSE322).

## Features
- **Dual-Mode Bluetooth Support:**
  - **HC-05 (Bluetooth Classic SPP / RFCOMM):** Native Android Kotlin bridge in `MainActivity.kt` (no unstable third-party Classic plugins). Pair your `HC-05` once in Android Settings (PIN `1234` or `0000`), then connect with one tap.
  - **Bluetooth LE (HM-10 / AT-09 / HC-08 / NUS):** Auto-discovers `FFE0/FFE1`, Nordic UART, or custom BLE UART services with 20-byte chunking and `\n`-framed RX buffering.
- **220 V Lamp & Power Plug Controls:** Sends `LAMP:1|0` and `PLUG:1|0`, displays confirmation state on `ACK:...`, and syncs automatically on connect via `STATUS?`.
- **Live Room Temperature & Alert:** Displays `TEMP:xx.x` every second, lets you set any whole-number temperature limit (`LIMIT:<int>`), and triggers a red alert banner + haptic feedback on `ALARM:1` / `ALARM:0`.
- **Persistent Door Activity Log:** Displays live `DOOR:OPEN` / `DOOR:CLOSED` status and stamps every transition with the phone's clock, saved locally via `SharedPreferences`.
- **Built-in Bluetooth Protocol Monitor:** Tap the terminal icon in the top bar to watch raw `TX` / `RX` ASCII lines live during lab testing.

## Getting the Android APK

### Option 1 — Download from GitHub Actions (No SDK Install Needed!)
1. Push your repo to `main` on GitHub.
2. Open the **Actions** tab on GitHub → select **Build SmartHome Android APK** (or click **Run workflow**).
3. When the job finishes, download the **`SmartHome-Android-APK`** artifact, unzip `app-release.apk`, and install it on your Android phone.

### Option 2 — Build Locally (PC with Flutter & Android SDK)
```bash
cd mobile_app

# First time only: copy Gradle wrapper binaries (without overwriting AndroidManifest.xml / MainActivity.kt)
flutter create /tmp/skel --platforms=android
cp /tmp/skel/android/gradlew android/
cp /tmp/skel/android/gradlew.bat android/
cp /tmp/skel/android/gradle/wrapper/gradle-wrapper.jar android/gradle/wrapper/

flutter pub get
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

## Connecting to HC-05 on Your Phone
1. Power on your Tiva C + HC-05 (the HC-05 LED blinks rapidly when ready to pair).
2. On your Android phone: **Settings → Bluetooth → Pair new device → HC-05** (PIN is usually **`1234`** or **`0000`**).
3. Open **SmartHome** → tap **Connect** → stay on the **HC-05 (Classic)** tab → tap **HC-05**.
4. The app automatically sends `STATUS?` and begins displaying live temperature, relays, and door events.

## Firmware Protocol Compatibility

| Direction | Message | Handled By |
| :--- | :--- | :--- |
| App → Board | `LAMP:1` / `LAMP:0` | Lamp toggle card |
| App → Board | `PLUG:1` / `PLUG:0` | Power plug toggle card |
| App → Board | `LIMIT:<int>` | Alert limit `-`/`+` & Set button |
| App → Board | `STATUS?` | Auto-sent on connect + Sync icon |
| Board → App | `TEMP:27.5` | Live temperature hero card |
| Board → App | `DOOR:OPEN` / `DOOR:CLOSED` | Door badge + timestamped log |
| Board → App | `ALARM:1` / `ALARM:0` | Red Temperature Alert banner + haptic |
| Board → App | `ACK:<cmd>` | Confirms state & clears pending indicator |
