# XLibre — opt-in X server replacement

XLibre is a community fork of `xorg-server`, actively maintained. nw-omarchy can run on top of either xorg-server (default) or XLibre. **Nothing in this repo's code paths cares which X server is running** — bspwm, picom, polybar, sxhkd, rofi, dunst, xdotool, etc. are all libxcb/libx11 protocol clients, not server modules.

This doc covers the optional migration. The default install does **not** swap your X server.

## Why bother

XLibre tracks fixes, security patches, and modernisation that mainline `xorg-server` no longer ships actively. Active distros: Artix Linux 2026.04+ ships it as default; Fedora has an open Change proposal. For an X11-first stack like nw-omarchy, it's a low-risk way to stay on a maintained X server.

## What the migration touches

In scope (XLibre owns):
- `xorg-server`, `xorg-server-common`, `xorg-server-{devel,xephyr,xnest,xvfb}` → `xlibre-xserver*` equivalents
- `xf86-input-*` → `xlibre-input-*`
- `xf86-video-*` → `xlibre-video-*`
- (bundled into `xlibre-xserver` itself: `xf86-video-modesetting`, `glamor-egl`)

Out of scope (stays on arch repos):
- `xorg-xinit`, `xorg-xrandr`, `xorg-xset`, `xorg-xrdb`, `xorg-xprop`, `xorg-xkill`, `xorg-xinput`, `xorg-xkbcomp`, `xorg-xauth`, `xkeyboard-config`
- `libx11`, `libxcb`, `libxtst`, `mesa`, `libdrm`, `libglvnd`
- `xorg-xwayland` — completely separate package (used by hyprland), no conflict declared

## Compatibility

Wire-protocol parity with X11R7 — every X11 client app keeps working. The break is the **DDX driver ABI**: `xlibre-xserver` declares
```
provides=('xorg-server' 'X-ABI-VIDEODRV_VERSION=28.0' 'X-ABI-XINPUT_VERSION=26.0' 'X-ABI-EXTENSION_VERSION=11.0' 'x-server')
```
which is incompatible with the arch xorg-server's ABIs. That's why the swap must be transactional — input/video drivers ride along in the same pacman invocation.

### Nvidia notes
- XLibre **>= 25.0.0.16**: proprietary nvidia auto-detected, no config needed
- XLibre **<= 25.0.0.15**: requires `Option "IgnoreABI" "1"` in xorg.conf (turns off the safety check globally — not great)
- nouveau / amdgpu / Intel: install the `xlibre-video-*` equivalent, no extra config

## How it gets installed

XLibre is the last step of the regular install pipeline (`install/xlibre.sh`, run by `install/all.sh`). The same `./install.sh --apply` that lays down the bspwm session also handles the X server swap. Pipeline:

1. Trust the XLibre signing key `0C92313001CFCA27627B9098B97F7C613F359424` (skip if trusted), recorded as `pacman-key` in the manifest
2. Append the `[xlibre-stable]` repo (`https://packages.xlibre.net/arch/stable/$arch`) to `/etc/pacman.conf` (skip if present), backing up `/etc/pacman.conf` in the manifest first. An old `[xlibre]` entry pointing at the retired `x11libre.net` mirror is repointed in place and renamed `[xlibre-stable]`, since that mirror was shut down on 2026-08-12 and a dead repo fails every `pacman -Sy`
3. `sudo pacman -Syu --noconfirm` — a full upgrade rather than bare `-Sy` (Arch does not support partial upgrades)
4. Compute the install set from installed `xorg-*` / `xf86-*` packages — or, if no `xorg-server` is present (a Wayland-only omarchy), install XLibre fresh so the bspwm session has an X server at all
5. Validate every computed target against the synced repo, dropping any with no build (one missing target aborts the *whole* `pacman -S`, which would leave xorg-server in place)
6. Install via `yes | pacman -S --needed` (**not** `--noconfirm`). `xlibre-xserver` declares both `conflicts=` and `provides=` for `xorg-server`, but `--noconfirm` answers the resulting "Remove xorg-server? [y/N]" prompt with the default *No* and aborts with "unresolvable package conflicts". Feeding `yes` resolves the conflict atomically in one transaction.
7. Record every newly installed XLibre package as `pkg`, and every xorg-server/xf86-input/xf86-video package the swap displaced as `pkg-removed` (diffing the pre-swap package snapshot against the post-swap state).

Idempotent: re-running `install.sh --apply` on a fully-migrated system is a no-op (it still repairs a stale repo entry or untrusted key). Dry-run never calls sudo or pacman-key; it previews the computed install set and tracking actions. After it finishes: **reboot**. The running X session is still using the old binary; the swapped files only take effect on next session start.

`bin/nw-omarchy-xlibre-migrate` is a no-op stub until 1.0. Pre-1.0 the rule is "every install starts from a known-good state" — there's no upgrade story yet, so a separate migration tool would be redundant. It will get a body once 1.0+ tags ship and we need to express deltas between them.

## Revert

`nw-omarchy-uninstall --apply` now reverses the tracked swap: it removes the XLibre packages it recorded, restores `/etc/pacman.conf` from the backup, reinstalls the displaced xorg/xf86 packages (`pkg-removed`), and deletes the signing key it trusted. Review with `nw-omarchy-uninstall` (dry-run) first.

Manual revert (e.g. after uninstall or from a TTY):

```bash
sudo pacman -S xorg-server xorg-server-common xf86-input-libinput
```

Pacman prompts "Remove xlibre-xserver? [y/N]" to resolve the conflict — answer **y** (the command above is interactive, so it waits for you). The `[xlibre-stable]` repo entry and signing key are left in place — remove manually if desired:
```bash
sudo sed -i '/^\[xlibre-stable\]/,/^$/d' /etc/pacman.conf
sudo pacman-key --delete 0C92313001CFCA27627B9098B97F7C613F359424
```

## Risk and rollback plan

For a single-GPU Intel/AMD/nouveau box: very low risk. The driver ABI swap is the only failure mode, and pacman rolls the transaction back atomically if something can't resolve.

If the X session refuses to start after reboot:
1. Switch to a TTY (`Ctrl+Alt+F2`)
2. Log in
3. `sudo pacman -S xorg-server xorg-server-common xf86-input-libinput`
4. `sudo systemctl restart sddm`

## Why it runs from `install.sh` (pre-1.0)

Earlier the XLibre swap was gated behind a separate `nw-omarchy-xlibre-migrate --apply` step on the theory that replacing the X server was risky enough to warrant an explicit confirmation. Pre-1.0 we've inverted that: the project's stated target is "omarchy on XLibre", `install.sh --apply` should deliver that target state in one shot, and the migrate script is empty until we have real upgrade deltas to express. Post-1.0 we'll revisit the safety story with proper pre/post hooks and an opt-out flag.

The pipeline still runs xlibre as the **last** install step, after every other config is in place — so a failure during the swap doesn't leave the bspwm session half-set-up. And it's still idempotent: a system already on XLibre short-circuits with `xlibre: already on XLibre — nothing to do.`

### Repo moved from `x11libre.net`

The old `x11libre.net` mirror was shut down on 2026-08-12. The installer now uses the project's `[xlibre-stable]` repo at `https://packages.xlibre.net/arch/stable/$arch` with signing key `0C92313001CFCA27627B9098B97F7C613F359424`. On systems that already have a dead `[xlibre]` section in `/etc/pacman.conf`, it backs up the file, repoints the URL and section name in place, then refreshes pacman's databases.
