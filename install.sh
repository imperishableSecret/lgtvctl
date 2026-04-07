#!/usr/bin/env bash
# install.sh — installs lgtvctl for the current user
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

SCRIPTS_DIR="$HOME/.scripts"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/lgtv"
CONFIG_FILE="$CONFIG_DIR/config"
INSTALL_SCRIPT="$SCRIPTS_DIR/lgtv"
SYMLINK="/usr/bin/lgtv"
if command -v nmcli &>/dev/null; then
    SERVICES=(lgtv-boot.service lgtv-wake.service)
else
    SERVICES=(lgtv-boot.service lgtv-sleep.service lgtv-wake.service)
fi
SYSTEMD_DIR="/etc/systemd/system"
NM_DISPATCHER_DIR="/etc/NetworkManager/dispatcher.d"
NM_DISPATCHER_SCRIPT="$NM_DISPATCHER_DIR/99-lgtv-sleep"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[lgtv]${NC} $*"; }
warn()  { echo -e "${YELLOW}[lgtv]${NC} $*"; }
error() { echo -e "${RED}[lgtv]${NC} $*" >&2; }
die()   { error "$*"; exit 1; }

# ── package manager detection ────────────────────────────────────────────────

detect_pm() {
    if   command -v apt-get  &>/dev/null; then echo "apt"
    elif command -v dnf      &>/dev/null; then echo "dnf"
    elif command -v pacman   &>/dev/null; then echo "pacman"
    elif command -v zypper   &>/dev/null; then echo "zypper"
    elif command -v brew     &>/dev/null; then echo "brew"
    else echo "unknown"
    fi
}

# On Arch, some packages live in the AUR — detect or prompt for an AUR helper
detect_aur_helper() {
    for helper in yay paru trizen aura; do
        command -v "$helper" &>/dev/null && echo "$helper" && return
    done
    echo ""
}

AUR_HELPER=""
if [ "$(detect_pm)" = "pacman" ]; then
    AUR_HELPER="$(detect_aur_helper)"
    if [ -z "$AUR_HELPER" ]; then
        warn "No AUR helper detected (yay/paru/etc). Some packages (e.g. wol) are AUR-only on Arch."
        read -rp "Enter your AUR helper command (leave blank to skip AUR installs): " AUR_HELPER
    fi
fi

pm_install() {
    local pkg="$1" aur="${2:-false}"
    case "$(detect_pm)" in
        apt)    sudo apt-get install -y "$pkg" ;;
        dnf)    sudo dnf install -y "$pkg" ;;
        pacman)
            if [ "$aur" = "true" ]; then
                [ -n "$AUR_HELPER" ] || die "AUR helper required to install '$pkg' but none configured"
                $AUR_HELPER -S --noconfirm "$pkg"
            else
                sudo pacman -S --noconfirm "$pkg"
            fi ;;
        zypper) sudo zypper install -y "$pkg" ;;
        brew)   brew install "$pkg" ;;
        *)      die "Unknown package manager — install '$pkg' manually and re-run" ;;
    esac
}

# Maps a command to: "<package> <aur:true|false>"
# Usage: pm_pkg <pm> <command>
pm_pkg() {
    local pm="$1" cmd="$2"
    case "$cmd" in
        python3)
            case "$pm" in apt) echo "python3 false" ;; dnf) echo "python3 false" ;;
                          pacman) echo "python false" ;; zypper) echo "python3 false" ;;
                          brew) echo "python false" ;; esac ;;
        wol)
            # 'wol' is AUR-only on Arch; other distros have it in official repos as 'wakeonlan'
            case "$pm" in apt) echo "wakeonlan false" ;; dnf) echo "wol false" ;;
                          pacman) echo "wol true" ;; zypper) echo "wakeonlan false" ;;
                          brew) echo "wakeonlan false" ;; esac ;;
    esac
}

# ── dependency checks & auto-install ────────────────────────────────────────

info "Checking dependencies..."
PM="$(detect_pm)"
[ "$PM" = "unknown" ] && warn "Could not detect a package manager — you may need to install packages manually"

