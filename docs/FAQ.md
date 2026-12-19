---
title: FAQ
sidebar_label: FAQ
slug: /faq
description: Answers to the questions people ask most about installing, configuring and troubleshooting Flux.
---

# Frequently asked questions

The questions people ask most in GitHub issues. Search this page before opening an issue: most problems have a known fix.

## Getting started

### 1. What is Flux? Is it a config or dotfiles?
Flux is a **desktop shell**: the bar, launcher, notifications, widgets, lock screen, settings and so on, built on Quickshell. It runs on top of a Wayland compositor (**Hyprland, Niri, Sway, Mango or Umbriel**). Since v2 it is no longer a set of dotfiles. The installer places default compositor configs once, and after that the compositor's config belongs to you.
It does not run on KDE Plasma or GNOME, because it needs one of the compositors above.

### 2. Which distros are supported? What about Ubuntu or Debian?
- **Supported:** Arch Linux and Arch-based distros (CachyOS, EndeavourOS, Manjaro, Garuda, Artix; systemd and OpenRC), through the installer or the `flux` / `flux-git` AUR packages (see [Installation](/installation)).
- **Not supported:** every other distribution, including Debian, Ubuntu, Mint and Astra. Windows and macOS are not supported either.
- **New to Linux?** CachyOS is the easiest base.

