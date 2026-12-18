---
sidebar_position: 5
title: Umbriel
sidebar_label: Umbriel
slug: /configure/compositors/umbriel
---

# Umbriel

Configuration is stored in `~/.config/umbriel`. The main file is `config.toml`, which includes modular files from `config/`:

- `input` - keyboard layout and touchpad settings
- `layout` - window gaps and borders
- `autostart` - startup processes
- `keybinds` - keybindings for compositor actions and shell controls
- `user.toml` - your own settings, loaded last (see below)

The bundled files use the current action syntax, where an action and its arguments are separated by spaces (`workspace-switch --index 3`, `spawn kitty`). Older Umbriel builds used a colon (`spawn:kitty`) and reject these files, so use a current build. Validate a config without starting the compositor using `umbriel config validate -c ~/.config/umbriel/config.toml`.

## Autostart

The shell daemon is launched from `config/autostart.toml`:

```toml
[general]
show_cheatsheet = false
autostart = [
  "fluxd start",
]
```

Umbriel runs each entry through `/bin/sh`. `fluxd start` also starts the [audio engine](/audio). The shell keeps the clipboard history through [flux-core](/core#clipboard), so no `wl-paste` or cliphist watcher is needed. When you update, the two cliphist lines older versions put here are removed once, with a `.pre-clipboard.bak` copy of the file kept next to it.

## Keybindings

Umbriel's default binds live in its packaged `config.toml`, which it only loads when no user configuration exists, so `config/keybinds.toml` lists every bind. The packaged `Mod` bind that opens the Noctalia launcher is not included. `Mod` is the Super key.

Shell overlays and controls use `spawn fluxsh msg toggle <module>`, with the same keys as the other compositors:

```toml
[keybinds]
"Mod+Space" = { action = "spawn fluxsh msg toggle launcher", repeat = false }
"Mod+Escape" = { action = "spawn fluxsh msg toggle system", repeat = false }
```

Window and workspace controls use native Umbriel actions:

| Key | Action |
| --- | --- |
| `Mod+Return`, `Mod+F`, `Mod+E` | Open kitty, Firefox and Fily |
| `Mod+Q` | `window-close` |
| `Mod+Shift+F` | `window-toggle-floating` |
| `Mod+BackSpace` | `scratchpad-toggle` |
| `Mod+Left`, `Mod+Right` | `window-focus-left`, `window-focus-right` |
| `Mod+Up`, `Mod+Down` | `workspace-previous`, `workspace-next` |
| `Mod+Ctrl+Left`, `Mod+Ctrl+Right` | `column-move-left`, `column-move-right` |
| `Mod+Ctrl+Up`, `Mod+Ctrl+Down` | `window-move-to-workspace-previous`, `window-move-to-workspace-next` |
| `Mod+Shift+Left`, `Mod+Shift+Right` | `window-modify-primary-extent` by -0.05 and +0.05 |
| `Mod+Shift+Up`, `Mod+Shift+Down` | `window-modify-secondary-extent` by -0.05 and +0.05 |
| `Mod+1` to `Mod+9` | `workspace-switch --index <n>` |
| `Mod+Shift+1` to `Mod+Shift+9` | `window-move-to-workspace --index <n>` |

Moving a window to a workspace follows it there. Volume and brightness keys repeat while held, while launchers and toggles do not.

The bind that quits the session is not set. Add `"Mod+Escape" = "session-quit"` to `config/keybinds.toml` if you want one.

## Workspaces

Workspaces belong to each output and are dynamic: Umbriel keeps one empty workspace at the end and removes empty ones when you leave them, so there is no fixed count. To use a fixed set instead, set `workspaces` on an output in your own `config.toml`, as described in the [Umbriel documentation](https://docs.noctalia.dev/umbriel/workspaces/).

## Layout

New windows open in Umbriel's default scrolling layout. The bundled config only sets a 4 px gap and removes window borders. [Window borders](/configure/app-theming#window-borders), on by default, adds a 2 px border around the active window in the palette's primary color. Change the layout mode with `layout.mode` in `config/layout.toml`.

## Your own settings

`config/user.toml` is yours: Flux ships it empty, loads it after everything else, and never replaces it, not even on **Reinstall**. Put window rules, apps to start at login and any other setting of your own there instead of editing Flux's files, which a reinstall resets. Shortcuts go in [Settings → Keybindings](/configure/keybindings). Installs from before this file get it, and the line that loads it, with their next update; a main config that is a link to your dotfiles is left alone, so add the line there yourself.
