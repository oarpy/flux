---
sidebar_position: 1
title: Flux client
sidebar_label: Flux client
slug: /cli/client
---

# Flux client

`fluxsh` is the command-line client for the desktop shell.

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

- `fluxsh msg workspace <number>`: Switch to workspace `<number>`.
- `fluxsh msg workspace <number> move`: Move active window to workspace `<number>`.
- `fluxsh msg <number>`: Shorthand to switch to workspace `<number>`.
- `fluxsh msg <number> move`: Shorthand to move active window to workspace `<number>`.
- `fluxsh msg open <target> [subtarget]`: Open a panel or activate a subtab.
- `fluxsh msg toggle <target> [subtarget]`: Toggle panel visibility.
- `fluxsh msg close`: Close any open overlay.
- `fluxsh msg notifications clear`: Clear all notifications.
- `fluxsh msg network airplane`: Toggle airplane mode (WiFi and Bluetooth).
- `fluxsh msg bar autohide`: Toggle bar autohide live.

#### Targets

- `launcher`: Application search and launcher overlay.
  - `launcher packages`: Open it on the Packages tab (also `apps`, `files`, `emojis`, `windows`). The launcher still reopens on the tab you used last.
- `clipboard` (alias: `clip`): Clipboard history manager.
- `network`: Network manager popup.
  - `network wifi`: Open directly on WiFi tab.
  - `network ethernet`: Open directly on Ethernet tab.
