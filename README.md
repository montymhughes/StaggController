# StaggController

A native macOS app for the Fellow Stagg EKG Pro kettle. Talks directly to the
kettle's local HTTP CLI endpoint — no cloud, no app, no middleman.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)

## Screenshots

Six tabs — Brew, Sessions, Panel, Settings, Schedule, Console.

## Features

**Brew** — Live temperature with progress arc, heat/hold/off controls, target
temperature with ±1/5° buttons and quick presets (80/85/90/93/95/100°C), hold
duration control, state flags.

**Sessions** — Automatic brew session logging. Starts recording when you heat,
stops when the kettle turns off. Temperature curve with optional PID overlay
(output, error, integral). Export to CSV. Sessions persist between launches.

**Panel** — Virtual circular OLED display mirroring the real kettle screen.
Draggable dial fires `q`/`w` commands, buttons fire `1`/`2`. Shows brew screen,
menu items, and setting screens as you navigate.

**Settings** — Full settings control: units, pre-boil, guide mode, chime,
altitude, clock mode, BLE, clock sync, buzzer test, virtual nav controls.

**Schedule** — Configure the kettle's wake-up schedule: time, target temp,
once or daily repeat.

**Console** — Every firmware command in one place with interactive controls.
Stepper for chime volume, slider for temperature, pickers for on/off settings,
raw command input with timestamped output log.

## Installation

**Option A — Download (easiest)**
1. Download `StaggController-v1.0.0.zip` from [Releases](https://github.com/montymhughes/StaggController/releases)
2. Unzip and move `StaggController.app` to `/Applications`
3. Right-click → Open the first time (to bypass Gatekeeper on unsigned builds)

**Option B — Build from source**

## Setup

1. Clone or download
2. Open `StaggController.xcodeproj` in Xcode 15+
3. Set your development team: Target → Signing & Capabilities → Team
4. If your kettle IP differs from `192.168.1.112`, change it in Settings or
   via the toolbar network button after launch
5. Build and run (⌘R)

## Requirements

- macOS 14.0+
- Xcode 15+
- Fellow Stagg EKG Pro on the same local network
- No sandbox — remove App Sandbox from Signing & Capabilities if network
  connections fail

## How it works

The Fellow Stagg EKG Pro exposes an **unauthenticated HTTP CLI endpoint** on
your local network:

```
http://<kettle-ip>/cli?cmd=<command>
```

This app talks directly to that endpoint. No backend required. See the
companion CLI tool and full command reference at
[stagg-ekg-pro](https://github.com/montymhughes/stagg-ekg-pro) for complete
documentation of the firmware interface.

## Notes

- The kettle menu only opens while in `S_Heat` mode
- Temperature is stored internally in °F — conversion is handled automatically
- Sessions are saved to `~/Library/Containers/.../Documents/stagg-sessions.json`
- The endpoint has no authentication — only accessible on your local network

## Related

- [stagg-ekg-pro](https://github.com/montymhughes/stagg-ekg-pro) — CLI tool
  and complete firmware command reference
- [StaggAssistant](https://github.com/fabiankirchen/staggassistant) — Home
  Assistant integration