ensure_dep() {
    local cmd="$1"
    if command -v "$cmd" &>/dev/null; then return 0; fi
    local pkg_info pkg aur
    pkg_info="$(pm_pkg "$PM" "$cmd")"
    pkg="${pkg_info%% *}"
    aur="${pkg_info##* }"
    warn "Missing: $cmd"
    if [ -n "$pkg" ] && [ "$PM" != "unknown" ]; then
        local label="$pkg"
        [ "$aur" = "true" ] && label="$pkg (AUR)"
        read -rp "Install '$label' now? [Y/n] " ans
        if [[ "${ans,,}" != "n" ]]; then
            pm_install "$pkg" "$aur"
            command -v "$cmd" &>/dev/null || die "$cmd still not found after install"
            info "$cmd installed."
            return 0
        fi
    fi
    return 1
}

missing=0
ensure_dep python3 || missing=1

if ! command -v bscpylgtvcommand &>/dev/null; then
    warn "Missing: bscpylgtvcommand"
    read -rp "Install bscpylgtv via pip now? [Y/n] " ans
    if [[ "${ans,,}" != "n" ]]; then
        pip install --user bscpylgtv || die "pip install failed"
        export PATH="$HOME/.local/bin:$PATH"
        command -v bscpylgtvcommand &>/dev/null || die "bscpylgtvcommand not found after install — ensure ~/.local/bin is in PATH"
        info "bscpylgtv installed."
    else
        missing=1
    fi
fi

# wol command may be 'wol' or 'wakeonlan' depending on distro
if ! command -v wol &>/dev/null && ! command -v wakeonlan &>/dev/null; then
    ensure_dep wol || missing=1
fi

[ "$missing" -eq 1 ] && die "Please install missing dependencies and re-run install.sh"

# ── read or create config ────────────────────────────────────────────────────

mkdir -p "$CONFIG_DIR"

if [ -f "$CONFIG_FILE" ]; then
    info "Found existing config at $CONFIG_FILE"
    # shellcheck source=/dev/null
    source "$CONFIG_FILE"
    info "  TV_IP   = ${TV_IP:-<not set>}"
    info "  TV_MAC  = ${TV_MAC:-<not set>}"
    info "  KEY_FILE= ${KEY_FILE:-<not set>}"
    read -rp "Keep existing config? [Y/n] " keep
    if [[ "${keep,,}" == "n" ]]; then
        unset TV_IP TV_MAC KEY_FILE
    fi
fi

