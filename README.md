# SmartHome — TM4C123GH6PM


A Bluetooth-controlled smart home prototype built on the **TI Tiva C Series TM4C123GH6PM LaunchPad** (using **IAR Embedded Workbench 9.0**) with a companion **Flutter Android (BLE)** mobile application for remote appliance control and real-time environmental monitoring.

## Features

- **220 V Lamp Control:** Turn a 220 V lamp on and off from the mobile app via a relay wired in parallel with the manual switch, keeping manual control fully functional.
- **220 V Power Plug Control:** Remotely switch a wall power socket on and off via a relay connected in series with the live line.
- **Door Status Monitoring:** Continuously detects whether the door is open or closed using a magnetic door switch with 30 ms software debouncing.
- **Door Activity Log:** Records every door opening and closing event with a timestamp from the phone's clock and persists the history locally in the app.
- **Live Temperature Monitoring:** Measures room temperature using an LM35 sensor (16-sample averaged ADC0) and refreshes the reading in the app every second.
- **Temperature Alert:** Allows the user to set a custom whole-number temperature limit in the app and triggers an alert banner + haptic feedback whenever room temperature exceeds it.


## Wiring Diagram

<img width="1024" height="467" alt="Wiring Diagram" src="https://github.com/user-attachments/assets/191d1b69-6289-4f29-9948-6f6289662752" />

## Bluetooth Communication Protocol

ASCII text lines terminated with `\n` at **9600 baud**:

| Direction | Message | Meaning |
| :--- | :--- | :--- |
| App → Board | `LAMP:1` / `LAMP:0` | Turn 220 V lamp relay ON or OFF |
| App → Board | `PLUG:1` / `PLUG:0` | Turn 220 V power plug relay ON or OFF |
| App → Board | `LIMIT:<int>` | Set temperature alarm threshold in °C (whole number, default `40`) |
| App → Board | `STATUS?` | Request full state snapshot (`LAMP`, `PLUG`, `DOOR`, `TEMP`, `ALARM`) |
| Board → App | `TEMP:<xx.x>` | Room temperature in °C, transmitted every 1 second |
| Board → App | `DOOR:OPEN` / `DOOR:CLOSED` | Sent once on every debounced door state change |
| Board → App | `ALARM:1` / `ALARM:0` | Sent when temperature rises above the limit (`1`) or returns at/below (`0`) |
| Board → App | `ACK:<command>` | Confirms receipt and execution of a command (e.g., `ACK:LAMP:1`) |

## Project Structure

```text
SmartHome-TM4C123/
├── .github/
│   └── workflows/
│       └── build_mobile_apk.yml      # Automated Flutter test & Android APK CI build
├── docs/
│   └── CSE322-CSE411s Project Description.pdf
├── firmware/                         # TM4C123GH6PM bare-metal C firmware (IAR 9.0)
│   ├── SmartHome.eww                 # IAR Workspace (open this in IAR)
│   ├── SmartHome.ewp                 # IAR Project
│   ├── SmartHome.ewd                 # TI Stellaris ICDI debugger settings
│   ├── SmartHome.icf                 # TM4C123GH6PM Flash/SRAM linker script
│   ├── include/
│   │   ├── bt_uart.h                 # UART1 interrupt-driven ring buffer API
│   │   ├── gpio_io.h                 # Relay control & debounced door switch API
│   │   ├── protocol.h                # ASCII command parser & state snapshot API
│   │   ├── temp_timer.h              # ADC0 LM35 sampling & 1 ms SysTick API
│   │   └── tm4c123gh6pm.h            # TM4C123GH6PM register definitions
│   └── src/
│       ├── main.c                    # Initialization & non-blocking super-loop
│       ├── startup_ewarm.c           # IAR vector table (SysTick & UART1 ISRs)
│       ├── bt_uart.c                 # UART1 driver (PB0/PB1, 9600 baud)
│       ├── gpio_io.c                 # Port A relay & door driver (PA2-PA4)
│       ├── protocol.c                # Protocol state machine & alarm logic
│       └── temp_timer.c              # ADC0 (PE3/AIN0) + 1 ms SysTick driver
├── mobile_app
└── README.md
```


