---
sidebar_position: 1
title: Installation
sidebar_label: Installation
slug: /installation
---

# Installation

:::warning[IMPORTANT]
**Migrating from v1:** All previous configuration will be backed up and unused. Configuration of compositor settings such as monitors, keybinds, and autostart is now up to you, as the project migrated from being dotfiles to being a shell.
:::

Flux supports Arch Linux and Arch-based distributions such as EndeavourOS, Manjaro, CachyOS, Garuda and Artix, on systemd, OpenRC and other init systems. Other distributions are not supported.

There are three ways to install it:

- [Install script](#install-script): installs everything, sets up your configs, services and login screen, and keeps Flux up to date on its own. Recommended for most people.
- [AUR packages](#aur-packages): `flux` or `flux-git`, installed and updated with your AUR helper.
- [Build from source](#build-from-source): build the same package yourself from this repository with `makepkg`.

The packages and the install script conflict with each other, so pick one.

## Install script

```bash
curl -fsSL https://flux.oarpy.com/install | bash
```

If this doesn't work, use:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/oarpy/flux/trunk/install/install.sh)"
```

The script installs dependencies with `pacman` (setting up `yay` for AUR packages if you have no AUR helper), deploys Flux, its configs and the bundled daemons, and sets up services and the SDDM login screen.

### Optional apps

The **Optional** tab of the package overview offers extra apps that Flux doesn't need, such as Zen Browser, Teams for Linux, GitHub CLI and GitLab CLI. Select them with <kbd>Space</kbd> and they are installed with the rest of the packages; AUR ones are built with your AUR helper. If one fails, the installer goes on and lists it in the summary.

Without the interactive installer (`--plain`, or no terminal), pass them in `FLUX_OPTIONAL_PKGS`:

```bash
FLUX_OPTIONAL_PKGS="zen-browser-bin github-cli glab" bash install/install.sh --plain
```

Only names from [`install/optional-packages.json`](https://github.com/oarpy/flux/blob/trunk/install/optional-packages.json) are accepted; to offer another app, add it there.

`FLUX_COMPOSITORS` picks the compositor(s) to install instead of detecting the running one, and accepts `hyprland`, `niri`, `sway`, `mango` and `umbriel`:

```bash
FLUX_COMPOSITORS="niri" bash install/install.sh
```

An optional app that Flux can theme has its theming turned on when you pick it. Zen Browser picked here follows your wallpaper colors without a trip to **Theme -> Apps**; its [live colors](../configure/AppTheming.md#live-colors-in-zen-browser) are turned on too, so a new wallpaper recolors Zen while it runs. OpenCode gets a Flux theme for its terminal app and for OpenCode Desktop, and Claude Desktop gets the [loader](../configure/AppTheming.md#claude-desktop) that lets it follow the wallpaper. In the catalog, an entry's `theme` names its app theme in `src/assets/matugen/apps`.

#### AI agents

The **AI agents** category offers coding agents for the terminal and the desktop: Claude Code, Claude Desktop, OpenCode, OpenCode Desktop, Gentle Shell and Gentle Shell Desktop. Each one you pick is connected to [Engram](https://github.com/Gentleman-Programming/engram), so it remembers your work across sessions. They all share one memory in `~/.engram`.

| Agent | How Engram is connected |
|---|---|
| Claude Code | `engram setup claude-code` (plugin and MCP server) |
| Claude Desktop | an `engram` server in `~/.config/Claude/claude_desktop_config.json`, next to the ones already there |
| OpenCode, OpenCode Desktop | `engram setup opencode`, shared by both |
| Gentle Shell, Gentle Shell Desktop | `gentle-shell setup`, which installs Gentle Shell's own Engram |

Picking Claude or OpenCode also installs `engram-bin` from the AUR. Gentle Shell isn't packaged for Arch, so it is installed with npm into `~/.local` (no sudo), and Node.js and npm come along with it; make sure `~/.local/bin` is in your `PATH`. Gentle Shell Desktop runs Gentle Shell, so picking it picks both.

Engram is connected only to the agents installed here, not to ones you already had. Claude Code asks whether to add Engram's tools to its permission allowlist; the installer answers no, so your permissions stay as they were. If a connection fails, it is listed in the summary as `engram:<agent>` and the install goes on; run the command from the table to retry.

Flux also gives every agent on the system, including ones you already had or install later, its own [skills](https://agentskills.io): instructions that teach the agent how Flux works, so asking it to "move the bar to the bottom" or "add a shortcut" uses `fluxsh` and the files Flux keeps across a reinstall. The skills ship in `src/agents/skills` and are linked, at install and on every login, into the folders the agents read:

| Folder | Read by |
| :--- | :--- |
| `~/.claude/skills` (or `$CLAUDE_CONFIG_DIR/skills`) | Claude Code, and the Code tab of Claude Desktop |
| `~/.agents/skills` | OpenCode, OpenCode Desktop, Gentle Shell, Codex, Gemini CLI |

A folder is only filled when one of its agents is installed. The links follow updates on their own. A skill folder of your own with the same name is never touched, and a link you delete is not put back. The uninstaller removes the links.

```bash
FLUX_OPTIONAL_PKGS="claude-code opencode gentle-shell-gpui-bin" bash install/install.sh --plain
```

In the catalog, an entry's `engram` names its integration (`install/modules/agents.sh`), `npm` marks an app installed with npm, and `requires` lists entries picked along with it.
### Wallpaper

Flux doesn't ship a wallpaper pack. If your wallpaper folder (`wallpaperDir`, by default `~/Pictures/Wallpapers`) has no images yet, the installer downloads one 4K wallpaper from [Wallhalla](https://wallhalla.com/) so your first session has a background. Pick more from the **Wallhalla** tab of the wallpaper picker: it shows the catalogue as previews and downloads a wallpaper when you choose it.

If the folder already has images, nothing is downloaded. If Wallhalla can't be reached, the installer says so and goes on without a wallpaper.


:::info[NOTE]
Once installed, Flux updates automatically in the background and prompts you to restart when a new release is ready. You can also run `fluxsh update` in a terminal, or disable background downloads in **Settings -> General -> Automatic updates**. With automatic updates off, the shell only tells you when a new release is out, and you install it with `fluxsh update`.
:::

### Updating

Script-installed copies of Flux live in versioned trees under `${XDG_DATA_HOME:-$HOME/.local/share}/flux` (using the same `XDG_DATA_HOME` for the installer and your desktop session).

- **Automatic background updates:** enabled by default (`general.autoUpdate: true`). The shell checks GitHub releases hourly, downloads only changed files with SHA-256 verification, and shows **Restart to update** when ready. Releases that need new system packages, services, SDDM/PAM changes, newer Quickshell/Fily, or system migrations prompt for your password in a terminal running `fluxsh update`.
- **Manual CLI updates:** run `fluxsh update` to check, download, run any system steps, and restart. Use `fluxsh update check [--json]` to inspect available updates, `fluxsh update status [--json]` to view updater state and log path, and `fluxsh update rollback` to switch back to the previous installed version.
- **Automatic rollback:** if a freshly activated version exits before confirming startup (within 30 seconds) while your session is still running, `fluxd` rolls back to the previous version and blocks that release from re-staging automatically. Logging out during that window doesn't count as a crash. A shell that hangs instead of exiting can be reverted manually with `fluxsh update rollback`.
- **Command links:** `fluxsh`, `fluxd` and the bundled daemons are linked from `/usr/local/bin` and `~/.local/bin` once, at install time. If those links are missing or point to an old copy, the About tab shows **Repair**, and `fluxsh update` fixes them, asking for your password.
- **Terminal for password prompts:** the **Update** and **Repair** buttons open the terminal set in Settings › Launcher › Terminal command. If that program isn't installed, they use `$TERMINAL`, `xdg-terminal-exec`, or the first of kitty, foot, Alacritty, Ghostty, WezTerm, Konsole, GNOME Terminal, Console, Xfce Terminal or xterm that is installed.
- **Package installs:** installs from the AUR or a locally built package show a notice to update through your package manager. They never download files or open the installer.
- **Local code edits:** installed version trees are read-only content-addressed hardlinks shared between versions, so editing a file under `~/.local/share/flux/versions/` fails with "permission denied". Forcing the edit with `chmod` changes every version that shares the file, and `fluxsh update status --verify` reports it. To edit QML or scripts, run Flux from a git checkout instead (detected automatically as a `dev` install).
- **Installer compatibility:** re-running the curl installer remains supported for fresh installs, repairs, and migrating installs from v2.6.4 or older onto the self-updating layout.

## AUR packages

Flux is packaged in the AUR in two variants, which conflict with each other:

| Package | Builds |
| --- | --- |
| `flux` | The latest tagged release |
| `flux-git` | The latest commit on `trunk` |

Install one with your AUR helper, for example:

```bash
paru -S flux
```

or `yay -S flux-git` for the latest commit. The package installs the shell system-wide and pulls in every runtime dependency the installer would. The parts of the installer that change your home directory, services, or login screen are not done by a package, so follow the [package setup](#package-setup) steps afterwards.

## Build from source

You can also build the same package yourself from the PKGBUILDs in `packaging/aur` of this repository. Install the build tools:

```bash
sudo pacman -S --needed base-devel git
```

Then clone the repository and build the package:

```bash
git clone --depth 1 https://github.com/oarpy/flux.git
cd flux/packaging/aur/flux
makepkg -si
```

For the latest commit instead of the latest release, use `cd flux/packaging/aur/flux-git`. `makepkg -si` installs the remaining dependencies with `pacman`, builds the package, and installs it. Then follow the [package setup](#package-setup) steps.

## Package setup

These steps apply to both the AUR packages and a package you built yourself.

:::warning[IMPORTANT]
Do not run the installer script on a system where Flux is installed as a package. It would place a second copy in `~/.local/share/flux` and link it over the packaged one. Update through your AUR helper or by rebuilding the package, as described below, and use the steps that follow for anything the installer would otherwise do. The in-app updater detects package-managed installs and reminds you to update through your package manager instead of downloading updates.
:::

### What the package does

| Installer step | Package |
| --- | --- |
| Install dependencies | Done, including Iosevka Nerd Font |
| Replace `quickshell-git` with `quickshell` | Done, the package conflicts with `quickshell-git` and installs `quickshell` |
| Install `fluxsh` and `fluxd` | Done, in `/usr/bin` |
| Install [flux-audio](/audio) | Done, `flux-audio` in `/usr/bin` |
| Install [flux-gamma](/gamma) | Done, `flux-gamma` in `/usr/bin` |
| Install [flux-core](/core) | Done, `flux-core` in `/usr/bin` |
| Install [flux-todo](/todo) | Done, `flux-todo` in `/usr/bin` |
| Lock screen PAM service | Done, `/etc/pam.d/flux` |
| SDDM theme files | Done, in `/usr/share/sddm/themes/material-you` |
| Compositor configs | Manual, step 1 |
| Kitty, Cava, and Fastfetch configs | Manual, step 2 |
| Wallpapers | Manual, step 3 |
| Flux settings | Manual, step 4 |
| System services | Manual, step 5 |
| Qt icon theme | Manual, step 6 |
| SDDM configuration | Manual and optional, step 7 |
| First launch guide | Manual, step 8 |

The installer's install telemetry has no equivalent, so a package install only sends the anonymous [daily ping](../telemetry.md#daily-ping).

### Manual setup

The packaged files live in `/usr/share/flux`. These steps copy what you need into your home directory and are written to be pasted into a shell one after another, since later steps reuse variables from earlier ones.

```bash
share=/usr/share/flux
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
```

#### 1. Compositor config

Install the compositors you want, for example `sudo pacman -S hyprland`. The package lists Hyprland, Niri, Sway, Mango, and Umbriel as optional dependencies. Then copy the matching config. Choose one row:

| Compositor | `comp` | `dir` |
| --- | --- | --- |
| Hyprland | `hyprland` | `hypr` |
| Niri | `niri` | `niri` |
| Sway | `sway` | `sway` |
| Mango | `mango` | `mango` |
| Umbriel | `umbriel` | `umbriel` |

```bash
comp=hyprland
dir=hypr

if [ -d "$cfg/$dir" ]; then
    backup="$cfg/${dir}_backup/backup_$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$backup"
    cp -a "$cfg/$dir/." "$backup/"
fi
mkdir -p "$cfg/$dir"
cp -r "$share/compositors/$comp/." "$cfg/$dir/"
```

Your existing config is backed up first. Files with the same name in the new config replace yours, so move any personal settings back from the backup afterwards.

#### 2. Kitty, Cava, and Fastfetch configs

```bash
for app in kitty cava fastfetch; do
    mkdir -p "$cfg/$app"
    cp -r "$share/config/$app/." "$cfg/$app/"
done
```

This replaces files with the same name. Skip any app whose config you want to keep.

#### 3. Wallpapers

```bash
pictures="$(xdg-user-dir PICTURES 2>/dev/null)"
if [ -z "$pictures" ] || [ "$pictures" = "$HOME" ]; then
    pictures="$HOME/Pictures"
fi
wallpapers="$pictures/Wallpapers"

mkdir -p "$wallpapers"
```

Then copy your own wallpapers into `$wallpapers`, or pick them after the first launch from the **Wallhalla** tab of the wallpaper picker, which downloads each one when you choose it.

#### 4. Flux settings

This merges the default settings with any settings you already have, keeps your values, and points the shell at your wallpaper folder:

```bash
settings="$cfg/flux/settings.json"
mkdir -p "$cfg/flux"
[ -s "$settings" ] || echo '{}' > "$settings"

jq -s --arg wp "$wallpapers" '(.[0] * .[1]) * {wallpaperDir: $wp}' \
    "$share/config/flux/settings.json" "$settings" > "$settings.tmp" \
    && mv "$settings.tmp" "$settings"

bash "$share/src/scripts/location.sh" --refresh
```

The last command detects your location for the weather widget. Skip it if you prefer to set the location by hand.

#### 5. Services

On systemd, enable the audio stack, networking, and power profiles:

```bash
sudo systemctl --global enable pipewire wireplumber pipewire-pulse
systemctl --user enable --now pipewire wireplumber pipewire-pulse
sudo systemctl enable --now NetworkManager power-profiles-daemon
```

On OpenRC, dinit, runit, or s6, enable `NetworkManager` and `power-profiles-daemon` with your init system's tools, and make sure PipeWire and WirePlumber start with your session.

#### 6. Qt icon theme

```bash
for qt in qt6ct; do
    mkdir -p "$cfg/$qt"
    [ -f "$cfg/$qt/$qt.conf" ] || printf '[Appearance]\nicon_theme=Adwaita\n' > "$cfg/$qt/$qt.conf"
done

if [ -z "$QT_QPA_PLATFORMTHEME" ] && ! grep -rqs '^QT_QPA_PLATFORMTHEME=' "$cfg/environment.d"; then
    mkdir -p "$cfg/environment.d"
    printf 'QT_QPA_PLATFORMTHEME=qt6ct\n' > "$cfg/environment.d/flux-qt.conf"
fi
```

If you already have a `qt6ct.conf`, set `icon_theme=Adwaita` under `[Appearance]` yourself. Log out and back in for the environment variable to apply.

#### 7. SDDM login screen (optional)

The theme files are already installed. Install SDDM and its Qt dependencies, then configure it:

```bash
sudo pacman -S --needed sddm qt6-declarative qt6-svg

[ -f /etc/sddm.conf ] && sudo mv /etc/sddm.conf "/etc/sddm.conf.backup.$(date +%Y%m%d_%H%M%S)"

sudo mkdir -p /etc/sddm.conf.d
sudo tee /etc/sddm.conf.d/10-material-you.conf > /dev/null <<'CONF'
[Theme]
Current=material-you
ThemeDir=/usr/share/sddm/themes

[General]
InputMethod=
CONF
```

`/etc/sddm.conf` overrides the files in `/etc/sddm.conf.d`, so it is moved aside. To run the greeter on Wayland, add these two lines under `[General]`:

```ini
DisplayServer=wayland
GreeterEnvironment=QT_WAYLAND_DISABLE_WINDOWDECORATION=1
```

The login screen shows your Flux wallpaper and colors. The greeter cannot read your home folder, so Flux copies them into a folder you own; create it once:

```bash
sudo install -d -m 755 /var/lib/flux
sudo install -d -m 755 -o "$USER" /var/lib/flux/sddm
```

Flux fills it the next time it sets a wallpaper or a theme. Until then, and without the folder, the login screen keeps its own photos and colors.

If another display manager is enabled, disable it before enabling SDDM, for example `sudo systemctl disable gdm`. Then enable SDDM:

```bash
sudo systemctl enable sddm.service
```

#### 8. First launch

Show the welcome guide on the next start:

```bash
rm -f "${XDG_STATE_HOME:-$HOME/.local/state}/flux/first_launch.done"
```

Log in to your compositor. The configs from step 1 start Flux on login. If you kept your own compositor config, add `fluxd start` to its autostart.

### Updating and removing

With an AUR helper, update as usual, for example `paru -Syu`. For `flux-git`, ask your helper to rebuild development packages (`paru -Syu --devel` or `yay -Syu --devel`).

If you built the package yourself, pull the repository and build again. The new package replaces the installed one:

```bash
cd flux
git pull
cd packaging/aur/flux
makepkg -si
```

Removing the package leaves everything in your home directory alone:

```bash
sudo pacman -Rns flux
```

Use `flux-git` instead of `flux` if that is the variant you installed.

Delete `~/.config/flux`, `~/.local/state/flux`, and `~/.cache/flux` yourself if you also want your settings gone.
