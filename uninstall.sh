#!/usr/bin/env bash
# uninstall.sh — removes lgtvctl
set -euo pipefail

SCRIPTS_DIR="$HOME/.scripts"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/lgtv"
INSTALL_SCRIPT="$SCRIPTS_DIR/lgtv"
SYMLINK="/usr/bin/lgtv"
SERVICES=(lgtv-boot.service lgtv-sleep.service lgtv-wake.service)  # always clean up all, regardless of how it was installed
SYSTEMD_DIR="/etc/systemd/system"
NM_DISPATCHER_SCRIPT="/etc/NetworkManager/dispatcher.d/99-lgtv-sleep"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[lgtv]${NC} $*"; }
warn()  { echo -e "${YELLOW}[lgtv]${NC} $*"; }

# ── systemd services ─────────────────────────────────────────────────────────

for svc in "${SERVICES[@]}"; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
        sudo systemctl stop "$svc" && info "Stopped $svc" || warn "Could not stop $svc"
    fi
    if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
        sudo systemctl disable "$svc" && info "Disabled $svc" || warn "Could not disable $svc"
    fi
    if [ -f "$SYSTEMD_DIR/$svc" ]; then
        sudo rm -f "$SYSTEMD_DIR/$svc" && info "Removed $SYSTEMD_DIR/$svc"
    fi
done

sudo systemctl daemon-reload

# ── NM dispatcher ─────────────────────────────────────────────────────────────

if [ -f "$NM_DISPATCHER_SCRIPT" ]; then
    sudo rm -f "$NM_DISPATCHER_SCRIPT" && info "Removed $NM_DISPATCHER_SCRIPT"
fi

# ── script / symlink ─────────────────────────────────────────────────────────

if [ -L "$SYMLINK" ]; then
    # Scripts-dir install: remove the symlink, then the copy in ~/.scripts
    sudo rm -f "$SYMLINK" && info "Removed symlink $SYMLINK"
    if [ -f "$INSTALL_SCRIPT" ]; then
        rm -f "$INSTALL_SCRIPT" && info "Removed $INSTALL_SCRIPT"
    fi
elif [ -f "$SYMLINK" ]; then
    # System install: remove the file directly
    sudo rm -f "$SYMLINK" && info "Removed $SYMLINK"
fi

# ── config ───────────────────────────────────────────────────────────────────

if [ -d "$CONFIG_DIR" ]; then
    read -rp "Remove config directory $CONFIG_DIR? [y/N] " ans
    if [[ "${ans,,}" == "y" ]]; then
        rm -rf "$CONFIG_DIR" && info "Removed $CONFIG_DIR"
    else
        info "Kept $CONFIG_DIR"
    fi
fi

echo
info "Uninstall complete."
