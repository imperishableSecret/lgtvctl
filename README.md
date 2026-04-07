# lgtvctl

Control an LG WebOS TV used as a PC monitor from the command line. Integrates with systemd to automatically power the TV on/off with your machine and on sleep/wake cycles.

## Requirements

- Linux with systemd
- LG WebOS TV on the same local network with a static IP (set a DHCP reservation in your router)
- Wake-on-LAN enabled on the TV (`Settings → General → Mobile TV On → Turn On Via Wi-Fi`)
- Python 3
- [bscpylgtv](https://github.com/chros73/bscpylgtv) — the WebOS API client (`pip install bscpylgtv`)
- `wol` or `wakeonlan` — for the power-on command

The installer will check for and offer to install all of these automatically.

## Install

```sh
git clone <repo-url>
cd lgtv-as-monitor
bash install.sh
```

The installer will:

1. Check and offer to install missing dependencies via your distro's package manager (`apt`, `dnf`, `pacman`/AUR, `zypper`, `brew`)
2. Prompt for your TV's IP address, MAC address, and key file path
3. Pair with the TV via the WebOS API (TV must be on during this step)
4. Install the `lgtv` command and register it as `/usr/bin/lgtv`
5. Install and enable three systemd services for automatic power management

### Install modes

The installer offers two modes:

| Mode | How it works | When to use |
|------|-------------|-------------|
| **System install** *(default)* | Copies `lgtv` directly to `/usr/bin/lgtv` | Most users — safe, services always work |
| **Scripts-dir install** | Copies to `~/.scripts/lgtv`, symlinks `/usr/bin/lgtv` → there | If you want to edit the script live without reinstalling |

> **Note (scripts-dir mode):** The systemd services call `lgtv on` and `lgtv off` by name. Editing those cases incorrectly will break power management until you fix or reinstall.

## Configuration

Config is stored at `~/.config/lgtv/config` (respects `$XDG_CONFIG_HOME`):

```sh
TV_IP=192.168.0.11
TV_MAC=AA:88:AA:11:B9:A5
KEY_FILE=/home/user/.config/lgtv/.aiopylgtv.sqlite
```

Edit this file to change the TV IP or MAC address. No reinstall needed — the script reads it at runtime.

## Usage

```
lgtv on              # Wake the TV via Wake-on-LAN
lgtv off             # Power off via WebOS API
lgtv screen-off      # Turn the panel off (stays paired, instant resume)
lgtv screen-on       # Turn the panel back on
lgtv status          # Print current power state
lgtv backlight <0-100>  # Set OLED brightness / backlight level
lgtv input <HDMI_1..>   # Switch input source
lgtv user-idle       # Toggle screen off if active, on if inactive
```

### Retry behaviour

Every WebOS API call retries up to 3 times with a 10-second timeout per attempt. Override per-invocation with environment variables:

```sh
LGTV_RETRY_LIMIT=5 LGTV_TIMEOUT=15 lgtv off
```

## Systemd services

Three services are installed and enabled automatically:

| Service | Trigger | Action |
|---------|---------|--------|
| `lgtv-boot.service` | System start / shutdown | `lgtv on` on start, `lgtv off` on stop |
| `lgtv-sleep.service` | Before suspend/hibernate | `lgtv off` |
| `lgtv-wake.service` | After resume | `lgtv on` |

Manage them manually if needed:

```sh
sudo systemctl status lgtv-boot.service
sudo systemctl restart lgtv-wake.service
```

## Adding custom commands

If you used the scripts-dir install, open `~/.scripts/lgtv` and add entries in the `── user commands ──` section near the bottom of the `case` block. See the header comment in that file for an example.

Full list of supported bscpylgtv commands: https://github.com/chros73/bscpylgtv#supported-commands

## Uninstall

```sh
bash uninstall.sh
```

Stops and disables all services, removes the script and symlink, and optionally removes `~/.config/lgtv/`.
