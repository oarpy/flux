---
sidebar_position: 3
title: Sway
sidebar_label: Sway
slug: /configure/compositors/sway
---

# Sway

Configuration is stored in `~/.config/sway`. The main file is `config`, which includes modular files from `configDir/`:

- `variables` - modifier keys and default applications
- `input` - keyboard and touchpad settings
- `output` - display and monitor configurations
- `layout` - window borders and gaps
- `autostart` - startup processes
- `window-rules` - floating window rules and assignments
- `keybinds` - keybindings for compositor actions and shell controls
- `user` - your own settings, loaded last (see below)

## Autostart

The shell daemon is launched from `configDir/autostart`:

```ini
exec fluxd start
```

`fluxd start` also starts the [audio engine](/audio). The shell keeps the clipboard history through [flux-core](/core#clipboard), so no `wl-paste` or cliphist watcher is needed. When you update, the two cliphist lines older versions put here are removed once, with a `.pre-clipboard.bak` copy of the file kept next to it.

## Keybindings

Shell overlays and controls are bound in `configDir/keybinds` using `exec fluxsh msg toggle <module>`:

- `launcher` - application launcher (`$mod+space`); `launcher packages` opens it on the Packages tab (`$mod+Shift+P`)
- `system` - system control panel (`$mod+Escape`)
- `todo` - tasks (`$mod+Shift+N`)
- `clipboard` - clipboard history (`$mod+C`)
- `music` - media player (`$mod+M`)
- `wallpaper` - wallpaper selector (`$mod+W`)
- `calendar` - calendar popout (`$mod+S`)
- `network` - network connections (`$mod+N`)
- `volume` - audio popout (`$mod+V`)
- `settings` - settings (`$mod+H`)
- `keybinds` - keybindings cheat sheet (`$mod+/`)

Workspace switching is routed through the shell to update bar indicators:

```ini
bindsym $mod+1 exec fluxsh msg workspace 1
bindsym $mod+Shift+1 exec fluxsh msg workspace 1 move
# ... up to workspace 10 ($mod+0)
```

Quick utility actions:
- Lock screen: `$mod+L exec fluxsh lock`
- Reload shell: `$mod+R exec fluxsh reload`
- Bar autohide: `$mod+A exec fluxsh msg bar autohide`
- Screenshots: `Print exec fluxsh screenshot` (add `--edit` or `--full`)
- Brightness: `XF86MonBrightnessDown` and `XF86MonBrightnessUp`
- Volume: `XF86AudioLowerVolume`, `XF86AudioRaiseVolume`, and `XF86AudioMute`

## Your own settings

`configDir/user` is yours: Flux ships it empty, loads it after everything else, and never replaces it, not even on **Reinstall**. Put window rules, apps to start at login and any other setting of your own there instead of editing Flux's files, which a reinstall resets. Shortcuts go in [Settings → Keybindings](/configure/keybindings). Installs from before this file get it, and the line that loads it, with their next update; a main config that is a link to your dotfiles is left alone, so add the line there yourself.

```
for_window [app_id="^mpv$"] floating enable, resize set width 60 ppt height 60 ppt, move position center

exec teams-for-linux
```
