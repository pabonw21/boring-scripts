# boring-scripts

### a bunch of scripts you are never gonna need

## Scripts

### `clean-snap.sh`

Completely removes Snap from Ubuntu/Debian-based systems, replaces it with Flatpak + Flathub, and asks for confirmation before rebooting.

**What it does:**
1. **Uninstalls Snap packages** — Removes installed snaps (applications, extensions, runtimes, and base snaps) and safely cleans up any residual snaps if the `snap` command is present.
2. **Stops and disables `snapd` services** — Disables `snapd.service`, `snapd.socket`, and `snapd.seeded.service`.
3. **Purges `snapd` from APT** — Checks which Snap-related APT packages (`snapd`, `gnome-software-plugin-snap`, `ubuntu-core-launcher`) are present via `dpkg-query` before purging them, then runs `apt-get autoremove --purge`.
4. **Blocks `snapd` reinstallation** — Adds an APT pin in `/etc/apt/preferences.d/nosnap.pref` with `Pin-Priority: -10`.
5. **Removes residual directories** — Cleans `/snap`, `/var/snap`, `/var/lib/snapd`, `/var/cache/snapd`, `/usr/lib/snapd`, `/root/snap`, and user `snap`/`.snap` directories under `/home/*`.
6. **Installs Flatpak and configures Flathub** — Updates APT repositories, installs `flatpak`, and adds the Flathub remote (`https://dl.flathub.org/repo/flathub.flatpakrepo`).
7. **Prompts for reboot** — Asks for confirmation (`[y/N]`) and runs `systemctl reboot` if approved so Flatpak apps appear in the application menu.

**Usage:**
```bash
sudo ./clean-snap.sh
```

---

### `arch-gnome-tuning.sh`

Tunes a fresh Arch Linux + GNOME installation with a minimalist baseline, AUR support (`yay`), GNOME Shell extensions, Zsh + Oh My Zsh, and Google Antigravity CLI (`agy`).

**What it does (in execution order):**
1. Marks protected packages (such as `flatpak`) as explicitly installed before cleanup.
2. Removes extra preinstalled GNOME and utility packages while keeping core apps (`gnome-text-editor`, `loupe`, `papers`, `showtime`, `decibels`, `gnome-console`, `nautilus`, `gnome-control-center`, `vim`).
3. Configures CUPS for on-demand socket activation (`cups.socket`) with the web interface disabled.
4. Installs all required official Arch packages in a single `pacman -Syu --needed` pass (`base-devel`, `git`, `curl`, `zsh`, `gnome-shell-extension-dash-to-panel`, `gnome-shell-extension-appindicator`).
5. Hides unwanted `.desktop` icons (`qv4l2`, `qvidcap`, `lstopo`, `cups`, `vim`) from the application menu with `NoDisplay=true`.
6. Builds and installs `yay-bin` from the AUR.
7. Enables **Dash to Panel** and **AppIndicator / KStatusNotifierItem Support** in GNOME Shell.
8. Restores embedded **Dash to Panel** settings to `/org/gnome/shell/extensions/dash-to-panel/` via `dconf load`.
9. Installs **Oh My Zsh** (unattended) and sets **Zsh** as the default login shell.
10. Installs **Google Antigravity CLI** (`agy`) via the official installer (`https://antigravity.google/cli/install.sh`).

**Usage:**
```bash
./arch-gnome-tuning.sh            # Apply changes
./arch-gnome-tuning.sh --dry-run  # Preview actions without modifying the system
```
