---
sidebar_position: 4
title: Mango
sidebar_label: Mango
slug: /configure/compositors/mango
---

# Mango

Configuration is stored in `~/.config/mango`. The main file is `config.conf`, which includes modular files from `config/`:

- `input` - keyboard layout and touchpad settings
- `layout` - tag count, window borders, and gaps
- `autostart` - startup processes
- `keybinds` - keybindings for compositor actions and shell controls
- `user.conf` - your own settings, loaded last (see below)

The bundled files use the option names of Mango 0.18. Older releases used different names (for example `gappih` and `exec-once`), so update to 0.18 or later. Validate a config without starting the compositor using `mango -c ~/.config/mango/config.conf -p`.

## Autostart

The shell daemon is launched from `config/autostart.conf`:

```ini
exec_once=fluxd start
```

`fluxd start` also starts the [audio engine](/audio). The shell keeps the clipboard history through [flux-core](/core#clipboard), so no `wl-paste` or cliphist watcher is needed. When you update, the two cliphist lines older versions put here are removed once, with a `.pre-clipboard.bak` copy of the file kept next to it.

## Keybindings

Shell overlays and controls are bound in `config/keybinds.conf` using `spawn,fluxsh msg toggle <module>`, with the same keys as the other compositors:

```ini
bind=SUPER,space,spawn,fluxsh msg toggle launcher
bind=SUPER,Escape,spawn,fluxsh msg toggle system
```

Tag switching is routed through the shell to update bar indicators. Mango has nine tags by default (`tag_num`):

```ini
bind=SUPER,1,spawn,fluxsh msg workspace 1
bind=SUPER+SHIFT,1,spawn,fluxsh msg workspace 1 move
```

## Tags

Mango uses tags instead of workspaces. The bar shows the lowest active tag of each monitor as the current workspace and marks tags that hold windows as occupied.

## Limitations

- The UI scale setting is hidden because output scale cannot be changed at runtime. Set it with `monitor_rule` in the config.
- The output toggle in display settings puts the monitor to sleep instead of removing it.

## Your own settings

`config/user.conf` is yours: Flux ships it empty, loads it after everything else, and never replaces it, not even on **Reinstall**. Put window rules, apps to start at login and any other setting of your own there instead of editing Flux's files, which a reinstall resets. Shortcuts go in [Settings → Keybindings](/configure/keybindings). Installs from before this file get it, and the line that loads it, with their next update; a main config that is a link to your dotfiles is left alone, so add the line there yourself.

```
exec_once=teams-for-linux
```
