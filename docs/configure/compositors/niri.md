---
sidebar_position: 2
title: Niri
sidebar_label: Niri
slug: /configure/compositors/niri
---

# Niri

Configuration is stored in `~/.config/niri`. The main file is `config.kdl`, which includes files from the `config/` directory:

- `env.kdl` - environment variables
- `input.kdl` - keyboard layout, touchpad, and mouse settings
- `output.kdl` - display and resolution setup
- `layout.kdl` - gaps, column width, and border settings
- `autostart.kdl` - startup processes
- `keybinds.kdl` - keybindings for compositor actions and shell controls
- `user.kdl` - your own settings, loaded last (see below)

## Autostart

The shell daemon is launched from `config/autostart.kdl`:

```kdl
spawn-at-startup "fluxd" "start"
```

`fluxd start` also starts the [audio engine](/audio). The shell keeps the clipboard history through [flux-core](/core#clipboard), so no `wl-paste` or cliphist watcher is needed. When you update, the two cliphist lines older versions put here are removed once, with a `.pre-clipboard.bak` copy of the file kept next to it.

## Keybindings

Shell overlays and controls are bound in `config/keybinds.kdl` using `spawn "fluxsh" "msg" "toggle" "<module>"`:

- `launcher` - application launcher (`Mod+Space`); `launcher packages` opens it on the Packages tab (`Mod+Shift+P`)
- `system` - system control panel (`Mod+Escape`)
- `todo` - tasks (`Mod+Shift+N`)
- `clipboard` - clipboard history (`Mod+C`)
- `music` - media player (`Mod+M`)
- `wallpaper` - wallpaper selector (`Mod+W`)
- `calendar` - calendar popout (`Mod+S`)
- `network` - network connections (`Mod+N`)
- `volume` - audio popout (`Mod+V`)
- `settings` - settings (`Mod+H`)
- `keybinds` - keybindings cheat sheet (`Mod+/`)

Workspace switching is routed through the shell to update bar indicators:

```kdl
Mod+1 { spawn "fluxsh" "msg" "workspace" "1"; }
Mod+2 { spawn "fluxsh" "msg" "workspace" "2"; }
// ...
Mod+Shift+1 { spawn "fluxsh" "msg" "workspace" "1" "move"; }
```

Quick utility actions:
- Lock screen: `Mod+L { spawn "fluxsh" "lock"; }`
- Reload shell: `Mod+R { spawn "fluxsh" "reload"; }`
- Bar autohide: `Mod+A { spawn "fluxsh" "msg" "bar" "autohide"; }`
- Screenshots: `Print { spawn "fluxsh" "screenshot"; }` (add `--edit` or `--full`)
- Brightness: `XF86MonBrightnessDown` and `XF86MonBrightnessUp`
- Volume: `XF86AudioLowerVolume`, `XF86AudioRaiseVolume`, and `XF86AudioMute`

## Your own settings

`config/user.kdl` is yours: Flux ships it empty, loads it after everything else, and never replaces it, not even on **Reinstall**. Put window rules, apps to start at login and any other setting of your own there instead of editing Flux's files, which a reinstall resets. Shortcuts go in [Settings → Keybindings](/configure/keybindings). Installs from before this file get it, and the line that loads it, with their next update; a main config that is a link to your dotfiles is left alone, so add the line there yourself.

```kdl
window-rule {
    match app-id="^kitty$"
    open-floating true
}

spawn-at-startup "teams-for-linux"
```
