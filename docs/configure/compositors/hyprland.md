---
sidebar_position: 1
title: Hyprland
sidebar_label: Hyprland
slug: /configure/compositors/hyprland
---

# Hyprland

Configuration is stored in `~/.config/hypr`. The main file is `hyprland.lua`, which loads modules from the `config/` directory:

- `variables.lua` - modifier keys and default applications
- `env.lua` - environment variables
- `autostart.lua` - startup processes
- `monitors.lua` - display and resolution setup
- `settings.lua` - window decorations, blur, animations, and input
- `keybinds.lua` - keybindings for compositor actions and shell controls

## Autostart

The shell daemon is launched from `config/autostart.lua`:

```lua
hl.on("hyprland.start", function()
  hl.exec_cmd("fluxd start")
end)
```

`fluxd start` also starts the [audio engine](/audio). The shell keeps the clipboard history through [flux-core](/core#clipboard), so no `wl-paste` or cliphist watcher is needed. When you update, the two cliphist lines older versions put here are removed once, with a `.pre-clipboard.bak` copy of the file kept next to it.

## Keybindings

Shell overlays and controls are bound in `config/keybinds.lua` using `fluxsh msg toggle <module>`:

- `launcher` - application launcher
- `system` - system control panel
- `clipboard` - clipboard history
- `music` - media player
- `wallpaper` - wallpaper selector
- `calendar` - calendar popout
- `network` - wi-fi and network connections
- `volume` - audio output and input slider
- `settings` - settings
- `keybinds` - keybindings cheat sheet

Workspace switching is routed through the shell to update bar indicators:

```lua
for i = 1, 10 do
  hl.bind("SUPER + " .. (i % 10), hl.dsp.exec_cmd("fluxsh msg workspace " .. i))
  hl.bind("SUPER + SHIFT + " .. (i % 10), hl.dsp.exec_cmd("fluxsh msg workspace " .. i .. " move"))
end
```

Quick utility actions:
- Lock screen: `fluxsh lock`
- Reload shell: `fluxsh reload`
- Bar autohide: `fluxsh msg bar autohide`
- Screenshots: `fluxsh screenshot` (add `--edit`, `--full`, or `--full --edit`)
- Brightness: `fluxsh brightness lower` and `fluxsh brightness raise`
- Volume: `fluxsh volume lower`, `fluxsh volume raise`, and `fluxsh volume mute-toggle`
