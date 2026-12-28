#!/usr/bin/env bash
# Compile the desktop double-click listener from source at install time.
# The binary is host-architecture dependent, so it is built on the target
# machine rather than checked into the repo.
#
# Idempotent: rebuild only when the binary is missing or the source is newer.
# The built binary is recorded as `file` so uninstall removes it cleanly.

set -euo pipefail

: "${NW_OMARCHY_PATH:?}"
: "${NW_OMARCHY_STATE:?}"
: "${DRY_RUN:?}"

SRC="$NW_OMARCHY_PATH/src/nw-omarchy-desktop-dclick.c"
OUT="$NW_OMARCHY_PATH/bin/nw-omarchy-desktop-dclick"
CC="${CC:-cc}"

[ -f "$SRC" ] || { echo "dclick: missing source $SRC" >&2; exit 1; }

run() {
    if [ "$DRY_RUN" = "1" ]; then
        printf '[dry] '; printf '%q ' "$@"; printf '\n'
    else
        printf '+ '; printf '%q ' "$@"; printf '\n'
        "$@"
    fi
}

if [ ! -x "$OUT" ] || [ "$SRC" -nt "$OUT" ]; then
    if ! command -v "$CC" >/dev/null 2>&1; then
        if [ "$DRY_RUN" = "1" ]; then
            echo "  [dry] C compiler '$CC' not found (the packages step installs gcc)"
            run "$CC" -O2 -o "$OUT" "$SRC" -lX11
        else
            echo "dclick: C compiler '$CC' not found — install gcc (or set CC)" >&2
            exit 1
        fi
    elif [ "$DRY_RUN" = "1" ]; then
        run "$CC" -O2 -o "$OUT" "$SRC" -lX11
    else
        tmp="$OUT.tmp.$$"
        trap 'rm -f "$tmp"' EXIT
        printf '+ '; printf '%q ' "$CC" -O2 -o "$OUT" "$SRC" -lX11; printf '\n'
        "$CC" -O2 -o "$tmp" "$SRC" -lX11
        chmod 0755 "$tmp"
        mv -f "$tmp" "$OUT"
        trap - EXIT
        echo "  built: $OUT"
    fi
else
    echo "  up-to-date: $OUT"
fi

run nw-omarchy-track record file "$OUT"
