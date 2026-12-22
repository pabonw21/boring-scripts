#!/usr/bin/env bash
# ==============================================================================
# arch-gnome-tuning.sh
# Tunes a fresh Arch Linux + GNOME installation with a minimalist baseline,
# AUR support (yay), GNOME Shell extensions, Zsh + Oh My Zsh, and Antigravity CLI (agy).
#
# Applications KEPT in the environment:
#   - gnome-text-editor      (Text Editor)
#   - loupe                  (Image Viewer)
#   - papers                 (Document / PDF Viewer)
#   - showtime               (Video Player)
#   - decibels               (Audio Player)
#   - gnome-console          (Terminal)
#   - nautilus               (Files - required by GNOME)
#   - gnome-control-center   (Settings - includes native Printers panel)
#   - cups                   (On-demand printing daemon; web UI & menu icon hidden)
#   - v4l-utils              (Multimedia dependency; menu icons hidden)
#   - hwloc                  (Dependency of flatpak/appstream; menu icon hidden)
#   - vim                    (CLI text editor; menu icon hidden)
#   - flatpak                (Marked explicit so removing malcontent preserves it)
#
# Execution phases (optimal order):
#   Phase 1 - Cleanup & system baseline (local):
#     1. Protect dependency packages (flatpak) before removal.
#     2. Remove unwanted preinstalled packages (pacman -Rns).
#     3. Configure CUPS for on-demand socket activation (web UI disabled).
#   Phase 2 - Official Arch repository packages (single pacman -Syu --needed):
#     4. Install base-devel, git, curl, zsh, Dash to Panel, and AppIndicator.
#     5. Hide unwanted .desktop menu icons (NoDisplay=true).
#   Phase 3 - AUR:
#     6. Build and install yay (via yay-bin).
#   Phase 4 - User environment:
#     7. Enable GNOME Shell extensions (Dash to Panel & AppIndicator).
#     8. Restore embedded Dash to Panel settings via dconf.
#     9. Install Oh My Zsh (unattended) and set Zsh as the default login shell.
#    10. Install Google Antigravity CLI (agy).
#
# Usage:
#   ./arch-gnome-tuning.sh            # Apply changes (pacman asks for confirmation)
#   ./arch-gnome-tuning.sh --dry-run  # Preview actions without modifying the system
# ==============================================================================

set -euo pipefail

AUR_TMP_DIR=""
cleanup() {
    if [[ -n "$AUR_TMP_DIR" && -d "$AUR_TMP_DIR" ]]; then
        rm -rf "$AUR_TMP_DIR"
    fi
}
trap cleanup EXIT

DRY_RUN=false
if [[ "${1:-}" == "--dry-run" || "${1:-}" == "-n" ]]; then
    DRY_RUN=true
elif [[ -n "${1:-}" ]]; then
    echo "Usage: $0 [--dry-run | -n]" >&2
    exit 1
fi

if [[ "$EUID" -eq 0 ]]; then
    echo "Error: run this script as your regular user (without sudo)." >&2
    echo "The script will invoke sudo only when required (pacman, CUPS, and chsh)." >&2
    exit 1
fi

if ! command -v pacman &>/dev/null; then
    echo "Error: pacman is not available. This script is intended for Arch Linux only." >&2
    exit 1
fi

# Native application menu packages (and non-essential companions) to remove.
# Does NOT include core GNOME components, CUPS printing support, or vim.
REMOVE_PKGS=(
    baobab
    epiphany
    gnome-calculator
    gnome-calendar
    gnome-characters
    gnome-clocks
    gnome-connections
    gnome-contacts
    gnome-disk-utility
    gnome-font-viewer
    gnome-logs
    gnome-maps
    gnome-music
    gnome-software
    gnome-system-monitor
    gnome-tour
    gnome-tweaks
    gnome-weather
    htop
    malcontent
    simple-scan
    snapshot
    system-config-printer
    yelp
    gnome-user-docs
    nm-connection-editor
    network-manager-applet
)

# Packages initially pulled in as dependencies that must NOT be removed by -Rns.
# (On Arch GNOME, 'flatpak' is typically installed as a dependency of 'malcontent'.)
PROTECTED_PKGS=(
    flatpak
)

# Official Arch repository packages installed in a single pacman -Syu --needed pass.
INSTALL_REPO_PKGS=(
    # AUR build prerequisites
    base-devel
    git
    # Shell & CLI prerequisites
    curl
    zsh
    # GNOME Shell extensions
    gnome-shell-extension-dash-to-panel
    gnome-shell-extension-appindicator
)