if [ -z "${TV_IP:-}" ]; then
    read -rp "Enter TV IP address (e.g. 192.168.0.17): " TV_IP
    [[ "$TV_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Invalid IP: $TV_IP"
fi

if [ -z "${TV_MAC:-}" ]; then
    read -rp "Enter TV MAC address for Wake-on-LAN (e.g. 84:90:0A:14:82:A2): " TV_MAC
    [[ "$TV_MAC" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]] || die "Invalid MAC: $TV_MAC"
fi

if [ -z "${KEY_FILE:-}" ]; then
    default_key="$CONFIG_DIR/.aiopylgtv.sqlite"
    read -rp "Enter path to bscpylgtv key file [default: $default_key]: " KEY_FILE
    KEY_FILE="${KEY_FILE:-$default_key}"
fi

# Expand ~ in case the user typed it
KEY_FILE="${KEY_FILE/#\~/$HOME}"

cat > "$CONFIG_FILE" <<EOF
TV_IP=$TV_IP
TV_MAC=$TV_MAC
KEY_FILE=$KEY_FILE
EOF
info "Config written to $CONFIG_FILE"

# ── pair / generate key if key file is missing ───────────────────────────────

if [ ! -f "$KEY_FILE" ]; then
    warn "Key file not found at $KEY_FILE"
    read -rp "Run bscpylgtvcommand pairing now? (TV must be on) [Y/n] " pair
    if [[ "${pair,,}" != "n" ]]; then
        mkdir -p "$(dirname "$KEY_FILE")"
        bscpylgtvcommand -p "$KEY_FILE" "$TV_IP" get_power_state || warn "Pairing may have failed — check the TV screen for a prompt"
    fi
fi

# ── install mode ─────────────────────────────────────────────────────────────
#
# System install (default): copies the script directly to /usr/bin/lgtv.
#   Safe — systemd services will always call the version you reviewed.
#   To update, re-run install.sh.
#
# Scripts-dir install (opt-in): copies to ~/.scripts/lgtv and symlinks
#   /usr/bin/lgtv → ~/.scripts/lgtv so you can edit it live.
#   Changes take effect immediately but a bad edit will break the systemd
#   services (lgtv-boot, lgtv-sleep, lgtv-wake) until you fix it.

echo
echo "Install mode:"
echo "  [1] System install — copy to /usr/bin/lgtv (recommended, safe for services)"
echo "  [2] Scripts-dir   — copy to ~/.scripts/lgtv and symlink (editable, use with care)"
read -rp "Choice [1]: " install_mode
install_mode="${install_mode:-1}"

case "$install_mode" in
    2)
        info "Using scripts-dir install (~/.scripts/lgtv → /usr/bin/lgtv)"
        mkdir -p "$SCRIPTS_DIR"
        cp "$SCRIPT_DIR/lgtv" "$INSTALL_SCRIPT"
        chmod +x "$INSTALL_SCRIPT"
        info "Script installed to $INSTALL_SCRIPT"

        if [ -e "$SYMLINK" ] || [ -L "$SYMLINK" ]; then
            warn "$SYMLINK already exists — replacing"
            sudo rm -f "$SYMLINK"
        fi
        sudo ln -s "$INSTALL_SCRIPT" "$SYMLINK"
        info "Symlinked $SYMLINK -> $INSTALL_SCRIPT"
        ;;
    *)
        info "Using system install (/usr/bin/lgtv)"
        if [ -e "$SYMLINK" ] || [ -L "$SYMLINK" ]; then
            warn "$SYMLINK already exists — replacing"
            sudo rm -f "$SYMLINK"
        fi
        sudo cp "$SCRIPT_DIR/lgtv" "$SYMLINK"
        sudo chmod +x "$SYMLINK"
        info "Script installed to $SYMLINK"
        ;;
esac

# ── systemd services ─────────────────────────────────────────────────────────

for svc in "${SERVICES[@]}"; do
    src="$SCRIPT_DIR/$svc"
    [ -f "$src" ] || die "Service file not found: $src"
    sed "/^\[Service\]/a User=$USER" "$src" | sudo tee "$SYSTEMD_DIR/$svc" > /dev/null
    info "Installed $svc"
done

sudo systemctl daemon-reload

for svc in "${SERVICES[@]}"; do
    sudo systemctl enable "$svc"
    info "Enabled $svc"
done

# ── NetworkManager dispatcher (primary pre-sleep off) ─────────────────────────
# Runs lgtv off before NM disconnects on sleep/shutdown, while network is live.
# HOME is baked in because the dispatcher runs as root.

if command -v nmcli &>/dev/null; then
    sudo mkdir -p "$NM_DISPATCHER_DIR"
    sed "s|__HOME__|$HOME|" "$SCRIPT_DIR/lgtv-sleep-nm-dispatcher" | sudo tee "$NM_DISPATCHER_SCRIPT" > /dev/null
    sudo chmod 755 "$NM_DISPATCHER_SCRIPT"
    sudo chown root:root "$NM_DISPATCHER_SCRIPT"
    info "Installed NM dispatcher script at $NM_DISPATCHER_SCRIPT"
else
    warn "nmcli not found — skipping NM dispatcher install (lgtv-sleep.service will act as fallback)"
fi

sudo systemctl start lgtv-boot.service && info "Started lgtv-boot.service" || warn "lgtv-boot.service start failed (TV may be off — that's ok)"

echo
info "Installation complete. Try: lgtv status"
