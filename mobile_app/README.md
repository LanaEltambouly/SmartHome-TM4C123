# SmartHome Mobile App (Flutter • Bluetooth LE)

Simple, smooth Android BLE controller for the **TM4C123GH6PM SmartHome** firmware (CSE322).

## Features
- **Simple One-Tap BLE Connect (`HC-05 LE` / `HM-10` / `BT05` / `NUS`):**
  - Shows **named BLE devices only** (hides all unnamed beacons) with `HC-05` pinned at the top.
  - Connects using `mtu: null` (avoids the 1–2 second MTU-512 disconnect bug on BLE 4.0/4.2 modules) with automatic GATT-133 retry.
  - Auto-discovers `FFE0/FFE1`, `FFE0/FFE1+FFE2`, `FFF0`, Nordic UART (`NUS`), Microchip UART, or any custom BLE UART service.
  - Reassembles fragmented 20-byte BLE packets strictly on `\n`.
- **220 V Lamp & Power Plug Controls:** Sends `LAMP:1|0` and `PLUG:1|0`, confirms via `ACK:...`, and auto-syncs via `STATUS?`.
- **Live Room Temperature & Alert:** Updates `TEMP:xx.x` every second, lets you set any whole-number limit (`LIMIT:<int>`), and triggers a red alert banner + haptic feedback on `ALARM:1` / `ALARM:0`.
- **Persistent Door Activity Log:** Shows live `DOOR:OPEN` / `DOOR:CLOSED` status and stamps every transition with the phone's clock (`SharedPreferences`).
- **Built-in Protocol Monitor (`>_`):** Displays live `TX`, `RX`, and exact BLE GATT diagnostic codes/reasons.

## Download Ready-to-Install APK (GitHub Actions)
1. Push to `main` on GitHub (automatically runs `flutter analyze`, `flutter test`, and `flutter build apk --release`).
2. Open **Actions → Build SmartHome Android APK → latest green run → Artifacts → `SmartHome-Android-APK`**.
3. Unzip `app-release.apk` and install on your Android phone.
4. Make sure *Serial Bluetooth Terminal* is closed, open **SmartHome**, tap **Connect**, and tap **`HC-05`**.
