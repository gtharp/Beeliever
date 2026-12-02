# Beeliever for Mac

A native SwiftUI menu bar app for your ecobee, powered by [beestat](https://beestat.io)'s API.

- **Menu bar:** indoor temperature. While the system runs, it turns into a colored pill (blue = cooling, orange = heating, red = aux, teal = fan).
- **Click for the dashboard:**
  - Animated status orb with how long the current cycle has run
  - Activity rings for today's cooling, heating and fan runtime, compared with this time yesterday
  - 24-hour chart of indoor, outdoor and setpoint temperatures, with shaded run periods (hover for details)
  - 7-day and 30-day runtime bars, plus a runtime-vs-outdoor-temperature scatter with a trend line
  - Room sensor tiles with 24-hour sparklines, occupancy, and warmest/coolest room
  - Insights: cycle count, longest cycle, estimated energy cost, weather sensitivity, filter life

## Setup

1. Sign in at https://app.beestat.io, then go to **Settings → API Key → Create API Key**.
2. Build and launch:
   ```bash
   ./scripts/build_app.sh            # builds build/Beeliever.app
   ./scripts/build_app.sh --install  # also copies it to /Applications
   open build/Beeliever.app
   ```
3. Click the thermometer in the menu bar and paste your key.

No key yet? Click **Try it with demo data** on the welcome screen.

## Settings (gear icon)

- **Connection:** API key (stored in your keychain), server URL, refresh interval, demo mode, open at login
- **Display:** °F or °C, pill or monochrome menu bar, optional runtime and outdoor temperature in the menu bar
- **Energy cost:** electricity $/kWh and AC kW draw; heat source (detected from the thermostat, or set by hand). A gas furnace is priced from its BTU input, $/ccf and blower kW; electric heat from its kW draw.

## Self-hosting later (option 2)

Point **Settings → Connection → Server** at your own beestat install (for example `http://spare-mac.local/api/`).
The app speaks the same API either way.

## Development notes

- Swift Package, macOS 14+. No Xcode project is needed: `swift build`, or open `Package.swift` in Xcode.
- With only the Command Line Tools installed, build against the macOS 26 SDK
  (`build_app.sh` handles this). The macOS 27 SDK's SwiftUI `@State` macro needs a plugin that ships with Xcode.
- `Beeliever --demo --snapshot out.png` renders the dashboard to PNG files (dark, light, menu bar) and quits.
  `--settings-snapshot out.png` renders each Settings tab in a real window.
- The API is a POST of JSON to `https://app.beestat.io/api/`:
  `{api_key, resource, method, arguments: "<json>"}` or `{api_key, batch: "[...]"}`.
  The relevant backend code is in `../app-master/api/` (thermostat, sensor, runtime_thermostat,
  runtime_sensor, runtime_thermostat_summary).
- Data is in °F, and runtimes are seconds per 5-minute interval. ecobee reports history in chunks,
  so the charts can lag live status by 5–15 minutes.

License: GPL-3.0, the same as beestat.
