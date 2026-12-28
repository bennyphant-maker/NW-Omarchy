# nw-omarchy

A secondary login option for Omarchy: **bspwm + picom (upstream v13) on XLibre**, layered on top of an existing Omarchy install. Ports as much of the Hyprland look-and-feel and keybindings as the X11 stack allows — rounded corners, blur, shadows, fade-on-open/close — all running on a maintained X server.

> "Not Wayland Omarchy." Sits parallel to Hyprland — your Omarchy session is untouched.

XLibre is the project's X server target (a maintained `xorg-server` fork). It coexists cleanly with omarchy's hyprland (xorg-xwayland is untouched). `install.sh --apply` runs the swap as the last step of the pipeline. See [docs/xlibre.md](docs/xlibre.md) for what it touches and how to revert.

## Screenshots

### Launchers / menus / TUIs

| | |
|---|---|
| ![App launcher (super+space) — full drun with icons](docs/screenshots/launcher-drun.png) | ![Pinned-apps cheat-sheet (super+shift+space) — chord shown next to each binding](docs/screenshots/launcher-cheatsheet.png) |
| **`super + space`** — full drun launcher (every `.desktop` on the system, with icons) | **`super + shift + space`** — pinned-apps cheat-sheet, chord shown next to each binding |
| ![omarchy system menu (super+alt+space)](docs/screenshots/system-menu.png) | ![Wifi picker (super+ctrl+w)](docs/screenshots/wifi-tui.png) |
| **`super + alt + space`** — 1:1 port of the omarchy system menu | **`super + ctrl + w`** — nmcli-backed rofi Wi-Fi picker with password prompt |

### Themes — every omarchy theme works as-is

nw-omarchy plugs into omarchy's existing `omarchy-theme-set` pipeline: bspwm border, polybar, rofi, and dunst all repaint on every theme change, and the wallpaper rotates with the theme via our [`nw-omarchy-bg-watch`](bin/nw-omarchy-bg-watch) inotify daemon. The 19 themes shipped by omarchy (catppuccin, gruvbox, kanagawa, nord, tokyo-night, …) need zero porting work to look right under bspwm.

| | |
|---|---|
| ![Ristretto theme](docs/screenshots/theme-ristretto.png) | ![Lumon theme](docs/screenshots/theme-lumon.png) |
| **ristretto** — warm color-curves wallpaper | **lumon** — Severance "United in Severance" |
| ![Everforest theme](docs/screenshots/theme-everforest.png) | ![Retro-82 theme](docs/screenshots/theme-retro-82.png) |
| **everforest** — misty tree-tops | **retro-82** — synthwave grid |

## What this is not

- A replacement for Omarchy. Hyprland keeps working. Pick your session at the login manager (SDDM session selector on Omarchy 3; on Omarchy 4 the greeter autologins, so switch with `sudo nw-omarchy-use-session bspwm` / `hyprland`).
- A fork. Nothing under `~/.local/share/omarchy/` is modified.
- Magic. Wayland-only features (real GPU compositing, native fractional scaling) don't come back; we approximate.

## Quick install (one-liner)

```bash
curl -fsSL https://raw.githubusercontent.com/akitaonrails/NW-Omarchy/master/boot.sh | bash
```

Pre-flights Arch + omarchy + git, clones to `~/.local/share/nw-omarchy`, and runs the full install pipeline (bspwm session + picom v13 + XLibre swap). Asks for confirmation once before touching anything; pass `--yes` to skip:

```bash
curl -fsSL https://raw.githubusercontent.com/akitaonrails/NW-Omarchy/master/boot.sh | bash -s -- --yes
```

Reboot when it finishes. On Omarchy 3 / SDDM, pick `nw-bspwm` from the session selector. On Omarchy 4 / greetd, run `sudo nw-omarchy-use-session bspwm` once and reboot; `sudo nw-omarchy-use-session hyprland` switches back.

## Bootstrap (from a clone)

```bash
cd ~/.local/share/nw-omarchy
./install.sh           # dry-run by default; prints what it would do
./install.sh --apply   # bspwm session + picom v13 + XLibre swap, in one shot
```

Reboot, then pick `nw-bspwm` from the SDDM session selector on next login (Omarchy 4 / greetd: `sudo nw-omarchy-use-session bspwm`, then reboot).

> Pre-1.0: `install.sh --apply` is the canonical path to the latest target state from any starting point. Idempotent — safe to re-run after pulling repo updates. Post-1.0 we'll add proper upgrade migrations.