# AUR package name for yay ('yay-bin' installs the prebuilt binary without Go;
# switch to 'yay' if you prefer compiling from source).
YAY_PKG="yay-bin"

# GNOME Shell extension UUIDs to enable.
GNOME_EXTENSION_UUIDS=(
    dash-to-panel@jderose9.github.com
    appindicatorsupport@rgcjonas.gmail.com
)

# Embedded Dash to Panel settings (dconf dump format).
# Refresh with: dconf dump /org/gnome/shell/extensions/dash-to-panel/
DASH_TO_PANEL_DCONF_PATH="/org/gnome/shell/extensions/dash-to-panel/"
read -r -d '' DASH_TO_PANEL_DCONF <<'EOF' || true
[/]
animate-appicon-hover-animation-extent={'RIPPLE': 4, 'PLANK': 4, 'SIMPLE': 1}
dot-position='BOTTOM'
extension-version=74
group-apps=false
group-apps-label-font-size=14
group-apps-use-launchers=true
hide-overview-on-startup=false
hotkeys-overlay-combo='TEMPORARILY'
isolate-monitors=false
multi-monitors=false
panel-anchors='{"GSM-0x0009742b":"MIDDLE","AUO-0x00000000":"MIDDLE"}'
panel-element-positions='{}'
panel-element-positions-monitors-sync=false
panel-lengths='{}'
panel-positions='{}'
panel-sizes='{"AUO-0x00000000":32}'
prefs-opened=false
show-running-apps=true
showdesktop-button-width=21
window-preview-title-position='TOP'
EOF

# System dependency / web-launcher / CLI desktop entries to hide from the app menu
# without uninstalling their underlying packages.
HIDE_DESKTOP_FILES=(
    qv4l2.desktop
    qvidcap.desktop
    lstopo.desktop
    cups.desktop
    vim.desktop
)

# Official Oh My Zsh installer URL.
OMZ_INSTALL_URL="https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh"

# Official Google Antigravity CLI (agy) installer URL.
AGY_INSTALL_URL="https://antigravity.google/cli/install.sh"

# ------------------------------------------------------------------------------
# Phase 1: Cleanup & system baseline
# ------------------------------------------------------------------------------

