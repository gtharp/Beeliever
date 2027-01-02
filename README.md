# Beeliever for Mac

A native macOS menu bar app for your ecobee thermostat, powered by [beestat](https://beestat.io).

> [!IMPORTANT]
> **Before you download, you need all of these:**
> - A Mac with **Apple silicon** (M1 or later). Intel Macs are not supported.
> - **macOS 14 Sonoma** or later.
> - An **ecobee** thermostat connected to an ecobee account.
> - A **beestat account** linked to that ecobee account, and a beestat API key.
>
> Beeliever gets all its data through beestat. It does not connect to ecobee directly.

<p align="center">
  <img src="docs/today.png" alt="Current temperature, cooling status and today's runtime" width="360">
  <img src="docs/rooms.png" alt="Room sensors and insights" width="360">
</p>
<p align="center">
  <img src="docs/matrix.png" alt="The Matrix // Raw theme: green and amber terminal-style status, runtime and 24-hour chart" width="360">
</p>

*Screenshots show parts of the dashboard with demo data.*

## Features

- **Menu bar:** indoor temperature. While the system runs, it turns into a colored pill (blue = cooling, orange = heating, red = aux, teal = fan).
- **Click for the dashboard:**
  - Animated status orb with how long the current cycle has run
  - Activity rings for today's cooling, heating and fan runtime, compared with this time yesterday
  - 24-hour chart of indoor, outdoor and setpoint temperatures, with shaded run periods (hover for details)
  - 7-day and 30-day runtime bars, plus a runtime-vs-outdoor-temperature scatter with a trend line
  - Room sensor tiles with 24-hour sparklines, occupancy, and warmest/coolest room
  - Insights: cycle count, longest cycle, estimated energy cost, weather sensitivity, filter life
  - **Themes:** switch between the default Ecobee look and **Matrix // Raw** (borderless jet-black terminal UI in phosphor green & CRT amber) right from the header or Settings
  - **Light (Eco) mode:** runs in **Full** mode by default, with an optional **Light (Eco)** mode in Settings for minimal 24/7 resource use (pauses animations, slows background polling to at least 10 minutes, and loads charts & room histories only when you open the menu bar panel). Polling also pauses automatically while your display is asleep.
  - **Resizable:** drag the right edge, bottom edge or bottom-right corner. Room tiles reflow as it widens, and the size is remembered. Double-click the corner to reset it.

Beeliever only displays information. It can't change your thermostat's settings.

## Install

1. Download the zip from the [latest release](https://github.com/gtharp/Beeliever/releases/latest) and unzip it.
2. Drag **Beeliever** to your Applications folder and open it. It appears in the menu bar, not the Dock.
3. Sign in at https://app.beestat.io with your ecobee account, then go to **Settings → API Key → Create API Key**.
4. Click the thermometer in the menu bar and paste your key.

No key yet? Click **Try it with demo data** on the welcome screen.

## Updates

Once a week, Beeliever asks GitHub whether there's a newer version and shows a notice if there is. Nothing is downloaded or installed until you click **Update**. You can also check by hand, or turn the weekly check off, in **Settings → Updates**.

**Update** downloads the new version, checks that it is signed by the same developer, replaces the app and restarts it. Your API key and settings are kept.

Versions before 1.4 can't update themselves. Download the new zip once, quit Beeliever, then drag the new version into Applications and click **Replace**.

## Privacy

- Your API key is stored in your Mac's keychain. Treat it like a password.
- The app sends your key and thermostat requests only to the beestat server set in Settings (`app.beestat.io` by default).
- The weekly update check asks GitHub for the latest version number. It sends no key or thermostat data.
- There is no analytics or tracking in the app. beestat's and ecobee's own privacy policies apply to their services.

## Notices

- **Unofficial.** Beeliever is an independent project. It is not affiliated with, endorsed by or supported by ecobee or beestat. Their names and trademarks belong to their owners.
- **Depends on other services.** If beestat or ecobee is down or changes its API, the app may stop working. Please don't send Beeliever problems to beestat; [open an issue here](https://github.com/gtharp/Beeliever/issues).
- **Be kind to beestat's server.** The app refreshes every 5 minutes by default. If you find beestat useful, consider [supporting it](https://www.patreon.com/beestat).
- **Estimates only.** Energy costs are estimates based on the rates and equipment sizes you enter. Live status and charts can lag, so don't rely on the app for safety or freeze alerts.
- **No warranty.** The software is provided as is, under the terms of the [GPL-3.0 license](LICENSE).

## Settings (gear icon)

- **Connection:** API key (stored in your keychain), server URL, resource mode (**Full** default or **Light (Eco)**), refresh interval, demo mode, open at login
- **Display:** theme (Ecobee or Matrix // Raw), °F or °C, pill or monochrome menu bar, optional runtime and outdoor temperature in the menu bar
- **Energy cost:** electricity $/kWh and AC kW draw; heat source (detected from the thermostat, or set by hand). A gas furnace is priced from its BTU input, $/ccf and blower kW; electric heat from its kW draw.
- **Updates:** installed version, check for updates, weekly check on or off

## Using a self-hosted beestat

Point **Settings → Connection → Server** at your own beestat install (for example `http://spare-mac.local/api/`).
The app speaks the same API either way.

## Build from source

```bash
./scripts/build_app.sh            # builds build/Beeliever.app
./scripts/build_app.sh --install  # also copies it to /Applications
```

`scripts/release.sh` makes the signed, notarized zip for releases. It needs a Developer ID certificate; the setup steps are at the top of the script.

## Development notes

- Pure Swift 6 Package, zero third-party dependencies, macOS 14+. No Xcode project is needed: `swift build`, or open `Package.swift` in Xcode.
- With only the Command Line Tools installed, build against the macOS 26 SDK
  (`build_app.sh` handles this). The macOS 27 SDK's SwiftUI `@State` macro needs a plugin that ships with Xcode.
- `swift test` runs the tests (needs Xcode). They use a fake beestat server and in-memory settings, so they
  never touch your API key, preferences or the network.
- `Beeliever --demo --snapshot out.png` renders the dashboard to PNG files (dark, light, menu bar) and quits.
  `--settings-snapshot out.png` renders each Settings tab in a real window.
- The API is a POST of JSON to `https://app.beestat.io/api/`:
  `{api_key, resource, method, arguments: "<json>"}` or `{api_key, batch: "[...]"}`.
  The relevant backend code is in the `api/` folder of [beestat/app](https://github.com/beestat/app) (thermostat, sensor, runtime_thermostat,
  runtime_sensor, runtime_thermostat_summary).
- Data is in °F, and runtimes are seconds per 5-minute interval. ecobee reports history in chunks,
  so the charts can lag live status by 5–15 minutes.

## License

[GPL-3.0](LICENSE), the same as beestat.
