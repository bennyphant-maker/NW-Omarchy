#!/usr/bin/env bash
# Append our alacritty overrides path to the user's alacritty.toml general.import.
# We do NOT replace or rewrite the user's file — just add our path to the
# import list so alacritty's later-wins merge gives us our keybindings on top.
#
# Single-line import form is what omarchy ships:
#     general.import = [ "~/.config/omarchy/current/theme/alacritty.toml" ]
# We turn that into:
#     general.import = [ "~/.config/omarchy/current/theme/alacritty.toml", "<our path>" ]
#
# Idempotent: once the path string is in the file we skip. If the file's
# import isn't in the single-line form we recognise, we restore the backup
# and print instructions instead of guessing.

set -euo pipefail

: "${NW_OMARCHY_PATH:?}"
: "${NW_OMARCHY_STATE:?}"
: "${DRY_RUN:?}"

ALACRITTY_CFG="$HOME/.config/alacritty/alacritty.toml"
NW_KEYBINDS="$NW_OMARCHY_PATH/default/alacritty/keybindings.toml"

[ -f "$NW_KEYBINDS" ] || { echo "alacritty: missing $NW_KEYBINDS" >&2; exit 1; }

if [ ! -f "$ALACRITTY_CFG" ]; then
    echo "alacritty: $ALACRITTY_CFG doesn't exist — skipping (alacritty not configured)."
    exit 0
fi

run() {
    if [ "$DRY_RUN" = "1" ]; then
        printf '[dry] '; printf '%q ' "$@"; printf '\n'
    else
        printf '+ '; printf '%q ' "$@"; printf '\n'
        "$@"
    fi
}

# Idempotent: if our path is already in the file, leave it alone. If we
# previously tracked this file, the manifest already has the backup; a
# pre-existing user file we never modified must not become an untracked
# `file ... -` entry (uninstall would delete the user's config).
if grep -qF "$NW_KEYBINDS" "$ALACRITTY_CFG"; then
    echo "  up-to-date: $ALACRITTY_CFG"
    exit 0
fi

# Only patch the single-line `general.import = [ ... ]` form. Check before
# taking a backup so the fallback path leaves zero files behind.
if ! grep -qE '^general\.import[[:space:]]*=[[:space:]]*\[[^][]*\][[:space:]]*$' "$ALACRITTY_CFG"; then
    echo "alacritty: general.import in $ALACRITTY_CFG isn't on a single line we can patch."
    echo "           Add this entry to your general.import array manually:"
    echo "             \"$NW_KEYBINDS\""
    exit 0
fi

# Backup before editing — uninstall replays this to restore the original.
ts="$(date +%Y%m%d-%H%M%S)"
sanitized="${ALACRITTY_CFG#/}"; sanitized="${sanitized//\//_}"
BACKUP="$NW_OMARCHY_STATE/backups/${sanitized}.${ts}"
[ -d "$NW_OMARCHY_STATE/backups" ] || run mkdir -p "$NW_OMARCHY_STATE/backups"
run cp -a "$ALACRITTY_CFG" "$BACKUP"

# TOML-escape our path (backslashes, quotes) and append to the array while
# preserving valid syntax for empty `[]` and trailing-comma arrays.
path_esc="${NW_KEYBINDS//\\/\\\\}"
path_esc="${path_esc//\"/\\\"}"
if [ "$DRY_RUN" = "1" ]; then
    printf '[dry] append %q to general.import in %q\n' "$NW_KEYBINDS" "$ALACRITTY_CFG"
else
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    awk -v p="$path_esc" '
        /^general\.import[[:space:]]*=[[:space:]]*\[/ {
            line = $0
            sub(/^general\.import[[:space:]]*=[[:space:]]*\[/, "", line)
            sub(/\][[:space:]]*$/, "", line)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
            if (line == "") {
                out = "\"" p "\""
            } else if (line ~ /,$/) {
                out = line " \"" p "\""
            } else {
                out = line ", \"" p "\""
            }
            print "general.import = [ " out " ]"
            next
        }
        { print }
    ' "$ALACRITTY_CFG" > "$tmp"
    cat "$tmp" > "$ALACRITTY_CFG"   # preserve ownership/permissions
    rm -f "$tmp"
    trap - EXIT
fi
run nw-omarchy-track record file "$ALACRITTY_CFG" "$BACKUP"
echo "alacritty: appended override path to general.import."
exit 0