## Uninstall

```bash
~/.local/share/nw-omarchy/uninstall.sh --apply
```

Reads `$NW_OMARCHY_STATE/manifest.tsv` (default `~/.local/state/nw-omarchy/manifest.tsv`) and undoes everything: removes only packages it installed, restores backed-up configs, reinstalls packages the install displaced (e.g. `xorg-server` + drivers after the XLibre swap), removes signing keys it trusted, deletes the session entry, wipes state.

## Status / introspection

```bash
nw-omarchy-status        # what's tracked, what would be removed
nw-omarchy-doctor        # lint live install (packages, themes, daemons, ...)
```

## Upgrade

```bash
nw-omarchy-upgrade --check   # current vs latest, exit
nw-omarchy-upgrade           # yay -Syu, fetch new tag, run migrations, install
```

The script:

1. Runs `yay -Syu --noconfirm` (or `pacman -Syu` if yay isn't installed) for the system packages.
2. Compares the installed version stamp against the latest `v*` tag on the remote. State lives in `$NW_OMARCHY_STATE` (default `~/.local/state/nw-omarchy`), checkout in `$NW_OMARCHY_PATH` (default `~/.local/share/nw-omarchy`), remote in `$NW_OMARCHY_REPO_URL` (default upstream).
3. If a new tag is available: fetches it and refuses to check out a tag that does not contain the current checkout (so a fork/local branch with extra commits is never silently replaced), checks out `v<latest>`, runs every `migrations/<v>.sh` between current and latest in version-sort order, runs `install.sh --apply` to converge state, and writes the version stamp. Even when already on the latest tag, `install.sh --apply` still runs to converge state.

Pass `--no-pacman` to skip the system upgrade and only update nw-omarchy. Pass `--yes` to skip confirmation prompts.

## Documentation

- [docs/README.md](docs/README.md) — what works, what doesn't, gotchas
- [docs/architecture.md](docs/architecture.md) — directory layout and conventions
- [docs/gaps.md](docs/gaps.md) — parity with vanilla omarchy: what's done, what's intentionally dropped, what's still worth building
- [docs/porting-hypr.md](docs/porting-hypr.md) — Hyprland binding/feature → X11 map
- [docs/why-xlibre.md](docs/why-xlibre.md) — what XLibre is, why we chose it, what we gain by staying on X11, what we lose vs Hypr/Wayland
- [docs/xlibre.md](docs/xlibre.md) — what the install pipeline does for the X server swap, compatibility matrix, revert recipe

## Repo layout

| Path | Purpose |
|---|---|
| `install.sh` / `uninstall.sh` / `boot.sh` | Top-level entry points |
| `bin/nw-omarchy-*` | Runtime CLI (install, uninstall, status, track, upgrade) |
| `install/*.sh` | Idempotent install steps; each calls `nw-omarchy-track` |
| `migrations/*.sh` | Versioned upgrade steps run by `nw-omarchy-upgrade`. See `migrations/README.md`. |
| `default/{bspwm,sxhkd,picom,polybar,rofi,xinit}/` | Configs symlinked into `~/.config` |
| `default/xsessions/nw-bspwm.desktop` | The X11 session desktop entry (SDDM selector / xsessions) |
| `packages/nw-omarchy.packages` | Pacman/AUR package list |
| `docs/` | The "what worked" docs (omarchy-style) |
| `VERSION` / `LICENSE` | Release version (one line, semver) and GPLv3 license text |

## Conventions inherited from Omarchy

- Idempotent scripts (re-running install does nothing on a clean state).
- "Document what worked" — every shipped change reachable from `docs/README.md`.
- Imperative commit subjects, scoped: `bspwm:`, `picom:`, `install:`, `docs:`, `fix(...)`.
- Never edit `~/.local/share/omarchy/` (their tree, clobbered by `omarchy-update`).

## State directory

Install actions are recorded in `~/.local/state/nw-omarchy/`:

```
manifest.tsv     # one row per action: pkg | pkg-skip | pkg-removed | file | symlink | dir | xsession | pacman-key
backups/         # files we displaced
install.log      # last install run output
version          # installed release stamp (written by install/upgrade)
```

Set `NW_OMARCHY_STATE` to relocate the state directory; install, track, uninstall, upgrade, doctor and `nw-omarchy-use-session` all honour it. Uninstall replays the manifest in reverse. Lose the state dir → uninstall becomes manual; back it up if you care.

## License

GPL v3 — see [LICENSE](LICENSE).
