#!/usr/bin/env bash
# Enable Synaptics SMBus InterTouch for the confirmed ThinkPad LEN2072
# touchpad. In PS/2 mode this panel drops packets and libinput discards cursor
# jumps ("kernel bug: Touch jump detected and discarded"). The upstream
# LEN2072 allowlist entry is not in linux-omarchy 7.3/7.4 yet, so persist the
# module option only on hardware where we have verified the device.

set -euo pipefail

: "${NW_OMARCHY_PATH:?}"
: "${NW_OMARCHY_STATE:?}"
: "${DRY_RUN:?}"

SRC="$NW_OMARCHY_PATH/default/psmouse/nw-psmouse.conf"
DST="/etc/modprobe.d/nw-psmouse.conf"
DST_DIR="${DST%/*}"

[ -f "$SRC" ] || { echo "psmouse: missing $SRC" >&2; exit 1; }

run() {
    if [ "$DRY_RUN" = "1" ]; then
        printf '[dry] '; printf '%q ' "$@"; printf '\n'
    else
        printf '+ '; printf '%q ' "$@"; printf '\n'
        "$@"
    fi
}

# Only touch confirmed LEN2072 hardware (ThinkPad T14/P14s Gen 2i). Other
# Synaptics panels can lose Host Notify or tap reliability when forced.
found=0
for fw in /sys/bus/serio/devices/serio*/firmware_id; do
    [ -r "$fw" ] || continue
    if grep -q 'LEN2072' "$fw"; then
        found=1
        break
    fi
done

if [ "$found" != 1 ]; then
    echo "psmouse: no LEN2072 Synaptics touchpad detected — skipping InterTouch config."
    exit 0
fi

if [ ! -d "$DST_DIR" ]; then
    echo "psmouse: creating $DST_DIR"
    run sudo install -d -m 0755 "$DST_DIR"
    run nw-omarchy-track record dir "$DST_DIR"
fi

if [ -f "$DST" ] && cmp -s "$SRC" "$DST"; then
    echo "psmouse: $DST already up to date"
    run nw-omarchy-track record file "$DST"
    exit 0
fi

BACKUP="-"
if [ -e "$DST" ]; then
    ts="$(date +%Y%m%d-%H%M%S)"
    BACKUP="$NW_OMARCHY_STATE/backups/etc_modprobe.d_nw-psmouse.conf.$ts"
    [ -d "$NW_OMARCHY_STATE/backups" ] || run mkdir -p "$NW_OMARCHY_STATE/backups"
    run sudo cp -a "$DST" "$BACKUP"
fi

run sudo install -m 0644 "$SRC" "$DST"
run nw-omarchy-track record file "$DST" "$BACKUP"

echo "psmouse: installed $DST (SMBus InterTouch for LEN2072)"