- `volume`: Audio mixer and device picker.
- `settings`: Settings panel or window (same as [`fluxsh settings`](#settings)).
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

- `fluxsh settings`: Open the settings.
- `fluxsh settings <tab> [subtab]`: Open directly on a tab, for example `fluxsh settings theme`.
- `fluxsh settings toggle [tab]`: Close the settings if they are open, otherwise open them.
- `fluxsh settings close`: Close the settings.

### `launch`

Runs standalone interface components in runner mode:

- `fluxsh launch start [args...]`: Launch first-time setup and onboarding wizard.

### `ipc`

Sends raw IPC calls directly to the running shell:

- `fluxsh ipc call <target> <method> [args...]`: Forward call to target object.
  - `ipc call main handleCommand <cmd> <target> <arg>`: Dispatch generic UI command.
  - `ipc call main forceReload`: Force reload shell components.
  - `ipc call main clearNotifications`: Purge all notification popups and history.
  - `ipc call lock activate`: Trigger lock screen immediately.
  - `ipc call screenshotOverlay toggle [args...]`: Toggle interactive screenshot overlay.
  - `ipc call floating toggle`: Open the quick actions panel on the last used tab, or close it if it is open on any screen. Bind it to a key in your compositor, e.g. Hyprland: `hl.bind(mainMod .. " + SHIFT + A", hl.dsp.exec_cmd("fluxsh ipc call floating toggle"))`.
  - `ipc call floating open` / `close`: Open the panel on the screen under the cursor, or close it on every screen. Opened this way, it stays until closed, Escape is pressed, or the pointer enters and leaves it.

### `kill`

Stops the daemon and terminates all background shell workers (`flux-core screentime track`, `quickshell`, `fluxd`).

### `restart`

Stops the daemon and starts it again.

### `update`

Manages self-updates for script-installed copies of Flux:

- `fluxsh update [--yes] [--no-restart]`: Check for a new release, download changed files, run any administrator system steps if required, and prompt to restart the shell.
- `fluxsh update check [--json]`: Check for available updates without downloading. Exits `0` when up to date, `10` when an update is available, `2` for package-managed installs and git checkouts, and `1` on error.
- `fluxsh update status [--json]`: Show current updater state, installed version, pending target, tier, and log path.
- `fluxsh update rollback [--yes] [--no-restart]`: Switch back to the previous installed version and prompt to restart.

## Settings and state

### `config`

Reads and writes `settings.json`. Keys use dots to reach nested values and changes apply live:

- `fluxsh config get <key> [fallback]`: Print a setting.
- `fluxsh config set <key> <value>`: Set a setting. Values are parsed as JSON and fall back to plain strings.
- `fluxsh config dump`: Print the whole settings file.
- `fluxsh config path`: Print the settings file path.
- `fluxsh config edit`: Open the settings file in `$VISUAL` or `$EDITOR`.

### `info`

Prints the current state of a group as JSON. Add a key to print just that value, for example `fluxsh info dock autohide`. Lists print one item per line:

- `fluxsh info notifications [dnd]`: Do not disturb.
- `fluxsh info idle [key]`: Idle system state: whether idle is active, caffeine and its seconds remaining (`0` when it has no time limit), app and media inhibitors, and each action's timeout and status.
- `fluxsh info dock [enabled|autohide]`: Dock visibility and autohide.
- `fluxsh info sfx [mute]`: Interface sound effects muted.
- `fluxsh info theme [preset|matugen|apps|presets]`: Active preset, wallpaper-derived colors, apps that follow the palette and bundled presets.
- `fluxsh info lang [current|available]`: Active language code and available codes.
- `fluxsh info wallpaper [screen]`: Current wallpaper path.
- `fluxsh info monitors [--json]`: Active outputs, with width, height and refresh rate as JSON.
- `fluxsh info updates [--json]`: Installed version compared with the latest release.

### `set`

Changes a setting. Switches take `on`, `off` or `toggle` and default to `toggle`:

- `fluxsh set notifications dnd [on|off|toggle]`
- `fluxsh set idle caffeine [on|off|toggle]`
- `fluxsh set dock enabled [on|off|toggle]`
- `fluxsh set dock autohide [on|off|toggle]`
- `fluxsh set sfx mute [on|off|toggle]`
- `fluxsh set theme matugen [on|off|toggle]`
- `fluxsh set theme preset <name>`: Apply a bundled preset and turn Matugen off.
- `fluxsh set theme app <id> [on|off|toggle]`: Recolor an app with the shell palette. See [App theming](../configure/AppTheming.md).
- `fluxsh set theme live <id> [on|off|status]`: Recolor an app while it runs. Only Zen Browser supports it, and turning it on needs `sudo`. See [Live colors in Zen Browser](../configure/AppTheming.md#live-colors-in-zen-browser).
- `fluxsh set lang <code>`
- `fluxsh set wallpaper <path|random|next|prev|play|pause|clear> [screen]`: `screen` is a monitor name and defaults to `all`. A path may also take a transition after the screen.

### `trigger`

Runs a one-off action:

- `fluxsh trigger idle <dim|dpms|lock|suspend>`: Run an idle action now.
- `fluxsh trigger notifications clear`: Clear all notifications.
- `fluxsh trigger firstlaunch <trigger|reset>`: Run or reset the first launch setup.
- `fluxsh trigger theme reload`: Reload colors.
- `fluxsh trigger theme generate <image> [mode] [scheme]`: Generate colors from an image.

## Timers

These commands drive the same timer, stopwatch and pomodoro as the quick actions panel and the timer widget. Changes show up in the shell right away and survive restarts.

Durations accept `25` (minutes), `25m`, `1h30m`, `90s`, `05:00` or `1:30:00`, up to 99 hours 59 minutes 59 seconds.

`status` prints the state as JSON. Add a key to print just that value, for example `fluxsh timer status remaining`.

### `timer`

- `fluxsh timer start [duration]`: Start or resume the countdown. With a duration, start a new countdown of that length.
- `fluxsh timer pause`: Pause the countdown.
- `fluxsh timer toggle`: Pause if running, otherwise start.
- `fluxsh timer reset`: Stop and return to the preset length.
- `fluxsh timer set <duration>`: Stop and set a new preset length without starting.
- `fluxsh timer status [running|remaining|remainingMs|preset|presetMs]`

### `stopwatch`

- `fluxsh stopwatch start`: Start or resume.
- `fluxsh stopwatch pause`: Pause.
- `fluxsh stopwatch toggle`: Pause if running, otherwise start.
- `fluxsh stopwatch lap`: Record a lap. Fails if the stopwatch is not running.
- `fluxsh stopwatch reset`: Stop, clear the time and laps.
- `fluxsh stopwatch status [running|elapsed|elapsedMs|laps]`

### `pomodoro`

- `fluxsh pomodoro start`: Start or resume the current phase.
- `fluxsh pomodoro pause`: Pause.
- `fluxsh pomodoro toggle`: Pause if running, otherwise start.
- `fluxsh pomodoro skip`: End the current phase and move to the next one.
- `fluxsh pomodoro set <setting> <value>`: Change a phase length in minutes or the number of sessions before a long break:
  - `work`: 5 to 60
  - `short`: 1 to 15
  - `long`: 5 to 45
  - `sessions`: 1 to 10
- `fluxsh pomodoro status [running|phase|remaining|remainingMs|session|work|short|long|sessions]`: `phase` is `focus`, `short_break` or `long_break`, and `session` counts finished focus sessions.

## Script shortcuts

### `screenshot`

Captures screen images, records video, or decodes QR codes:

- `fluxsh screenshot`: Open interactive selection and recording overlay.
- `fluxsh screenshot --full`: Capture focused monitor immediately.
- `fluxsh screenshot --edit`: Open screenshot in Satty image editor.
- `fluxsh screenshot --record`: Toggle screen video recording (start or stop).
- `fluxsh screenshot --scan-qr`: Scan selected region for QR codes.
- `fluxsh screenshot --color-picker`: Open the screen color picker directly.
- `fluxsh screenshot --geometry <X,Y WxH>`: Set capture crop region.
- `fluxsh screenshot --monitor <name>`: Set target monitor output.
- `fluxsh screenshot --backend <gpu-screen-recorder|wf-recorder>`: Set recording backend.
- `fluxsh screenshot --desk-vol <0.0-1.0>`: Set desktop audio volume multiplier.
- `fluxsh screenshot --desk-mute <true|false>`: Mute desktop audio in recording.
- `fluxsh screenshot --mic-vol <0.0-1.0>`: Set microphone audio volume multiplier.
- `fluxsh screenshot --mic-mute <true|false>`: Mute microphone audio in recording.
- `fluxsh screenshot --mic-dev <name>`: Set microphone input device name.

### `colorpicker`

Opens the screen color picker directly on the focused monitor:

- `fluxsh colorpicker`: Pick a pixel color and copy it to the clipboard.
- `fluxsh colorpicker --monitor <name>`: Open the color picker on a specific monitor output.

### `browser`

- `fluxsh browser [url...]`: Open the default web browser (`xdg-settings get default-web-browser`), with any URLs given.

### `volume`

Controls audio sink and source levels via WirePlumber:

- `fluxsh volume raise`: Increase output volume by 5%.
- `fluxsh volume lower`: Decrease output volume by 5%.
- `fluxsh volume mute-toggle`: Toggle output mute.
- `fluxsh volume mic-toggle`: Toggle microphone mute.
- `fluxsh volume mic-raise`: Increase microphone volume by 5%.
- `fluxsh volume mic-lower`: Decrease microphone volume by 5%.

### `brightness`

Controls display backlight and external monitor brightness:

- `fluxsh brightness get`: Print current brightness percentage (default).
- `fluxsh brightness set <0-100>`: Set brightness to percentage.
- `fluxsh brightness raise`: Increase brightness by 5%.
- `fluxsh brightness lower`: Decrease brightness by 5%.
- `fluxsh brightness backend`: Print active backend (`backlight`, `ddc`, or `none`).
- `fluxsh brightness watch`: Watch backlight changes with inotify.

### `weather`

Queries weather data and manages forecast cache:

- `fluxsh weather --current-temp`: Print current temperature.
- `fluxsh weather --current-icon`: Print current weather icon glyph.
- `fluxsh weather --current-hex`: Print current weather condition accent hex.
- `fluxsh weather --temp`: Print today forecasted maximum temperature.
- `fluxsh weather --icon`: Print today forecast icon glyph.
- `fluxsh weather --hex`: Print today forecast accent hex.
- `fluxsh weather --json`: Print complete structured forecast JSON.
- `fluxsh weather --getdata`: Force fresh fetch from Open-Meteo API.
- `fluxsh weather --nav next`: Advance 5-day forecast view to next day.
- `fluxsh weather --nav prev`: Move 5-day forecast view to previous day.
- `fluxsh weather --view-listener`: Stream active forecast view index.
- `fluxsh weather --unit <metric|imperial|standard>`: Set temperature unit profile.
- `fluxsh weather --location '<json>'`: Pass custom coordinates JSON.
- `fluxsh weather --verbose` (`-v`): Print verbose debug output.

### `location`

Retrieves and updates geographic coordinates:

- `fluxsh location`: Print cached or retrieved location JSON.
- `fluxsh location --refresh` (`-r`): Force fresh lookup from IP geolocation providers.
- `fluxsh location --verbose` (`-v`): Print debug diagnostics to stderr.

### `location_manual`

Sets geographic coordinates manually:

- `fluxsh location_manual <latitude> <longitude>`: Set coordinates, reverse-geocode city and country, resolve timezone, and save to settings.

### `gamma`

Controls color temperature and the day/night schedule through [flux-gamma](https://github.com/oarpy/flux-gamma), which it starts when needed. Flux stops it on exit, and the compositor then restores normal colors.

- `fluxsh gamma set <temperature> [output] [mode] [latitude] [longitude]`: Set temperature (1000-10000K) manually (`mode=manual`), or use it as the night temperature of the solar schedule (`mode=auto`). Without coordinates, or with `0 0`, the schedule fades to night at 19:00 and to day at 06:30. Without an output, every output is changed.
- `fluxsh gamma reset [output]`: Reset color temperature to 6500K daylight neutral and turn the schedule off.
- `fluxsh gamma status [output]`: Print status (`running` or `stopped`).
- `fluxsh gamma start`: Start flux-gamma if it is not running.
- `fluxsh gamma stop`: Stop flux-gamma.
- `fluxsh gamma --verbose` (`-v`): Print verbose output with current Kelvin, brightness and schedule state.

### `lock`

Activates lock screen:

- `fluxsh lock`: Trigger lock screen interface immediately.

### `redactor`

Opens the desktop widget layout editor in the running shell:

- `fluxsh redactor`: Open the editor.
- `fluxsh redactor <monitor> [widget]`: Open the editor on a monitor, optionally with a widget selected.

### `lock-redactor`

Opens the lock screen layout editor in the running shell:

- `fluxsh lock-redactor`: Close the editor if it is open, otherwise open it.
- `fluxsh lock-redactor open [monitor]`: Open the editor, optionally on a given monitor.
- `fluxsh lock-redactor close`: Close the editor.

### `reload`

Reloads shell:

- `fluxsh reload`: Force reload QuickShell desktop elements without restarting the daemon.

### `exit`

Terminates desktop session:

- `fluxsh exit`: Cleanly terminate graphical session and exit active compositor.

### `suspend`, `hibernate`, `reboot`, `poweroff`

- `fluxsh suspend`: Lock the screen and suspend the system.
- `fluxsh hibernate`: Hibernate the system.
- `fluxsh reboot`: Reboot the system.
- `fluxsh poweroff`: Power off the system.

## Keybinding examples

Panels and workspaces go through `msg`, timers through `timer`, `stopwatch` and `pomodoro`, and everything else through `set`, `trigger` or the script shortcuts:

```
fluxsh msg toggle launcher
fluxsh msg toggle clipboard
fluxsh msg toggle calendar
fluxsh msg toggle todo
fluxsh set notifications dnd toggle
fluxsh set wallpaper random
fluxsh set idle caffeine toggle
fluxsh trigger notifications clear
fluxsh timer start 25m
fluxsh pomodoro toggle
fluxsh volume raise
fluxsh screenshot --full
```