### 3. How do I install it? Do I need to install Hyprland first?
No. The installer brings in the compositor you choose, Quickshell and everything else. Run this from any terminal or TTY:
```bash
curl -fsSL https://flux.oarpy.com/install | bash
```
If that URL doesn't work:
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/oarpy/flux/trunk/install/install.sh)"
```
GPU drivers are **not** installed for you. NVIDIA users need working drivers before installing, or Quickshell won't start.

### 4. I installed it and nothing changed. How do I start it?
- Reboot, then pick your compositor session (Hyprland, Niri, …) in the login manager.
- From inside a compositor, run `fluxd start` (with the **d**). `fluxsh start` is not a command.
- **Another shell already installed?** CachyOS ships Noctalia; other setups include Caelestia, Omarchy, DankMaterialShell and end-4. Remove that shell, or disable its autostart, **before** installing. Two shells running at once cause broken keybinds, double bars and unstyled notifications.
- **AUR or self-built package with your own compositor config:** add `fluxd start` to your compositor's autostart yourself.

### 5. What are the default keybinds?
These are the Hyprland defaults. Niri, Sway, Mango and Umbriel use the same keys where the compositor allows it.

| Keys | Action |
|---|---|
| Super + Enter | Terminal (kitty), floating in the middle of the screen |
| Super + Space | App launcher |
| Super + Shift + P | Launcher on the Packages tab |
| Super + Shift + N | Tasks |
| Super + Shift + B | Default web browser |
| Super + Shift + S | Screenshot of an area |
| Super + H | Settings |
| Super + / | Keybindings cheat sheet |
| Super + Q | Close window |
| Super + E / Super + F | Fily file manager / Firefox |
| Super + W | Wallpaper picker |
| Super + Escape | System panel: lock, sleep, reboot, power off |
| Super + N | Network (Wi-Fi + Bluetooth) |
| Super + V / Super + M | Volume / music and equalizer |
| Super + S / Super + C | Calendar / clipboard history |
| Super + A | Toggle bar auto-hide |
| Super + L | Lock screen |
| Super + R | Reload the shell |
| Super + 1…0 | Go to workspace |
| Super + Shift + 1…0 | Move window to workspace |
| Super + Shift + F / Super + Alt + F | Float / maximize window |
| Super + arrows / Ctrl + arrows / Shift + arrows (with Super) | Focus / move / resize |
| Print / Shift + Print | Screenshot a region / region with editor |
| Super + Print / Super + Shift + Print | Full screen / full screen with editor |

Older installs used Alt + F4 to close windows. **Reinstall** resets your binds to these defaults (see the update question below).

---

## "Where is the setting for…?" (compositor settings)

### 6. Where are the keybinds? How do I add my own?
Open **Settings → Keybindings**, or press **Super + /** for a cheat sheet. It lists every shortcut of your compositor and lets you add your own: pick a Flux action or type any command. Your shortcuts live in `~/.config/flux/keybinds.json` and are written to a separate `user-keybinds` file next to the compositor's own, so they survive updates **and** "Reinstall". See [Keybindings](/configure/keybindings).

To put something else on a key Flux already uses, add your shortcut on that key: it replaces Flux's bind (on Hyprland, Sway and Niri), and the change survives "Reinstall" too.

For anything else of your own (window rules, apps to start at login), use the compositor's user file: Flux loads it last and never replaces it, not even on "Reinstall".
- Hyprland: `~/.config/hypr/config/user.lua`
- Niri: `~/.config/niri/config/user.kdl`
- Sway: `~/.config/sway/configDir/user`
- Mango: `~/.config/mango/config/user.conf`
- Umbriel: `~/.config/umbriel/config/user.toml`

Edits to Flux's own files (`keybinds.lua`, `rules.lua`, `autostart.lua`…) survive updates but **not** "Reinstall".

### 7. How do I add a Russian (or any other) keyboard layout?
Hyprland: open `~/.config/hypr/config/settings.lua` and change the input block:
```lua
kb_layout  = "us,ru",
kb_options = "grp:alt_shift_toggle",
```
Save, and Hyprland reloads it (or run `hyprctl reload`). Niri uses `~/.config/niri/config/input.kdl`:
```kdl
xkb {
    layout "us,ru"
    options "grp:alt_shift_toggle"
}
```
- Pressing Alt+Shift with only one layout configured does nothing, because there is nothing to switch to.
- On AZERTY or other non-QWERTY keyboards, workspace binds may need keycodes (`code:10`…`code:19`).
- A layout-picker panel in the bar won't be added, because layouts are the compositor's job.

### 8. How do I change resolution, refresh rate (144/165/240 Hz), monitor position, the main monitor or scale?
Use your compositor config: `~/.config/hypr/config/monitors.lua` on Hyprland, `output.kdl` on Niri, `output` on Sway. GUI tools like **nwg-displays** or **hyprmod** can write these files for you.
- The Display/Monitors tab from v1 **won't return**.
- The shell's own UI scale is temporary and **resets after reboot** by design. Set a permanent scale on the monitor in the compositor config.
- Fractional scaling (e.g. 1.25) can break Discord screen sharing. That's a Wayland issue, and scale 1 fixes it.

### 9. Mouse/touchpad sensitivity, cursor theme, startup apps, special workspace, window blur?
All of these are compositor settings:
- **Sensitivity and touchpad:** the `input` section of `settings.lua` (`sensitivity = 0.3`, `natural_scroll`, …), or `input.kdl` on Niri.
- **Startup apps and services:** `autostart.lua` / `autostart.kdl`.
- **Cursor theme:** install a theme (e.g. Bibata), select it with `nwg-look`, and set `XCURSOR_THEME` / `HYPRCURSOR_THEME` in `env.lua`.
- **Blur and transparency of app windows:** compositor or app settings. Quickshell can only blur its own panels.
- **Terminal transparency:** `~/.config/kitty/kitty.conf`.

---

## Common problems

### 10. The terminal (kitty) opens floating, or fullscreen
Flux opens kitty floating in the middle of the screen, at half its width and height, on every compositor. To have it tile like other windows, turn floating off in your own compositor file, which Flux loads last. On Hyprland, in `~/.config/hypr/config/user.lua`:
```lua
hl.window_rule({ name = "kitty-tiled", match = { class = "^kitty$" }, float = false })
```
On niri, `open-floating false` in a `window-rule` for `^kitty$` in `config/user.kdl`; on sway, `for_window [app_id="^kitty$"] floating disable` in `configDir/user`.

If kitty instead opens fullscreen and covers other windows, that is kitty remembering its last size, not a Flux bug. Add this line to `~/.config/kitty/kitty.conf`:
```
remember_window_size no
```

### 11. Weather says offline / "--°", shows the wrong city, or asks for an API key
- No API key is needed. v2 uses Open-Meteo.
- Location is detected from your IP, so a VPN gives you the VPN's city. Set it by hand in **Settings → General → Location**, or with `fluxsh location_manual <lat> <lon>`.
- **Russia:** Open-Meteo is blocked there, so weather only works through a VPN.
- After 24 hours of failed updates the widget shows "--°". Debug with `~/.local/share/flux/src/scripts/weather.sh --getdata -v`.

### 12. How do I update? Will I lose my settings?
- **2.7.0 and newer:** updates arrive automatically and the shell asks you to restart. You can also run `fluxsh update` at any time. `fluxsh update rollback` returns to the previous version.
- **2.6.4 or older:** run the install command once more (choose **Update**) to move to the self-updating version.
- **AUR or self-built package:** update through your AUR helper or rebuild the package. The in-app updater only tells you a new version is out.
- **Update keeps** your settings and compositor configs. Config files are intentionally not overwritten.
- **Reinstall** deletes all Flux files and resets the compositor defaults (keybinds, layouts, monitors). Back up `~/.config/flux` and `~/.config/hypr` (or niri/…) first, and don't click it by accident.
- Restart (or reboot) after an update before reporting bugs. Many "it broke after the update" reports are fixed by a reboot.
- Edits to the shell's own QML files are wiped by updates. Run from a git checkout, or send a PR.

### 13. The installer fails with `syntax error near fi`, `get_telemetry_enabled: command not found`, `t: command not found`, a curl error or 504
- **The script errors above:** clear the cached installer and run it again:
  ```bash
  rm -rf ~/.cache/flux-installer
  ```
- **Can't connect to raw.githubusercontent.com / github :443 / curl errors:** your network is blocking GitHub (common in Russia and on public Wi-Fi). Use a VPN or another connection.
- **504 errors:** GitHub is having an outage. Try again later.
- **"Unable to lock database":** another pacman/yay is running. Let it finish.

### 14. Black screen, login loop, or only a cursor after install or update
- Switch to a TTY with **Ctrl + Alt + F3** (F1/F2 are usually the graphical session).
- **NVIDIA + SDDM login loop:** rerun the installer and choose the X11 greeter for SDDM, or skip SDDM. Check the logs with `journalctl -b -1 -u sddm`.
- **Only a cursor after 2.6 on NVIDIA:** start with OpenGL: `QSG_RHI_BACKEND=opengl fluxd start` (OpenGL is the default again in current versions, so updating also fixes it).
- **Quickshell won't start at all:** usually missing or broken GPU drivers. Flux doesn't install them.
- **Garbled text after updating to 2.7.0:** `rm ~/.local/state/flux/fonts_cache.txt`, then `fluxsh restart`.

### 15. Notifications look like plain blue boxes, show in the wrong place, or don't appear in the notification center. Waybar shows up.
Another notification daemon or bar is running: **mako, dunst, swaync, kdeconnect, Waybar**, or a leftover shell. Remove it from autostart or uninstall it, then reboot.
If `notify-send` shows nothing at all, check whether **Do not disturb** is on in the side panel.

### 16. App icons are missing or show as purple/black squares
Install an icon theme (e.g. `papirus-icon-theme`) and select it with `qt6ct` / `nwg-look`. Some command-line apps don't ship icons at all, and newly installed apps can need a shell restart before their icon appears. Missing symbols in the bar mean missing fonts: install `noto-fonts`, `noto-fonts-emoji` and `ttf-nerd-fonts-symbols-mono`.

### 17. GTK/Qt apps stay light and ignore my theme
- Use **Settings → Theme → App theming** (2.4.0+) and pick your apps. Light/dark mode is a switch in the theme settings (2.5.1+).
- Qt apps need `QT_QPA_PLATFORMTHEME=qt6ct`, which is already set in `env.lua`.
- Only kitty gets the wallpaper colors in the terminal.
- **Fastfetch:** edit `~/.config/fastfetch/config.jsonc`, not the generated `flux.jsonc`.
- **Always blue on dark wallpapers?** That's how matugen (Google's Material You algorithm) works. Pick an accent color by hand.

### 18. Bluetooth doesn't work / the Bluetooth button opens Wi-Fi
- **On desktops, Bluetooth lives inside the network popup (Super + N).** This is intended.
- The installer installs `bluez` and `bluez-utils`, enables the Bluetooth service and, the first time, lifts an `rfkill` soft block. On Artix the service comes from `bluez-openrc`, `bluez-dinit`, `bluez-runit` or `bluez-s6`; the installer warns when it is missing.
- If no devices appear anyway, Bluetooth isn't running on the system:
  ```bash
  sudo pacman -S bluez bluez-utils
  sudo systemctl enable --now bluetooth
  rfkill unblock bluetooth
  fluxsh restart
  ```
- **Pairing doesn't stick:** pair and trust the device once with `bluetoothctl` (`pair`, `trust`, `connect`).
- **Connected but no sound:** select the headphones as the output device in the volume popup (Super + V).
- **To unpair:** hold right-click on the device card.

### 19. Bluetooth works, but the Bluetooth section is missing from the network popup
Quickshell connects to BlueZ only once, when the shell starts. If `bluetoothd` starts later than the shell (common at boot), or restarts while the shell is running, the Bluetooth section stays missing until the shell restarts. A fix that makes Quickshell reconnect to BlueZ automatically is waiting to be merged upstream ([quickshell#1588](https://github.com/quickshell-mirror/quickshell/pull/1588)).
Until then, restart the shell once Bluetooth is up:
```bash
fluxsh restart
```
Make sure the service starts at boot (`sudo systemctl enable bluetooth`) so it is usually ready before the shell.

### 20. The brightness slider does nothing
Laptops use `brightnessctl`. External monitors need DDC: install `ddcutil` and load the `i2c-dev` module. On some hybrid-GPU laptops the backlight also needs a kernel parameter (e.g. `acpi_backlight=native`).

### 21. Why does it use so much RAM / CPU / battery?
- **RAM:** the shell itself uses about 600–800 MB, and up to ~1 GB is normal. It preloads widgets so they open instantly, and Quickshell alone starts at ~300 MB.
- **On weak hardware or a laptop:** switch Liquid glass to normal blur (or off) in **Settings → Theme**, and turn off Christmas decorations.
- **Everything laggy right after an update:** reboot first.
- **When reporting, include:** `ps -o rss,pcpu -p $(pgrep -x quickshell)`.
- **Low FPS in games:** almost always GPU drivers or a hybrid-GPU setup, not the shell.

### 22. In games the cursor hits the screen edge and a panel with notes/drawing opens, or focus jumps away
- That edge panel is **Quickactions**. Turn it off in **Settings → General → Quickactions**.
- If a notification drags you to another app's workspace, set `focus_on_activate = false` in `settings.lua`. It's the default in new installs, but older configs may still have `true`.

### 23. The power menu buttons (shutdown, reboot, sleep) don't do anything
**Press and hold** the button until it fills up. This prevents accidental shutdowns.

---

## Customization

### 24. How do I add my own wallpapers or video wallpapers?
- **Adding wallpapers:** drop images or **.mp4** files into `~/Pictures/Wallpapers`, or point **Settings → Wallpaper** at another folder. Open the picker with Super + W.
- **Localized Pictures folder** (e.g. "Изображения"): select that folder in Settings.
- **The picker stays open after choosing:** that's intended. Press **Esc** to close it.
- **Different wallpaper per monitor:** supported.
- **Where to find wallpapers:** the picker's **Wallhalla** tab, the built-in Wallhaven search (2.6.0+), motionbgs.com, moewalls.com.
- **Picker shows a solid color instead of the image:** the core is out of date. Update Flux.

### 25. Desktop widgets and presets
- **Edit widgets:** right-click the desktop, or open **Settings → Display → widget redactor**. To show a GIF, add an Image widget and choose the GIF.
- **Presets:** saved layouts with everything included (widgets, bar, theme, wallpaper, lock screen). Browse and share them at **flux.oarpy.com/presets**.
- **"Install" link does nothing:** update to the latest version first. The `flux://` link handler only exists in recent versions.

