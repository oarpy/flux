### 0.2.0

- chore(release): 0.2.0
- feat(update): bring the Bento login theme to existing installs
- feat(guide): Bento hides the bar and launcher options it overrides
- feat(theme): inputs take a fill that stands out on a Bento tile
- feat(theme): Bento clipboard, tasks, quick actions, OSD, keybinds and screenshot
- feat(theme): Bento network, sound, music, calendar and notifications
- feat(theme): Bento Settings
- feat(theme): Bento dock, desktop widgets and wallpaper selector
- feat(theme): Bento lock screen and login screen
- feat(theme): Bento's launcher side column and system panel header
- feat(syspanel): Bento shows CPU, RAM, GPU and temperature tiles
- feat(theme): Bento lays out the bar, launcher and system panel as tiles
- fix(syspanel): the selected power profile uses the theme accent
- fix(switch): a gap between the icon and the label of each option
- feat(theme): a Bento interface style to choose in Settings
- feat(compositors): the terminal opens floating in the middle of the screen
- fix(aur): sha256 of the 0.1.3 source tarball

### 0.1.3

- chore(release): 0.1.3
- feat(keybinds): new defaults for the launcher, tasks, browser and screenshots
- feat(cli): open the launcher on a tab, and the default browser
- feat(installer): Bash comes with oh-my-bash and zsh-style autosuggestions
- feat(theme): a 2 px border around the active window in the wallpaper's color
- feat(agents): AI agents learn Flux through a flux-shell skill
- fix(sddm): presets carry new wallpapers to the login screen; keep /var/lib/flux readable
- feat(sddm): bring existing installs onto the synced login screen
- feat(installer): login screen matches the first wallpaper from the first boot
- feat(sddm): keep the login screen in step with the shell theme
- feat(sddm): theme takes the wallpaper and palette from Flux
- feat(sddm): sync script for the login screen wallpaper and palette
- feat(update): give older installs the user config file
- feat(compositors): a config file of your own that a reinstall keeps
- feat(keybinds): a shortcut of your own can replace one of flux's
- chore(git): commit-msg hook that rejects AI attribution
- feat(kitty): thin beam cursor and default cell height
- fix(aur): sha256 of the 0.1.2 source tarball

### 0.1.2

- chore(release): 0.1.2
- feat(updater): tell every machine about a new release within minutes
- feat(theme): OpenCode and Claude Desktop follow the wallpaper
- feat(installer): Zen picked in the installer gets live colors
- fix(aur): sha256 of the 0.1.1 source tarball

### 0.1.1

- chore(release): 0.1.1
- fix(keybinds): declare the keybinds components in a qmldir
- feat(installer): run inside a chroot before the first boot
- feat(installer): Zen comes with Bitwarden and opens in the wallpaper's colors
- fix(installer): never wait for a system service to start
- fix(installer): no glob expansion in FLUX_COMPOSITORS; isolate its test
- test(installer): FLUX_OPTIONAL_PKGS preselects apps in the TUI
- feat(installer): choose the compositor with FLUX_COMPOSITORS
- fix(sway): include the modular files from configDir/
- feat(keybinds): list, search and add keybindings
- feat: run on flux-core, flux-audio and flux-gamma
- chore(installer): pin fily 0.1.0
- feat(installer): install fily instead of Ski
- feat(installer): download one Wallhalla wallpaper instead of a pack
- feat(wallpaper): browse Wallhalla wallpapers from the picker
- feat(installer): offer AI coding agents with Engram memory
- feat(theme): turn the Bash prompt on by default
- feat(theme): add a Bash prompt in the palette's colors
- feat(hyprland): keep Zen's picture-in-picture floating on every workspace
- fix(launcher): show emojis in the emoji tab
- fix(notifications): focus the sender's window when a notification is clicked
- fix(todo): open the panel from fluxsh msg toggle todo
- fix(installer): run the flux-todo step from the TUI
- feat(todo): add a task list panel backed by flux-todo
- feat(settings): monitor modes, VRR and HDR in Display, applied live with Keep or Revert
- feat(launcher): add a Packages tab to search and install packages
- fix(installer): restore the running kernel's modules after an upgrade
- fix(installer): ask for a reboot when the upgrade replaced the kernel
- feat(installer): turn on Zen's theming when Zen is picked
- fix(installer): download the external components from ilyamiro
- feat(site): serve the site and installer from flux.oarpy.com
- fix(installer): enable Bluetooth, not just install it
- feat(theme): match Zen Browser to the palette, with optional live colors
- fix(installer): start SDDM after the install, not in the middle of it
- fix(installer): size columns to their content
- feat(installer): use the prebuilt Artcraft packages
- feat(installer): offer the Artcraft office apps instead of LibreOffice
- feat(installer): optional apps in the package overview

### 0.1.0

- chore(release): 0.1.0
- chore: remove the Ko-fi and Telegram links
- chore(i18n): drop Nix and non-Arch installer strings
- refactor(cli): rename the flux command to fluxsh
- feat(installer): Arch-only installer with a new terminal UI
- fix(aur): declare the conflict with fluxcd over /usr/bin/flux
- refactor(brand): drop the unused festive logo builder
- feat(website): write the wordmark in the hero
- feat(intro): write the wordmark instead of filling the old logo
- feat(brand): new FLUX identity
- fix(presets-worker): use origins for CORS and a separate site URL
- chore: drop NixOS and non-Arch support outside the installer
- feat(widgets): replace the snake animation with flux lines
- build: pin library versions in install/requirements.json
- chore: import serpantinum sources as flux
