---
sidebar_position: 2
title: App theming
sidebar_label: App theming
slug: /configure/app-theming
---

# App theming

Flux can recolor other apps with the same palette as the shell, whether it comes from the wallpaper (Matugen) or from a preset. Open **Settings → Theme → App theming**. The page lists the apps that are currently themed. Add another one from **Add app**, or remove one with the delete button on its tile.

**Add app** only offers apps that are installed. Nothing is installed for you, and an app that is switched on but not installed is skipped.

On by default: **Window borders**, **Kitty**, **Cava**, **GTK**, **Qt** and **Bash prompt**. Everything else is opt-in.

## How it works

Every time the colors change, Flux renders each enabled app's template with [matugen](https://github.com/InioX/matugen) into a separate theme file, such as `~/.config/kitty/themes/flux.conf`. It then adds a single include line to the app's own config so the app loads that file.

Your config files are never overwritten. The lines Flux adds are wrapped in markers:

```
# >>> flux theme >>>
include themes/flux.conf
# <<< flux theme <<<
```

If one of your existing lines would override the theme (for example another `theme =` line), it is commented out as `# flux-disabled: ...`.

When you switch an app off, Flux removes its block, restores the lines it commented out, deletes the generated theme file and puts back any setting values it changed. A config file it had to create is removed again if nothing else was added to it.

When a config can't be edited safely, for example because it is a read-only file or its structure is unusual, nothing is changed. A warning button appears on the app's tile. Click it to see what went wrong and the exact line to add yourself, with buttons to copy it and to open the folder.

Apps are only reloaded when their colors actually changed. A broken template only affects its own app, never the shell or other apps.

## Built-in apps