### 26. Screenshots and screen recording
- **Screenshots:** Print = region, Shift + Print = region with editor, Super + Print = full screen.
- **Recording:** open the screenshot tool and switch it to **record**. Microphone and system audio go into one track.
- **OCR:** text recognition is in the screenshot editor.

### 27. Equalizer, flux-audio and EasyEffects
- Since 2.3.2 the equalizer runs on [**flux-audio**](/audio), which replaced EasyEffects. Your EasyEffects setup is left untouched.
- **Don't run EasyEffects/PulseEffects at the same time.** They compete for the audio stream. To use them instead, run `flux-audio ctl quit` and select their output as the default.
- flux-audio can't be removed, because the bar and music equalizers depend on it.
- **"Adapting…" on the dynamic EQ:** it is tuning itself to what's playing.

### 28. Bar, dock and clock questions
- **Bar on only some monitors:** Settings → Bar → Monitors.
- **Bar isn't centered:** enable **Center by edges**.
- **Dock missing:** enable it in Settings → Dock. Auto-hide is there too, and 2.7.2 adds a dock on the bar.
- **12-hour clock:** Settings → Bar → Time format, e.g. `hh:mm AP`. The weather times follow it.
- **Hide the media module when nothing plays:** this is a setting in the module's options.

### 29. Profile picture and fingerprint unlock
- **Profile picture:** `ln -sf /path/to/photo.png ~/.face.icon`
- **Fingerprint:** set up `fprintd`, enroll with `fprintd-enroll`, then enable it in the lock screen settings. `NoSuchDevice` means Linux doesn't support your reader.

