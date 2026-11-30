# SmartHome — TM4C123GH6PM

**CSE322: Introduction to Embedded Systems (Fall 2026)** — Faculty of Engineering, Ain Shams University.

A Bluetooth-controlled smart home prototype built on the **TI Tiva C Series TM4C123GH6PM LaunchPad** (using **IAR Embedded Workbench**) with a companion mobile application for remote appliance control and real-time environmental monitoring.

## Features

- **220 V Lamp Control:** Turn a 220 V lamp on and off from the mobile app via a relay wired in parallel with the manual switch, keeping manual control fully functional.
- **220 V Power Plug Control:** Remotely switch a wall power socket on and off via a relay connected in series with the live line.
- **Door Status Monitoring:** Continuously detects whether the door is open or closed using a magnetic door switch.
- **Door Activity Log:** Records every door opening and closing event with a timestamp from the phone and displays the history in the app.
- **Live Temperature Monitoring:** Measures room temperature using an LM35 sensor and refreshes the reading in the app every second.
- **Temperature Alert:** Allows the user to set a custom temperature limit in the app and triggers an alert whenever the room temperature exceeds it.

## Wiring Diagram

<img width="1024" height="467" alt="image" src="https://github.com/user-attachments/assets/191d1b69-6289-4f29-9948-6f6289662752" />


## Project Structure

*(To be populated as firmware, mobile app, and documentation are developed.)*

```text
SmartHome-TM4C123/
├── firmware/        
├── mobile_app/      
├── docs/            # flowcharts, prototype photos, and final report
└── README.md
```