protect_dependency_packages() {
    echo "==> [1/10] Protecting packages that must not be removed as orphan dependencies..."
    TO_PROTECT=()
    for pkg in "${PROTECTED_PKGS[@]}"; do
        if pacman -Qdq "$pkg" &>/dev/null; then
            TO_PROTECT+=("$pkg")
        fi
    done

    if [[ "${#TO_PROTECT[@]}" -gt 0 ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo "[DRY-RUN] Would mark as explicitly installed (pacman -D --asexplicit): ${TO_PROTECT[*]}"
        else
            sudo pacman -D --asexplicit "${TO_PROTECT[@]}"
        fi
    else
        echo "  - No protected packages need to be remarked (already explicit or not installed)."
    fi
}

remove_bloat_packages() {
    echo
    echo "==> [2/10] Checking installed packages to remove..."
    local installed_to_remove=()
    for pkg in "${REMOVE_PKGS[@]}"; do
        if pacman -Qq "$pkg" &>/dev/null; then
            installed_to_remove+=("$pkg")
        fi
    done

    if [[ "${#installed_to_remove[@]}" -eq 0 ]]; then
        echo "  - No removable packages are currently installed."
        return
    fi

    echo "Found ${#installed_to_remove[@]} installed packages to remove:"
    printf '  - %s\n' "${installed_to_remove[@]}"
    echo

    echo "==> Verifying dependency integrity with pacman..."
    local preview
    if ! preview="$(LC_ALL=C pacman -Rs --print "${installed_to_remove[@]}" 2>&1)"; then
        echo "Error: dependency conflict detected. No changes were made:" >&2
        echo "$preview" >&2
        exit 1
    fi

    local total_removed
    total_removed="$(printf '%s\n' "$preview" | grep -c . || true)"
    echo "Dependency check passed: $total_removed packages total (including orphan dependencies)."

    if [[ "$DRY_RUN" == true ]]; then
        echo
        if [[ "${#TO_PROTECT[@]}" -gt 0 ]]; then
            echo "[DRY-RUN] Note: in a real run, ${TO_PROTECT[*]} and their dependencies will NOT"
            echo "          be removed because they are marked with 'pacman -D --asexplicit' first."
        fi
        echo "[DRY-RUN] Packages that would be removed by 'pacman -Rns':"
        printf '%s\n' "$preview" | sed 's/^/  /'
    else
        echo
        echo "==> Removing packages with pacman -Rns..."
        sudo pacman -Rns "${installed_to_remove[@]}"
    fi
}

configure_cups_on_demand() {
    echo
    echo "==> [3/10] Configuring CUPS for on-demand local printing (web interface disabled)..."
    if ! pacman -Qq cups &>/dev/null; then
        echo "  - Package 'cups' is not installed; skipping CUPS configuration."
        return
    fi

    if [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would set 'WebInterface No' in /etc/cups/cupsd.conf"
        echo "[DRY-RUN] Would disable cups.service and enable cups.socket (on-demand activation)"
        return
    fi

    if sudo test -f /etc/cups/cupsd.conf; then
        if sudo grep -qiE '^\s*#?\s*WebInterface\b' /etc/cups/cupsd.conf; then
            sudo sed -i -E 's/^\s*#?\s*WebInterface\b.*/WebInterface No/I' /etc/cups/cupsd.conf
        else
            printf '\nWebInterface No\n' | sudo tee -a /etc/cups/cupsd.conf >/dev/null
        fi
        echo "  - Disabled CUPS web interface in /etc/cups/cupsd.conf (WebInterface No)"
    fi

    sudo systemctl disable --now cups.service 2>/dev/null || true
    sudo systemctl enable --now cups.socket
    echo "  - Configured CUPS for on-demand activation via cups.socket"
}

# ------------------------------------------------------------------------------
# Phase 2: Official Arch repository packages & menu entries
# ------------------------------------------------------------------------------

install_official_packages() {
    echo
    echo "==> [4/10] Installing official repository packages (AUR tools, Zsh, GNOME extensions)..."
    local missing_pkgs=()
    for pkg in "${INSTALL_REPO_PKGS[@]}"; do
        if ! pacman -Qq "$pkg" &>/dev/null; then
            missing_pkgs+=("$pkg")
        fi
    done

    if [[ "${#missing_pkgs[@]}" -eq 0 ]]; then
        echo "  - All official repository packages are already installed."
        return
    fi

    if [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would install packages with 'sudo pacman -Syu --needed ${missing_pkgs[*]}'"
    else
        echo "  - Installing: ${missing_pkgs[*]}"
        sudo pacman -Syu --needed "${missing_pkgs[@]}"
    fi
}

hide_unwanted_menu_icons() {
    echo
    echo "==> [5/10] Hiding unwanted menu entries (v4l-utils, hwloc, CUPS web shortcut, and vim)..."
    local local_apps_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

    if [[ "$DRY_RUN" == true ]]; then
        for file in "${HIDE_DESKTOP_FILES[@]}"; do
            if [[ -f "/usr/share/applications/$file" ]]; then
                echo "[DRY-RUN] Would hide: $local_apps_dir/$file (NoDisplay=true)"
            fi
        done
        return
    fi

    mkdir -p "$local_apps_dir"
    for file in "${HIDE_DESKTOP_FILES[@]}"; do
        local src="/usr/share/applications/$file"
        local dst="$local_apps_dir/$file"
        if [[ -f "$src" ]]; then
            awk '
                /^NoDisplay=/ { next }
                { print }
                /^\[Desktop Entry\]$/ { print "NoDisplay=true" }
            ' "$src" > "$dst"
            echo "  - Hidden: $file"
        fi
    done

    if command -v update-desktop-database &>/dev/null; then
        update-desktop-database "$local_apps_dir" 2>/dev/null || true
    fi
}

# ------------------------------------------------------------------------------
# Phase 3: AUR helper (yay)
# ------------------------------------------------------------------------------

install_yay() {
    echo
    echo "==> [6/10] Installing AUR helper (${YAY_PKG})..."
    if command -v yay &>/dev/null; then
        echo "  - yay is already installed ($(yay --version | head -n 1))."
        return
    fi

    local aur_url="https://aur.archlinux.org/${YAY_PKG}.git"
    if [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would clone $aur_url into a temporary directory and run 'makepkg -si'"
    else
        AUR_TMP_DIR="$(mktemp -d)"
        echo "  - Cloning ${YAY_PKG} from the AUR..."
        git clone --depth=1 "$aur_url" "$AUR_TMP_DIR/$YAY_PKG"
        echo "  - Building and installing ${YAY_PKG} with makepkg -si..."
        (
            cd "$AUR_TMP_DIR/$YAY_PKG"
            makepkg -si
        )
        echo "  - yay installed successfully."
    fi
}

# ------------------------------------------------------------------------------
# Phase 4: User environment (GNOME extensions, Oh My Zsh, agy CLI)
# ------------------------------------------------------------------------------

enable_gnome_extension_via_gsettings() {
    local target_uuid="$1"
    local current_raw
    current_raw="$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null || printf '@as []')"

    local -a enabled_uuids=()
    local item
    local already_enabled=false
    while IFS= read -r item; do
        [[ -z "$item" ]] && continue
        enabled_uuids+=("$item")
        if [[ "$item" == "$target_uuid" ]]; then
            already_enabled=true
        fi
    done < <(printf '%s\n' "$current_raw" | grep -oE "'[^']+'" | tr -d "'" || true)

    local changed=false
    if [[ "$already_enabled" == false ]]; then
        enabled_uuids+=("$target_uuid")
        local formatted="["
        local i
        for i in "${!enabled_uuids[@]}"; do
            [[ "$i" -gt 0 ]] && formatted+=", "
            formatted+="'${enabled_uuids[$i]}'"
        done
        formatted+="]"
        gsettings set org.gnome.shell enabled-extensions "$formatted"
        changed=true
    fi

    # Also ensure the extension is not listed in disabled-extensions.
    local disabled_raw
    disabled_raw="$(gsettings get org.gnome.shell disabled-extensions 2>/dev/null || printf '@as []')"
    local -a disabled_uuids=()
    local was_disabled=false
    while IFS= read -r item; do
        [[ -z "$item" ]] && continue
        if [[ "$item" == "$target_uuid" ]]; then
            was_disabled=true
        else
            disabled_uuids+=("$item")
        fi
    done < <(printf '%s\n' "$disabled_raw" | grep -oE "'[^']+'" | tr -d "'" || true)

    if [[ "$was_disabled" == true ]]; then
        if [[ "${#disabled_uuids[@]}" -eq 0 ]]; then
            gsettings set org.gnome.shell disabled-extensions "@as []"
        else
            local formatted_disabled="["
            local i
            for i in "${!disabled_uuids[@]}"; do
                [[ "$i" -gt 0 ]] && formatted_disabled+=", "
                formatted_disabled+="'${disabled_uuids[$i]}'"
            done
            formatted_disabled+="]"
            gsettings set org.gnome.shell disabled-extensions "$formatted_disabled"
        fi
        changed=true
    fi

    if [[ "$changed" == true ]]; then
        echo "  - Enabled via gsettings (will activate after logging out and back in): $target_uuid"
    else
        echo "  - Already enabled in gsettings: $target_uuid"
    fi
}

enable_gnome_extensions() {
    echo
    echo "==> [7/10] Enabling GNOME Shell extensions (Dash to Panel & AppIndicator)..."
    if ! command -v gsettings &>/dev/null; then
        echo "  - gsettings not found; skipping automatic extension activation."
        return
    fi

    if ! gsettings list-schemas 2>/dev/null | grep -qx 'org.gnome.shell'; then
        echo "  - GNOME Shell GSettings schema not found; skipping automatic extension activation."
        return
    fi

    if [[ "$DRY_RUN" == true ]]; then
        local current_enabled
        current_enabled="$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null || printf '@as []')"
        for uuid in "${GNOME_EXTENSION_UUIDS[@]}"; do
            if printf '%s\n' "$current_enabled" | grep -Fq "'$uuid'"; then
                echo "  - Already enabled: $uuid"
            else
                echo "[DRY-RUN] Would enable GNOME extension: $uuid"
            fi
        done
        return
    fi

    if ! gsettings set org.gnome.shell disable-user-extensions false 2>/dev/null; then
        echo "  - Warning: could not write to dconf (no active desktop D-Bus session)."
        echo "    Enable the extensions manually after logging into GNOME:"
        for uuid in "${GNOME_EXTENSION_UUIDS[@]}"; do
            echo "      gnome-extensions enable $uuid"
        done
        return
    fi

    for uuid in "${GNOME_EXTENSION_UUIDS[@]}"; do
        if command -v gnome-extensions &>/dev/null && gnome-extensions enable "$uuid" &>/dev/null; then
            echo "  - Enabled: $uuid"
        else
            # On Wayland, newly installed system extensions are not visible to the
            # running GNOME Shell until re-login; pre-enable them via gsettings.
            enable_gnome_extension_via_gsettings "$uuid"
        fi
    done
}

restore_dash_to_panel_settings() {
    echo
    echo "==> [8/10] Restoring Dash to Panel settings..."
    if ! command -v dconf &>/dev/null; then
        echo "  - dconf not found; skipping Dash to Panel configuration restore."
        return
    fi

    if [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would restore embedded Dash to Panel settings to $DASH_TO_PANEL_DCONF_PATH via 'dconf load'"
        return
    fi

    if printf '%s\n' "$DASH_TO_PANEL_DCONF" | dconf load "$DASH_TO_PANEL_DCONF_PATH" 2>/dev/null; then
        echo "  - Restored Dash to Panel settings to $DASH_TO_PANEL_DCONF_PATH"
    else
        echo "  - Warning: could not write to dconf (no active desktop D-Bus session)."
        echo "    Re-run this script from a GNOME session to apply Dash to Panel settings."
    fi
}

install_oh_my_zsh_and_set_shell() {
    echo
    echo "==> [9/10] Installing Oh My Zsh and configuring Zsh as the default shell..."
    local omz_dir="${ZSH:-$HOME/.oh-my-zsh}"
    if [[ -d "$omz_dir" ]]; then
        echo "  - Oh My Zsh is already installed ($omz_dir)."
    elif [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would install Oh My Zsh into $omz_dir from $OMZ_INSTALL_URL"
    else
        echo "  - Installing Oh My Zsh into $omz_dir..."
        local omz_installer
        omz_installer="$(curl -fsSL "$OMZ_INSTALL_URL")"
        RUNZSH=no CHSH=no ZSH="$omz_dir" sh -c "$omz_installer" "" --unattended
        echo "  - Oh My Zsh installed successfully."
    fi

    local zsh_path
    zsh_path="$(command -v zsh || printf '/usr/bin/zsh')"
    local current_shell
    current_shell="$(getent passwd "$USER" | cut -d: -f7 || printf '%s' "${SHELL:-}")"

    if [[ "$current_shell" == "$zsh_path" ]]; then
        echo "  - Default login shell is already $zsh_path."
    elif [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would change default login shell for $USER to $zsh_path (sudo chsh -s $zsh_path $USER)"
    else
        echo "  - Changing default login shell for $USER to $zsh_path..."
        sudo chsh -s "$zsh_path" "$USER"
        echo "  - Default login shell updated to $zsh_path."
    fi
}

install_agy_cli() {
    echo
    echo "==> [10/10] Installing Google Antigravity CLI (agy)..."
    local agy_bin=""
    if command -v agy &>/dev/null; then
        agy_bin="$(command -v agy)"
    elif [[ -x "$HOME/.local/bin/agy" ]]; then
        agy_bin="$HOME/.local/bin/agy"
    fi

    if [[ -n "$agy_bin" ]]; then
        local agy_version
        agy_version="$("$agy_bin" --version 2>/dev/null | head -n 1 || true)"
        if [[ -n "$agy_version" ]]; then
            echo "  - Antigravity CLI (agy) is already installed ($agy_version)."
        else
            echo "  - Antigravity CLI (agy) is already installed ($agy_bin)."
        fi
        return
    fi

    if [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would install Antigravity CLI (agy) from $AGY_INSTALL_URL"
    else
        echo "  - Downloading and running the official Antigravity CLI installer..."
        curl -fsSL "$AGY_INSTALL_URL" | bash
        echo "  - Antigravity CLI (agy) installed successfully."
    fi
}

main() {
    TO_PROTECT=()

    # Phase 1: Cleanup & system baseline
    protect_dependency_packages
    remove_bloat_packages
    configure_cups_on_demand

    # Phase 2: Official repository packages & menu entries
    install_official_packages
    hide_unwanted_menu_icons

    # Phase 3: AUR
    install_yay

    # Phase 4: User environment
    enable_gnome_extensions
    restore_dash_to_panel_settings
    install_oh_my_zsh_and_set_shell
    install_agy_cli

    echo
    if [[ "$DRY_RUN" == true ]]; then
        echo "==> Dry run completed. No changes were made to the system."
    else
        echo "==> GNOME tuning (minimalist layer, AUR/yay, extensions, Zsh + Oh My Zsh, and agy CLI) applied successfully."
        echo "Note: manage your local printers from GNOME Settings -> Printers."
        echo "Note: log out and log back in for newly installed GNOME Shell extensions and Zsh to take effect."
    fi
}

main "$@"
