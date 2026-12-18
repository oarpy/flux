---
sidebar_position: 3
title: Keybindings
sidebar_label: Keybindings
slug: /configure/keybindings
---

# Keybindings

**Settings → Keybindings** lists every shortcut of the compositor you are running, grouped by what it does: the shell, apps, windows, workspaces, media keys and the system. Type in the search field to filter by key (`super shift`), by action (`screenshot`) or by command (`playerctl`).

The same list opens on its own with **Super + /** (`fluxsh msg toggle keybinds`), as a cheat sheet over whatever you are doing.

## Adding a shortcut

Press **Add shortcut**, then press the keys you want. Pick one of the Flux actions (open the launcher, take a screenshot, lock the screen…) or choose **Custom command** and type any command, with an optional name to show instead of it. If Flux already uses the key, the form says for what and your shortcut replaces it: Flux's bind stops working until you delete yours. A key you already use for another shortcut of your own is refused.

Your shortcuts are listed under **Your shortcuts**. Delete one with the trash button; it asks for a second click.

## How it works

Your shortcuts are stored in `~/.config/flux/keybinds.json`. Flux never edits the compositor's own keybinds file. It writes your shortcuts to a separate file next to it and the compositor's main config includes that file:

| Compositor | Generated file | Included from |
|---|---|---|
| Hyprland | `~/.config/hypr/config/user-keybinds.lua` | `hyprland.lua` |
| Niri | `~/.config/niri/config/user-keybinds.kdl` | `config.kdl` |
| Sway | `~/.config/sway/configDir/user-keybinds` | `config` |
| Mango | `~/.config/mango/config/user-keybinds.conf` | `config.conf` |
| Umbriel | `~/.config/umbriel/config/user-keybinds.toml` | `config.toml` |

Every installed compositor gets the same shortcuts, so they follow you when you switch. Configs from older installs do not have the include line yet: Flux adds it once, the first time you add a shortcut. On Niri, Mango and Umbriel, Flux asks the compositor to validate the new config and puts the old file back if it is rejected.

A shortcut that replaces one of Flux's is stored with `"replace": true`. On Hyprland and Sway the generated file drops Flux's bind first (`hl.unbind`, `unbindsym`); on Niri the bind in the later file wins on its own. Mango and Umbriel have no way to drop a bind, so there Flux's bind stays, your shortcut is left out of their file, and the list marks it as a conflict.

A **Reinstall** replaces the compositor configs and so the generated files, and then writes your shortcuts into them again from `keybinds.json`. To write them by hand, run:

```bash
fluxsh keybinds apply --compositor all
```

A command that uses shell syntax (quotes, `;`, `|`, `$`…) is written as `fluxsh keybinds run <id>`, which reads the command from `keybinds.json` and runs it with `sh -c`. The generated file shows the real command in a comment above each bind.

## From the command line

```bash
fluxsh keybinds list
fluxsh keybinds add --key Super+Alt+T --command "kitty -e btop" --label "System monitor"
fluxsh keybinds add --key Super+Shift+K --action keybinds
fluxsh keybinds add --key Super+space --action launcher --replace
fluxsh keybinds remove <id>
```

Without `--replace`, a key Flux already binds is refused.

Keys are written as modifiers in the order `Super`, `Ctrl`, `Alt`, `Shift`, then an xkb key name: `Super+Shift+K`, `Ctrl+Alt+Delete`, `Super+slash`, `XF86AudioPlay`. `list` prints JSON, including the `id` of each of your shortcuts and the catalog of Flux actions `--action` accepts.
