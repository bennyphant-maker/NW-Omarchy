# Architecture

## Two trees, like Omarchy

| Tree | Owner | Purpose |
|---|---|---|
| `~/.local/share/nw-omarchy/default/` | this repo | full default configs, never edited by user |
| `~/.config/{bspwm,sxhkd,picom,polybar,rofi}/` | user | thin shims that source/include the defaults; user overrides go below the include line |

This is the same pattern Omarchy uses for hypr/bash. The shims are the only files our installer writes into `~/.config`; everything else lives under `default/` and gets pulled in by the shim's include directive.

## Include mechanism per tool

| Tool | Include | Shim looks like |
|---|---|---|
| bspwm | `. <path>` (shell source) | `#!/bin/sh` then `. ~/.local/share/nw-omarchy/default/bspwm/bspwmrc` |
| sxhkd | `sxhkd -c default -c user` (later wins) | empty file with comments — bspwmrc launches both |
| picom | `@include "..."` | `@include "<default>/picom.conf"` then user keys |
| rofi | `@import "..."` | `@import "<default>/config.rasi"` |
| polybar | (no native include) | shim `launch.sh` execs the default `launch.sh` |

## Install pipeline

`install.sh` → `bin/nw-omarchy-install` → `install/all.sh` runs these steps in order:

1. **preflight.sh** — sanity checks (Arch, Omarchy present, AUR helper, sudo, not in nw-bspwm session).
2. **packages.sh** — remove known predecessor packages (recording each as `pkg-removed`), then install repo + AUR packages from `packages/nw-omarchy.packages`. For each: classify as `pkg` (we installed) or `pkg-skip` (was pre-existing) and record. A failed AUR install aborts the pipeline before the version stamp.
3. **session.sh** — ensure `/usr/share/xsessions/` exists, then install `/usr/share/xsessions/nw-bspwm.desktop` (with backup if one already exists at that path).
4. **sddm-picker.sh** — detect the active login manager. On Omarchy 3 / SDDM, install the `nw-omarchy` SDDM theme and `zz-nw-omarchy.conf` override. On Omarchy 4 / greetd, symlink `nw-omarchy-use-session` into `/usr/local/bin/`; the CLI rewrites `[initial_session]` in `/etc/greetd/config.toml` to boot Hyprland or nw-bspwm.
5. **config.sh** — write the user-side shim files in `~/.config`. Each shim recorded in the manifest as `file` with backup if displaced.
6. **dclick.sh** — compile `nw-omarchy-desktop-dclick` from `src/` for the host architecture (rebuilt when the source changes, tracked as `file`).
7. **themed.sh** — wire nw-omarchy templates into Omarchy's theme refresh flow, detect the Omarchy 3 (`~/.config/omarchy/current`) or 4 (`~/.local/state/omarchy/current`) state dir, and point the stable `~/.local/state/nw-omarchy/omarchy-current` symlink at it.
8. **gestures.sh** — configure libinput gestures for the X11 session.
9. **psmouse.sh** — on confirmed `LEN2072` Synaptics touchpads only, install `/etc/modprobe.d/nw-psmouse.conf` (backed up and tracked as `file`) to force SMBus/RMI4 InterTouch and avoid PS/2 cursor jumps. Skips other hardware.
10. **alacritty.sh** — import the nw-omarchy terminal keybindings.
11. **xlibre.sh** — trust the XLibre signing key, add or repair the official `[xlibre-stable]` binary repo (backing up `/etc/pacman.conf`), full-upgrade, extend the package set, then install or swap to XLibre last. Tracks the signing key, pacman.conf edit, newly installed XLibre packages, and every xorg/xf86 package the swap displaced.

Every step honours `$DRY_RUN`. With `DRY_RUN=1` (the default), commands are printed with a `[dry]` prefix and never run.

## State / manifest

State lives **outside** the source tree at `~/.local/state/nw-omarchy/` (override with `$NW_OMARCHY_STATE`):

```
manifest.tsv     # the truth: every action recorded here
backups/         # files we displaced
install.log      # last --apply run output
version          # installed release stamp
```

Manifest schema:

```
timestamp <TAB> action <TAB> target <TAB> backup
```

Actions:

| action | target | backup | notes |
|---|---|---|---|
| `pkg` | package name | `-` | we installed it; uninstall removes via pacman -Rns |
| `pkg-skip` | package name | `-` | was already on the system; uninstall leaves alone |
| `pkg-removed` | package name | `-` | package the install displaced (e.g. XLibre swap or predecessor); uninstall reinstalls it |
| `pacman-key` | key fingerprint | `-` | signing key trusted by install; uninstall deletes via pacman-key |
| `file` | absolute path | path or `-` | regular file we wrote (or shim); restore backup on uninstall |
| `symlink` | absolute path | path or `-` | symlink we created (e.g. `nw-omarchy-use-session` on greetd) |
| `xsession` | absolute path | path or `-` | the session file in /usr/share/xsessions |
| `dir` | absolute path | `-` | directory we created (only removed if empty on uninstall) |

Reads/writes go through `bin/nw-omarchy-track`:

```bash
nw-omarchy-track record <action> <target> [backup]   # idempotent; refreshes backup when a newer one is recorded
nw-omarchy-track has    <action> <target>            # exit 0 if present
nw-omarchy-track list                                # cat the manifest
nw-omarchy-track manifest-path                       # print path
```

## Idempotency rules

Re-running `install.sh --apply` on a fully-installed system must produce zero changes. The patterns:

- **Packages**: `pacman -Qq pkg` decides classification before touching pacman.
- **Files / shims**: `cmp` the target against expected content; skip if identical.
- **Manifest**: `nw-omarchy-track record` is a no-op if the same `(action,target)` is already present.
- **Sessions**: `cmp` the source against `/usr/share/xsessions/nw-bspwm.desktop`; skip if identical.

## Uninstall is just a manifest replay

`bin/nw-omarchy-uninstall` reads the manifest in **reverse** order and undoes each action:

- `file` / `symlink` → `rm` (with `sudo` for `/usr/*` and `/etc/*`); restore backup if present. Symlinks only removed when they still point into nw-omarchy/state/theme dirs
- `xsession` → `sudo rm`
- `dir` → `rmdir` only if empty
- `pkg` → batched `sudo pacman -Rns --noconfirm` at the end (falling back to per-package on failure)
- `pkg-skip` → ignored
- `pkg-removed` → reinstalled after removals via pacman, or the AUR helper for AUR-only packages
- `pacman-key` → `sudo pacman-key --delete`

Then the state dir is wiped (unless `--keep-state` or a package action failed).

If the manifest is lost, uninstall becomes manual — back it up if you care.

## Why a separate state dir, not a `state/` subdir of the source tree?

Two reasons:
1. The source tree is supposed to be a checked-in repo eventually. State is per-machine, transient, doesn't belong in version control.
2. Wiping `~/.local/state/nw-omarchy/` is the documented "I lost the manifest, start fresh" recovery — easier when state is its own dir.
