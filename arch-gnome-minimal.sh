#!/usr/bin/env bash
# ==============================================================================
# arch-gnome-minimal.sh
# Applies a minimalist baseline to a fresh Arch Linux + GNOME installation.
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
#   - flatpak                (Marked explicit so removing malcontent preserves it)
#
# After applying the minimalist layer, the script enables AUR support
# (base-devel + git) and installs paru (via paru-bin to avoid pulling Rust).
#
# Usage:
#   ./arch-gnome-minimal.sh            # Apply changes (pacman asks for confirmation)
#   ./arch-gnome-minimal.sh --dry-run  # Preview actions without modifying the system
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
    echo "The script will invoke sudo only when required (pacman and CUPS setup)." >&2
    exit 1
fi

if ! command -v pacman &>/dev/null; then
    echo "Error: pacman is not available. This script is intended for Arch Linux only." >&2
    exit 1
fi

# Native application menu packages (and non-essential companions) to remove.
# Does NOT include core GNOME components or CUPS printing support.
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
    vim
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

# AUR package name for paru ('paru-bin' installs the prebuilt binary without Rust;
# switch to 'paru' if you prefer compiling from source).
PARU_PKG="paru-bin"

# System dependency / web-launcher desktop entries to hide from the app menu
# without uninstalling their underlying packages.
HIDE_DESKTOP_FILES=(
    qv4l2.desktop
    qvidcap.desktop
    lstopo.desktop
    cups.desktop
)

protect_dependency_packages() {
    echo "==> Protecting packages that must not be removed as orphan dependencies..."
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
    echo "==> Checking installed packages to remove..."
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

hide_unwanted_menu_icons() {
    echo
    echo "==> Hiding unwanted menu entries (v4l-utils, hwloc, and CUPS web shortcut)..."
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

configure_cups_on_demand() {
    echo
    echo "==> Configuring CUPS for on-demand local printing (web interface disabled)..."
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

install_aur_and_paru() {
    echo
    echo "==> Installing AUR prerequisites (base-devel + git) and ${PARU_PKG}..."
    local aur_deps=(base-devel git)
    local missing_aur_deps=()
    for pkg in "${aur_deps[@]}"; do
        if ! pacman -Qq "$pkg" &>/dev/null; then
            missing_aur_deps+=("$pkg")
        fi
    done

    if [[ "${#missing_aur_deps[@]}" -gt 0 ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo "[DRY-RUN] Would install AUR prerequisites with 'sudo pacman -Syu --needed ${missing_aur_deps[*]}'"
        else
            echo "  - Installing AUR prerequisites: ${missing_aur_deps[*]}"
            sudo pacman -Syu --needed "${missing_aur_deps[@]}"
        fi
    else
        echo "  - AUR prerequisites (base-devel and git) are already installed."
    fi

    if command -v paru &>/dev/null; then
        echo "  - paru is already installed ($(paru --version | head -n 1))."
        return
    fi

    local aur_url="https://aur.archlinux.org/${PARU_PKG}.git"
    if [[ "$DRY_RUN" == true ]]; then
        echo "[DRY-RUN] Would clone $aur_url into a temporary directory and run 'makepkg -si'"
    else
        AUR_TMP_DIR="$(mktemp -d)"
        echo "  - Cloning ${PARU_PKG} from the AUR..."
        git clone --depth=1 "$aur_url" "$AUR_TMP_DIR/$PARU_PKG"
        echo "  - Building and installing ${PARU_PKG} with makepkg -si..."
        (
            cd "$AUR_TMP_DIR/$PARU_PKG"
            makepkg -si
        )
        echo "  - paru installed successfully."
    fi
}

main() {
    TO_PROTECT=()
    protect_dependency_packages
    remove_bloat_packages
    hide_unwanted_menu_icons
    configure_cups_on_demand
    install_aur_and_paru

    echo
    if [[ "$DRY_RUN" == true ]]; then
        echo "==> Dry run completed. No changes were made to the system."
    else
        echo "==> Minimalist layer and AUR support (paru) applied successfully."
        echo "Note: manage your local printers from GNOME Settings -> Printers."
    fi
}

main "$@"
