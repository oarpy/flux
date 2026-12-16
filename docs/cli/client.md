---
sidebar_position: 1
title: Flux client
sidebar_label: Flux client
slug: /cli/client
---

# Flux client

`flux` is the command-line client for the desktop shell.

## Overview

| Command | Purpose |
| --- | --- |
| `msg` | Open, close or toggle panels and switch workspaces. |
| `settings` | Open the settings window, optionally on a given tab. |
| `launch` | Run standalone components such as the setup wizard or the layout editors. |
| `config` | Read and write raw settings. |
| `info` | Print the current state of a setting. |
| `set` | Change a setting. |
| `trigger` | Run a one-off action. |
| `timer`, `stopwatch`, `pomodoro` | Control the timers from the quick actions panel. |
| `ipc` | Send raw IPC calls to the running shell. |
| `kill`, `restart` | Stop or restart the daemon. |
| [Script shortcuts](#script-shortcuts) | Wrappers around the bundled scripts, such as `lock`, `volume` or `reboot`. |

## Options

- `-v, --verbose`: Enable verbose logging output.
- `-V, --version`: Print installed version and exit.
- `-h, --help`: Show usage help and exit.

## Commands

### `msg`

Dispatches layout, workspace, and overlay actions to the shell:

- `flux msg workspace <number>`: Switch to workspace `<number>`.
- `flux msg workspace <number> move`: Move active window to workspace `<number>`.
- `flux msg <number>`: Shorthand to switch to workspace `<number>`.
- `flux msg <number> move`: Shorthand to move active window to workspace `<number>`.
- `flux msg open <target> [subtarget]`: Open a panel or activate a subtab.
- `flux msg toggle <target> [subtarget]`: Toggle panel visibility.
- `flux msg close`: Close any open overlay.
- `flux msg notifications clear`: Clear all notifications.
- `flux msg network airplane`: Toggle airplane mode (WiFi and Bluetooth).
- `flux msg bar autohide`: Toggle bar autohide live.

#### Targets

- `launcher`: Application search and launcher overlay.
- `clipboard` (alias: `clip`): Clipboard history manager.
- `network`: Network manager popup.
  - `network wifi`: Open directly on WiFi tab.
  - `network ethernet`: Open directly on Ethernet tab.
- `volume`: Audio mixer and device picker.
- `settings`: Settings panel or window (same as [`flux settings`](#settings)).
  - `settings keybinds`: Open shortcut cheat sheet tab.
  - `settings appearance`: Open appearance and styling tab.
  - `guide` is a deprecated alias for `settings` and prints a warning.
- `calendar`: Calendar, clock, and schedule panel.
- `music`: Media player controls and track artwork.
- `wallpaper`: Wallpaper picker and live preview.
- `notifications`: Notification history center.
- `system`: System resource monitor and power controls.

### `settings`

Opens the settings as a panel inside the shell, like other popups.

- `flux settings`: Open the settings.
- `flux settings <tab> [subtab]`: Open directly on a tab, for example `flux settings theme`.
- `flux settings toggle [tab]`: Close the settings if they are open, otherwise open them.
- `flux settings close`: Close the settings.

### `launch`

Runs standalone interface components in runner mode:

- `flux launch start [args...]`: Launch first-time setup and onboarding wizard.

### `ipc`

Sends raw IPC calls directly to the running shell:

- `flux ipc call <target> <method> [args...]`: Forward call to target object.
  - `ipc call main handleCommand <cmd> <target> <arg>`: Dispatch generic UI command.
  - `ipc call main forceReload`: Force reload shell components.
  - `ipc call main clearNotifications`: Purge all notification popups and history.
  - `ipc call lock activate`: Trigger lock screen immediately.
  - `ipc call screenshotOverlay toggle [args...]`: Toggle interactive screenshot overlay.
  - `ipc call floating toggle`: Open the quick actions panel on the last used tab, or close it if it is open on any screen. Bind it to a key in your compositor, e.g. Hyprland: `hl.bind(mainMod .. " + SHIFT + A", hl.dsp.exec_cmd("flux ipc call floating toggle"))`.
  - `ipc call floating open` / `close`: Open the panel on the screen under the cursor, or close it on every screen. Opened this way, it stays until closed, Escape is pressed, or the pointer enters and leaves it.

### `kill`

Stops the daemon and terminates all background shell workers (`serpantinum-core screentime track`, `quickshell`, `fluxd`).

### `restart`

Stops the daemon and starts it again.

### `update`

Manages self-updates for script-installed copies of Flux:

- `flux update [--yes] [--no-restart]`: Check for a new release, download changed files, run any administrator system steps if required, and prompt to restart the shell.
- `flux update check [--json]`: Check for available updates without downloading. Exits `0` when up to date, `10` when an update is available, `2` for package-managed installs and git checkouts, and `1` on error.
- `flux update status [--json]`: Show current updater state, installed version, pending target, tier, and log path.
- `flux update rollback [--yes] [--no-restart]`: Switch back to the previous installed version and prompt to restart.

## Settings and state

### `config`

Reads and writes `settings.json`. Keys use dots to reach nested values and changes apply live:

- `flux config get <key> [fallback]`: Print a setting.
- `flux config set <key> <value>`: Set a setting. Values are parsed as JSON and fall back to plain strings.
- `flux config dump`: Print the whole settings file.
- `flux config path`: Print the settings file path.
- `flux config edit`: Open the settings file in `$VISUAL` or `$EDITOR`.

### `info`

Prints the current state of a group as JSON. Add a key to print just that value, for example `flux info dock autohide`. Lists print one item per line:

- `flux info notifications [dnd]`: Do not disturb.
- `flux info idle [key]`: Idle system state: whether idle is active, caffeine and its seconds remaining (`0` when it has no time limit), app and media inhibitors, and each action's timeout and status.
- `flux info dock [enabled|autohide]`: Dock visibility and autohide.
- `flux info sfx [mute]`: Interface sound effects muted.
- `flux info theme [preset|matugen|apps|presets]`: Active preset, wallpaper-derived colors, apps that follow the palette and bundled presets.
- `flux info lang [current|available]`: Active language code and available codes.
- `flux info wallpaper [screen]`: Current wallpaper path.
- `flux info monitors [--json]`: Active outputs, with width, height and refresh rate as JSON.
- `flux info updates [--json]`: Installed version compared with the latest release.

### `set`

Changes a setting. Switches take `on`, `off` or `toggle` and default to `toggle`:

- `flux set notifications dnd [on|off|toggle]`
- `flux set idle caffeine [on|off|toggle]`
- `flux set dock enabled [on|off|toggle]`
- `flux set dock autohide [on|off|toggle]`
- `flux set sfx mute [on|off|toggle]`
- `flux set theme matugen [on|off|toggle]`
- `flux set theme preset <name>`: Apply a bundled preset and turn Matugen off.
- `flux set theme app <id> [on|off|toggle]`: Recolor an app with the shell palette. See [App theming](../configure/AppTheming.md).
- `flux set lang <code>`
- `flux set wallpaper <path|random|next|prev|play|pause|clear> [screen]`: `screen` is a monitor name and defaults to `all`. A path may also take a transition after the screen.

### `trigger`

Runs a one-off action:

- `flux trigger idle <dim|dpms|lock|suspend>`: Run an idle action now.
- `flux trigger notifications clear`: Clear all notifications.
- `flux trigger firstlaunch <trigger|reset>`: Run or reset the first launch setup.
- `flux trigger theme reload`: Reload colors.
- `flux trigger theme generate <image> [mode] [scheme]`: Generate colors from an image.

## Timers

These commands drive the same timer, stopwatch and pomodoro as the quick actions panel and the timer widget. Changes show up in the shell right away and survive restarts.

Durations accept `25` (minutes), `25m`, `1h30m`, `90s`, `05:00` or `1:30:00`, up to 99 hours 59 minutes 59 seconds.

`status` prints the state as JSON. Add a key to print just that value, for example `flux timer status remaining`.

### `timer`

- `flux timer start [duration]`: Start or resume the countdown. With a duration, start a new countdown of that length.
- `flux timer pause`: Pause the countdown.
- `flux timer toggle`: Pause if running, otherwise start.
- `flux timer reset`: Stop and return to the preset length.
- `flux timer set <duration>`: Stop and set a new preset length without starting.
- `flux timer status [running|remaining|remainingMs|preset|presetMs]`

### `stopwatch`

- `flux stopwatch start`: Start or resume.
- `flux stopwatch pause`: Pause.
- `flux stopwatch toggle`: Pause if running, otherwise start.
- `flux stopwatch lap`: Record a lap. Fails if the stopwatch is not running.
- `flux stopwatch reset`: Stop, clear the time and laps.
- `flux stopwatch status [running|elapsed|elapsedMs|laps]`

### `pomodoro`

- `flux pomodoro start`: Start or resume the current phase.
- `flux pomodoro pause`: Pause.
- `flux pomodoro toggle`: Pause if running, otherwise start.
- `flux pomodoro skip`: End the current phase and move to the next one.
- `flux pomodoro set <setting> <value>`: Change a phase length in minutes or the number of sessions before a long break:
  - `work`: 5 to 60
  - `short`: 1 to 15
  - `long`: 5 to 45
  - `sessions`: 1 to 10
- `flux pomodoro status [running|phase|remaining|remainingMs|session|work|short|long|sessions]`: `phase` is `focus`, `short_break` or `long_break`, and `session` counts finished focus sessions.

## Script shortcuts

### `screenshot`

Captures screen images, records video, or decodes QR codes:

- `flux screenshot`: Open interactive selection and recording overlay.
- `flux screenshot --full`: Capture focused monitor immediately.
- `flux screenshot --edit`: Open screenshot in Satty image editor.
- `flux screenshot --record`: Toggle screen video recording (start or stop).
- `flux screenshot --scan-qr`: Scan selected region for QR codes.
- `flux screenshot --color-picker`: Open the screen color picker directly.
- `flux screenshot --geometry <X,Y WxH>`: Set capture crop region.
- `flux screenshot --monitor <name>`: Set target monitor output.
- `flux screenshot --backend <gpu-screen-recorder|wf-recorder>`: Set recording backend.
- `flux screenshot --desk-vol <0.0-1.0>`: Set desktop audio volume multiplier.
- `flux screenshot --desk-mute <true|false>`: Mute desktop audio in recording.
- `flux screenshot --mic-vol <0.0-1.0>`: Set microphone audio volume multiplier.
- `flux screenshot --mic-mute <true|false>`: Mute microphone audio in recording.
- `flux screenshot --mic-dev <name>`: Set microphone input device name.

### `colorpicker`

Opens the screen color picker directly on the focused monitor:

- `flux colorpicker`: Pick a pixel color and copy it to the clipboard.
- `flux colorpicker --monitor <name>`: Open the color picker on a specific monitor output.

### `volume`

Controls audio sink and source levels via WirePlumber:

- `flux volume raise`: Increase output volume by 5%.
- `flux volume lower`: Decrease output volume by 5%.
- `flux volume mute-toggle`: Toggle output mute.
- `flux volume mic-toggle`: Toggle microphone mute.
- `flux volume mic-raise`: Increase microphone volume by 5%.
- `flux volume mic-lower`: Decrease microphone volume by 5%.

### `brightness`

Controls display backlight and external monitor brightness:

- `flux brightness get`: Print current brightness percentage (default).
- `flux brightness set <0-100>`: Set brightness to percentage.
- `flux brightness raise`: Increase brightness by 5%.
- `flux brightness lower`: Decrease brightness by 5%.
- `flux brightness backend`: Print active backend (`backlight`, `ddc`, or `none`).
- `flux brightness watch`: Watch backlight changes with inotify.

### `weather`

Queries weather data and manages forecast cache:

- `flux weather --current-temp`: Print current temperature.
- `flux weather --current-icon`: Print current weather icon glyph.
- `flux weather --current-hex`: Print current weather condition accent hex.
- `flux weather --temp`: Print today forecasted maximum temperature.
- `flux weather --icon`: Print today forecast icon glyph.
- `flux weather --hex`: Print today forecast accent hex.
- `flux weather --json`: Print complete structured forecast JSON.
- `flux weather --getdata`: Force fresh fetch from Open-Meteo API.
- `flux weather --nav next`: Advance 5-day forecast view to next day.
- `flux weather --nav prev`: Move 5-day forecast view to previous day.
- `flux weather --view-listener`: Stream active forecast view index.
- `flux weather --unit <metric|imperial|standard>`: Set temperature unit profile.
- `flux weather --location '<json>'`: Pass custom coordinates JSON.
- `flux weather --verbose` (`-v`): Print verbose debug output.

### `location`

Retrieves and updates geographic coordinates:

- `flux location`: Print cached or retrieved location JSON.
- `flux location --refresh` (`-r`): Force fresh lookup from IP geolocation providers.
- `flux location --verbose` (`-v`): Print debug diagnostics to stderr.

### `location_manual`

Sets geographic coordinates manually:

- `flux location_manual <latitude> <longitude>`: Set coordinates, reverse-geocode city and country, resolve timezone, and save to settings.

### `gamma`

Controls color temperature and the day/night schedule through [serpantinum-gamma](https://github.com/oarpy/serpantinum-gamma), which it starts when needed. Flux stops it on exit, and the compositor then restores normal colors.

- `flux gamma set <temperature> [output] [mode] [latitude] [longitude]`: Set temperature (1000-10000K) manually (`mode=manual`), or use it as the night temperature of the solar schedule (`mode=auto`). Without coordinates, or with `0 0`, the schedule fades to night at 19:00 and to day at 06:30. Without an output, every output is changed.
- `flux gamma reset [output]`: Reset color temperature to 6500K daylight neutral and turn the schedule off.
- `flux gamma status [output]`: Print status (`running` or `stopped`).
- `flux gamma start`: Start serpantinum-gamma if it is not running.
- `flux gamma stop`: Stop serpantinum-gamma.
- `flux gamma --verbose` (`-v`): Print verbose output with current Kelvin, brightness and schedule state.

### `lock`

Activates lock screen:

- `flux lock`: Trigger lock screen interface immediately.

### `redactor`

Opens the desktop widget layout editor in the running shell:

- `flux redactor`: Open the editor.
- `flux redactor <monitor> [widget]`: Open the editor on a monitor, optionally with a widget selected.

### `lock-redactor`

Opens the lock screen layout editor in the running shell:

- `flux lock-redactor`: Close the editor if it is open, otherwise open it.
- `flux lock-redactor open [monitor]`: Open the editor, optionally on a given monitor.
- `flux lock-redactor close`: Close the editor.

### `reload`

Reloads shell:

- `flux reload`: Force reload QuickShell desktop elements without restarting the daemon.

### `exit`

Terminates desktop session:

- `flux exit`: Cleanly terminate graphical session and exit active compositor.

### `suspend`, `hibernate`, `reboot`, `poweroff`

- `flux suspend`: Lock the screen and suspend the system.
- `flux hibernate`: Hibernate the system.
- `flux reboot`: Reboot the system.
- `flux poweroff`: Power off the system.

## Keybinding examples

Panels and workspaces go through `msg`, timers through `timer`, `stopwatch` and `pomodoro`, and everything else through `set`, `trigger` or the script shortcuts:

```
flux msg toggle launcher
flux msg toggle clipboard
flux msg toggle calendar
flux set notifications dnd toggle
flux set wallpaper random
flux set idle caffeine toggle
flux trigger notifications clear
flux timer start 25m
flux pomodoro toggle
flux volume raise
flux screenshot --full
```
