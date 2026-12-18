---
name: flux-shell
description: Use when the user asks to change, check or fix anything on a desktop running the Flux Wayland shell (fluxsh, fluxd, Quickshell) - bar, dock, panels, wallpaper, colors and themes, app theming, keyboard shortcuts, notifications, idle and lock screen, timers, updates - or their Hyprland, Niri, Sway, Mango or Umbriel config under Flux, or files in ~/.config/flux.
---

# Flux shell

Flux is a desktop shell (bar, dock, launcher, panels, lock screen) that runs on top of a Wayland compositor. Two things decide where a change goes:

1. **Shell settings** live in `~/.config/flux/settings.json` and apply live. Change them with `fluxsh`, never by restarting anything.
2. **Compositor settings** (monitors, input, keyboard layout, window rules, autostart) belong to the compositor. Flux ships those configs, and a **Reinstall** resets every file it ships. The user's own changes go in the files Flux never replaces.

## Where a change goes

Read the current value first (`fluxsh config get`, `fluxsh info`, the file): the request may already be done, or need a second setting.

| The user wants | Do this |
| --- | --- |
| Any shell option (bar, dock, launcher, OSD, notifications, idle…) | `fluxsh config set <dotted.key> <value>`. Keys and values: [reference/settings.md](reference/settings.md) |
| Dock, DND, caffeine, sound effects on/off | `fluxsh set dock enabled on`, `fluxsh set dock autohide on` (does nothing while `dock.enabled` is off), `fluxsh set notifications dnd toggle`, `fluxsh set idle caffeine on`, `fluxsh set sfx mute on` |
| A keyboard shortcut | `fluxsh keybinds add --key Super+T --command "kitty -e btop" --label "btop"`, or `--action <id>` for a Flux action. `fluxsh keybinds list` prints JSON: every bind in use, the user's binds with their ids, and the actions |
| A shortcut on a key Flux already uses | Same command with `--replace` |
| Window rules, apps at login, other compositor settings of their own | The compositor's user file (table below) |
| Monitors, scale, refresh rate | Hyprland: **Settings → Display** (`fluxsh settings display`), which rewrites the `-- >>> flux display` block of `monitors.lua`: never edit inside that block. Other compositors: the monitor file (table below) |
| Keyboard layout, touchpad, mouse | The compositor's input file (table below) |
| Wallpaper | `fluxsh set wallpaper <path\|random\|next\|prev> [screen]` |
| Colors from the wallpaper / a preset | `fluxsh set theme matugen on`, `fluxsh set theme preset <name>` (`fluxsh info theme presets` lists them) |
| Another app in the shell's colors | `fluxsh set theme app <id> on` (`fluxsh info theme apps` lists ids). Flux writes a theme file and one marked include line, never the rest of the app's config |
| Language | `fluxsh set lang <code>` |
| Open a panel | `fluxsh msg toggle <launcher\|clipboard\|network\|volume\|settings\|calendar\|music\|wallpaper\|notifications\|system>` |

Never hand-edit the generated `user-keybinds.*` file: it is rewritten from `~/.config/flux/keybinds.json` by `fluxsh keybinds`.

## Compositor files

Find the compositor with `echo $XDG_CURRENT_DESKTOP` or the running process. Paths are under `~/.config/`.

| Compositor | User file (kept on Reinstall) | Monitors | Input | Flux's own (reset on Reinstall) |
| --- | --- | --- | --- | --- |
| Hyprland | `hypr/config/user.lua` | `hypr/config/monitors.lua` | `hypr/config/settings.lua` | `keybinds.lua`, `rules.lua`, `autostart.lua`… |
| Niri | `niri/config/user.kdl` | `niri/config/output.kdl` | `niri/config/input.kdl` | `keybinds.kdl`, `autostart.kdl`… |
| Sway | `sway/configDir/user` | `sway/configDir/output` | `sway/configDir/input` | the rest of `configDir/` |
| Mango | `mango/config/user.conf` | `monitor_rule` in the user file | `mango/config/input.conf` | the rest of `config/` |
| Umbriel | `umbriel/config/user.toml` | outputs in the user file | `umbriel/config/input.toml` | the rest of `config/` |

Read the file before editing: it shows the syntax in use (Hyprland's config is Lua: `hl.window_rule{...}`, `hl.on("hyprland.start", ...)`). Monitor and input files are Flux's too, so mention that a Reinstall resets them.

## Reading state

- `fluxsh config get <key>`, `fluxsh config dump`, `fluxsh config path`
- `fluxsh info <notifications|idle|dock|sfx|theme|lang> [key]`, `fluxsh info wallpaper`, `fluxsh info monitors --json`
- `fluxsh -V` for the version, `fluxd status` for the daemon (exit 0 when running)
- `fluxsh <command>` with no further arguments prints its usage

## Fixing problems

| Symptom | Try |
| --- | --- |
| A panel looks stuck or stale | `fluxsh reload` (reloads the UI, keeps the daemon) |
| The shell is gone or frozen | `fluxsh restart` |
| Need a log | Ask the user to run `fluxd stop` then `fluxd start` in a terminal and share the output |
| Broke after an update | `fluxsh update status`; `fluxsh update rollback` goes back one version. Update log: `~/.local/state/flux/update/update.log` |
| GTK/Qt apps ignore the theme | `fluxsh set theme app gtk on` / `qt on`; Qt also needs `QT_QPA_PLATFORMTHEME=qt6ct` |

Ask before `fluxsh restart`, `fluxsh update`, `fluxsh exit`, `fluxsh kill` or power commands: they interrupt the user's session.

## Do not

- Edit files in `~/.local/share/flux/`: it is the installed program, replaced by every update.
- Restart the compositor or the shell to apply a `fluxsh config set`: it is already live.
- Suggest the installer's **Reinstall** to fix a setting: it resets all compositor configs.

## Full documentation

https://flux.oarpy.com: `/cli/client` (every `fluxsh` command), `/configure` (settings), `/configure/keybindings`, `/configure/app-theming`, `/configure/compositors/<name>`, `/faq`.