| App | Theme file | Config change |
| :--- | :--- | :--- |
| Window borders (Hyprland, Niri, Sway, Mango, Umbriel) | `themes/flux.*` in the compositor's config folder, such as `~/.config/hypr/themes/flux.lua` | A line that loads it, just before the line that loads your own file (`config/user.lua`, `config/user.kdl`, ...). See [Window borders](#window-borders) |
| GTK 3 / 4 | `~/.config/gtk-{3,4}.0/flux.css` | `@import` at the top of `gtk.css`; sets `color-scheme` and, if [adw-gtk3](https://github.com/lassekongo83/adw-gtk3) is installed, `gtk-theme` |
| Qt | `~/.config/qt{5,6}ct/colors/flux.conf` | `color_scheme_path` and `custom_palette` in `qt5ct.conf` / `qt6ct.conf`. Needs qt6ct (or qt5ct) and `QT_QPA_PLATFORMTHEME=qt6ct` |
| KDE apps | `~/.local/share/color-schemes/Flux.colors` | Color groups and `ColorScheme` in `kdeglobals` |
| Kitty | `~/.config/kitty/themes/flux.conf` | `include` in `kitty.conf` |
| Alacritty | `~/.config/alacritty/themes/flux.toml` | `import` under `[general]` |
| Foot | `~/.config/foot/themes/flux` | `include=` in `foot.ini` |
| Ghostty | `~/.config/ghostty/themes/flux` | `theme = flux` |
| WezTerm | `~/.config/wezterm/colors/flux.toml` | `config.color_scheme` before `return config` |
| Konsole | `~/.local/share/konsole/Flux.colorscheme` | None, pick it in your profile |
| Rio | `~/.config/rio/themes/flux.toml` | `theme = "flux"` |
| Helix | `~/.config/helix/themes/flux.toml` | `theme = "flux"` |
| VS Code (also VSCodium, Code - OSS, Cursor) | `~/.cache/flux/apps/vscode.json` | Colors, token colors and the matching default theme in `User/settings.json`. Only plain JSON is edited: a file with comments gets a warning instead |
| Emacs | `flux-theme.el` in `~/.config/emacs`, `~/.emacs.d` or `~/.config/doom/themes` | None, run `M-x load-theme flux` |
| Obsidian | `.obsidian/snippets/flux.css` in every vault | Adds the snippet to `enabledCssSnippets` in the vault's `appearance.json` |
| Neovim | `~/.config/nvim/colors/flux.lua` | None, run `:colorscheme flux` |
| Vim | `~/.vim/colors/flux.vim` | None, run `:colorscheme flux` |
| Kakoune | `~/.config/kak/colors/flux.kak` | `colorscheme flux` in `kakrc` |
| Micro | `~/.config/micro/colorschemes/flux.micro` | None, run `> set colorscheme flux` |
| Sublime Text | `~/.config/sublime-text/Packages/User/Flux.sublime-color-scheme` | None, pick it in the color scheme selector |
| Btop | `~/.config/btop/themes/flux.theme` | `color_theme` in `btop.conf` |
| Cava | `~/.config/cava/themes/flux` | `theme` under `[color]` |
| Fastfetch | `~/.config/fastfetch/flux.jsonc` | None, run `fastfetch -c flux` |
| Fish | `~/.config/fish/conf.d/flux.fish` | None, loaded by new shells |
| Bash prompt | `~/.config/bash/flux-prompt.sh` | Sources it from `~/.bashrc` if that file exists. See [Bash prompt](#bash-prompt) |
| Bat | `~/.config/bat/themes/flux.tmTheme` | `--theme="flux"` in `bat/config`; runs `bat cache --build` |
| Yazi | `~/.config/yazi/flavors/flux.yazi/` | `dark` and `light` under `[flavor]` in `theme.toml` |
| Lazygit | `~/.cache/flux/apps/lazygit.yml` | A `gui.theme` block in `config.yml`. If it already has a `gui:` section, a warning shows the block to add |
| Starship | `~/.cache/flux/apps/starship.toml` | `palette = "flux"` and a `[palettes.flux]` table in `starship.toml` |
| fzf | `~/.config/fzf/flux.sh` (and a Fish `conf.d` snippet) | Sources the snippet from `~/.bashrc` and `~/.zshrc` if they exist |
| lsd | `~/.config/lsd/flux.yaml` | `color.theme` in `config.yaml` |
| Superfile | `~/.config/superfile/theme/flux.toml` | `theme` in `config.toml` |
| Glow | `~/.config/glow/flux.json` | `style` in `glow.yml` |
| Atuin | `~/.config/atuin/themes/flux.toml` | `name` under `[theme]` in `config.toml` |
| k9s | `~/.config/k9s/skins/flux.yaml` | None, set `skin: flux` in your k9s config |
| Claude Code | `~/.claude/themes/flux.json` | None, pick it with `/theme` |
| Claude Desktop | `~/.config/Claude/flux-theme.css` | None. The app can't load it by itself, see [Claude Desktop](#claude-desktop) |
| OpenCode (also OpenCode Desktop) | `~/.config/opencode/themes/flux.json` and a `plugins/flux-theme` plugin | `theme` in `cli.json`. In OpenCode Desktop, pick **Flux** in the settings once |
| tmux | `~/.config/tmux/flux.conf` | `source-file` in `tmux.conf` |
| Zellij | `~/.config/zellij/themes/flux.kdl` | `theme "flux"` |
| Zathura | `~/.config/zathura/flux` | `include flux` |
| Fuzzel | `~/.config/fuzzel/flux.ini` | `include=` in `fuzzel.ini` |
| Rofi | `~/.local/share/rofi/themes/flux.rasi` | `@theme "flux"` |
| Wofi | `~/.config/wofi/flux.css` | `@import` at the top of `style.css` |
| Vicinae | `~/.local/share/vicinae/themes/flux.toml` | None, pick it in the settings |
| Firefox (userChrome; also LibreWolf, Floorp) | `chrome/flux.css` in every profile | `@import` in `chrome/userChrome.css` and the `toolkit.legacyUserProfileCustomizations.stylesheets` pref in `user.js` |
| Zen Browser | `chrome/flux.css` in every profile | Same as Firefox. Optional live colors, see below |
| Halloy | `~/.config/halloy/themes/flux.toml` | `theme` in `config.toml` |
| aerc | `~/.config/aerc/stylesets/flux` | `styleset-name` under `[ui]` in `aerc.conf` |
| spotify-player | A `[[themes]]` entry in `theme.toml` | `theme` in `app.toml` |

## Window borders

**Window borders** draws a 2 px border around the active window in the palette's primary color, and follows it every time the wallpaper or preset changes. Other windows get a transparent border (Niri draws its focus ring only around the active window). It sets up every compositor whose Flux config is in `~/.config`, so switching sessions keeps the same border.

The theme file is loaded before your own file (`config/user.lua` on Hyprland, `config/user.kdl` on Niri, `configDir/user` on Sway, `config/user.conf` on Mango, `config/user.toml` on Umbriel), so a width or color you set there wins. If your main config has no line that loads that file, nothing is changed and the tile shows the line to add yourself.

Hyprland and Sway are reloaded when the color changes, and Niri and Umbriel reload by themselves. Mango shows the new color the next time it reloads its config. Switch the app off to go back to no borders.

## Bash prompt

**Bash prompt** replaces your `PS1` with a single-line prompt in the palette's colors: the current folder, then the git state of the repository you're in.

```
 ~/flux trunk ⇡2 ⇣1 ≡1 +3 !2 ?1 $
```

| Mark | Meaning |
| :--- | :--- |
| `⇡2` / `⇣1` | Commits to push / to pull, compared with the upstream branch |
| `󰅤` | The branch has no upstream yet. `󰅤 gone` means its upstream was deleted |
| `≡1` | Stashes |
| `~1` | Files with conflicts |
| `+3` / `!2` / `?1` | Staged / changed but not staged / untracked files |
| `REBASE 2/5`, `MERGING`, `CHERRY-PICK`, `REVERTING`, `BISECTING` | An operation in progress |
| ` v1.0` / ` 1a2b3c4` | A detached `HEAD`, on a tag or a commit |

After the git chip come the Python virtual environment, the number of background jobs, and the exit status of the last command when it failed (`✘ 1`, or the signal name such as `✘ INT`). Over SSH the prompt starts with `user@host`, and as root the folder chip turns red. The prompt ends in `$`, or `#` as root, which turns red when the last command failed. Every prompt but the first of a session starts with a blank line, so the chips of two prompts in a row never touch.

Each prompt runs `git status` once. In a very large repository, set `FLUX_PROMPT_UNTRACKED=0` in `~/.bashrc` to skip untracked files. `FLUX_PROMPT_DIRS` (default `3`) sets how many folders of the path are kept before it is shortened with `…`.

The prompt needs a [Nerd Font](https://www.nerdfonts.com/) for its icons. In the Linux console it falls back to plain characters. If [Starship](https://starship.rs/), [Oh My Bash](https://ohmybash.nntoan.com/) or [Bash-it](https://github.com/Bash-it/bash-it) is set up in the same shell, it keeps the prompt.

## Live colors in Zen Browser

Zen reads `flux.css` only when it starts, so by default new colors show after a restart. The theme covers the window background, every workspace (Zen's own gradient, accent and text color are replaced), the address bar, tabs, menus and dialogs, and follows Flux's light or dark mode. Private windows keep Zen's look.

To recolor Zen while it runs, press the lightning button on its tile, or run `fluxsh set theme live zen-browser on`. A terminal opens and asks before it changes anything:

- [fx-autoconfig](https://github.com/MrOtherGuy/fx-autoconfig)'s loader (MPL-2.0) goes into Zen's install folder, such as `/opt/zen-browser-bin`. This needs `sudo`.
- Every profile gets `chrome/JS/flux-zen.sys.mjs`, which loads each new `flux.css` within a second, and the loader's `chrome/utils/`. A `chrome/utils/` from your own fx-autoconfig setup is left alone.

The loader runs any script in a profile's `chrome/JS/` folder with the browser's full rights, which is why this is off until you turn it on. Picking Zen in the installer turns it on for you, with the installer's `sudo`. Restart Zen once afterwards.

`fluxsh set theme live zen-browser off` removes it again. The loader stays in the install folder while another profile still uses its own fx-autoconfig scripts. A Flatpak Zen can't load scripts, and an install folder that already holds another autoconfig script is left untouched; the lightning button doesn't show in either case. Profiles created later are covered the next time you turn it on.

## Claude Desktop

Claude Desktop is a window around claude.ai and has no setting for a theme or a style sheet of your own, so `flux-theme.css` does nothing until Claude can load it. Press the lightning button on its tile, or run `fluxsh set theme live claude-desktop on`. A terminal opens and asks before it changes anything:

- A small loader goes at the top of the app's main script, inside `/usr/lib/claude-desktop/resources/app.asar`. It reads `~/.config/Claude/flux-theme.css`, inserts it into every Claude window, and swaps in each new version within a second, so a new wallpaper recolors Claude while it runs. It writes what it does to `~/.config/Claude/logs/flux-theme-hook.log`.
- The app's bundle integrity check (Electron's `EnableEmbeddedAsarIntegrityValidation` fuse) is turned off, otherwise Claude refuses to start with a changed `app.asar`.
- On Arch, a pacman hook (`/etc/pacman.d/hooks/flux-claude-desktop.hook`) puts the loader back after every `claude-desktop` upgrade, which replaces both files.

This needs `sudo`, which is why it is off until you turn it on. Picking Claude Desktop in the installer turns it on for you, with the installer's `sudo`. Restart Claude once afterwards. The theme sets claude.ai's color tokens (backgrounds, sidebar, menus, text and accent) for Claude's dark, light and system modes.

`fluxsh set theme live claude-desktop off` puts `app.asar` and the fuse back exactly as the package shipped them and removes the pacman hook. A Flatpak Claude can't be changed, so the lightning button doesn't show for it.

## Customizing a built-in app

Press the edit button on an app's tile. Its files are copied to `${XDG_CONFIG_HOME:-~/.config}/flux/matugen/apps/<app>/` and the folder opens. The folder button at the top of the page opens the parent folder.

- The template files use matugen syntax, such as `{{colors.primary.default.hex}}`, `{{colors.surface.default.hex_stripped}}` or `{{mode}}`. They are rendered again on every color change.
- `app.json` describes where the theme file goes and which line is added to the app's config. It usually doesn't need changes.
- The reset button restores the built-in version. Your copy is kept in `~/.local/state/flux/matugen/backup/`.

Only built-in apps can be customized this way. Folders with other names are ignored.

## Command line

```sh
fluxsh info theme apps
fluxsh set theme app <id> [on|off|toggle]
fluxsh set theme live zen-browser [on|off|status]
fluxsh set theme live claude-desktop [on|off|status]
```