### 30. How do I switch from Hyprland to Niri (or another compositor)?
Run the installer again and select Niri. Flux works the same everywhere; only the compositor differs. Then choose the Niri session at login.

---

## About the project

### 31. How do I uninstall it?
The installer menu has an **Uninstall** option. To simply go back to KDE/GNOME, log out and pick that session in your login manager. Flux only runs inside its own compositor session.

### 32. What does telemetry collect? Can I turn it off?
- **Daily ping:** once a day the shell sends one **empty** request that only increments a counter. It carries no ID, version or system info. Turn it off in **Settings → General → Daily ping**.
- **Installer report:** the installer and updates report version, distro, compositor and hardware model, plus any failed packages, so broken installs can be found. Turn it off with **Anonymous telemetry** in the installer menu.
- Full details: [Telemetry](/telemetry).

### 33. Will you add a keybind editor, display settings, VPN toggle, AI chat, support for other distros, your own distro…?
No. Keybinds, monitors, keyboard and input belong to the compositor. A VPN toggle, AI assistant widget, own distro and distros other than Arch and its derivatives are out of scope. **Plugins** are planned, and niche features will be able to live there.

### 34. Where do I report bugs, suggest features or contribute?
- **Bugs:** open an issue with the [bug report form](https://github.com/oarpy/flux/issues/new?template=bug_report.yml). Fill in every field: your version (`fluxsh -V`), distro, compositor, GPU, exact steps, and logs from running `fluxd start` in a terminal. Reports without these details usually can't be fixed.
- **Community:** **r/flux**. There's no Discord.
- **PRs:** welcome, but keep them small and focused. Translations are a single `src/assets/languages/<code>.json` file.
- **Reusing the design:** allowed under AGPL-3.0, with credit.
