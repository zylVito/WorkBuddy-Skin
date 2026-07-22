# WorkBuddy Skin (Windows)

A standalone project that skins the **WorkBuddy** desktop app on Windows with curated
**preset skins** (light frosted-glass `milky`, dark `noir`, pastel `muse`, plus the plain
dark fallback `aurora`), applied **live at runtime** via the Chromium DevTools Protocol
(CDP). It does not modify `app.asar`, the WorkBuddy binary, signatures, API keys, or any
Base URL. This is the WorkBuddy counterpart of `Codex-Dream-Skin` and is fully
independent of it.

The product is **presets**: each one bundles the whole design — palette, translucent
glass shells, backdrop filter, sticker decorations. The user picks a preset and,
optionally, swaps the background image. Pure recoloring is NOT the goal: WorkBuddy's
built-in dark/light modes already cover that well.

A Chinese version of this document is available at [README_CN.md](README_CN.md).

## How it works

1. WorkBuddy is launched once with the env var `WORKBUDDY_REMOTE_DEBUGGING_PORT` set.
   WorkBuddy reads this (regex `\d+`) and opens a **loopback-only** CDP endpoint
   (`127.0.0.1`), appending `remote-debugging-port` and `remote-allow-origins:*`.
2. A small Node injector (`scripts/injector.mjs`) connects to that endpoint, finds the
   WorkBuddy renderer page (probe: `file://` / `vscode-file://` + `body.agent-ui-theme`
   / `html.vscode-light` + antd / `#root`), and injects:
   - `assets/skins/aurora.css` — the mode-agnostic theme engine (dark/light/glass)
   - `assets/renderer-inject.js` — a self-healing injector (MutationObserver)
   - `assets/themes/<preset>/` — the **single source of truth** for colors + art treatment
3. `renderer-inject.js` maps every key in `theme.colors` to a `--wb-*` CSS variable, and
   the `art` object (`filter`/`position`/`glassBlur`) to the backdrop filter, art
   position, and glass blur — so the theme JSON, not a hardcoded palette, drives the
   look. Changing skins = picking a preset; no CSS change needed.
4. A watch daemon keeps re-injecting on every page reload / new window, and stops itself
   if the original browser identity goes away (single-instance lock safety).

## Safety model

- **Loopback only.** The CDP endpoint is verified to bind `127.0.0.1`/`::1`; any public
  or `0.0.0.0` bind is rejected by `Test-WorkBuddyPortOwner` before anything is injected.
- **Port ownership.** `Get-NetTCPConnection` confirms the listener process is actually
  WorkBuddy — a foreign process squatting on the port is rejected.
- **Identity pinning.** The injector pins the browser id from `/json/version` and refuses
  to inject into a page whose CDP identity changed.
- **Operation lock.** A per-user mutex prevents two install/start/restore/verify runs
  from colliding.
- **Exact-byte config safety.** If you opt into base-theme alignment, settings are backed
  up byte-for-byte (strict UTF-8, no BOM; UTF-16 rejected) and written atomically;
  concurrent modifications abort the write.
- **Rollback.** Every lifecycle script rolls back on failure (stops injector, removes the
  live skin, relaunches plain WorkBuddy).
- **No app modification.** Nothing under the WorkBuddy install directory is ever written
  to. Quitting WorkBuddy closes the CDP port; nothing persists.

> `remote-allow-origins:"*"` is WorkBuddy's own setting (not ours). Because the endpoint
> is bound to `127.0.0.1` it is only reachable from your machine, but **do not leave it
> running on a shared/public/multi-user machine**. Use `restore.ps1` or just quit
> WorkBuddy when done.

## Layout

```
workbuddy-skin/
├─ assets/
│  ├─ renderer-inject.js      # injected IIFE: maps theme -> --wb-* vars + self-heal
│  ├─ skins/aurora.css        # mode-agnostic theme engine (consumes --wb-*)
│  └─ themes/
│     ├─ aurora.json          # plain dark fallback theme (flat)
│     ├─ milky/               # preset: light frosted glass (bright images)
│     ├─ noir/                # preset: dark glass + gold accents (dark images)
│     ├─ muse/                # preset: pastel + sticker decorations
│     └─ custom/              # user theme written by customize (folder)
├─ scripts/
│  ├─ common.ps1              # locks, port/process/CDP discovery, state
│  ├─ config-utf8.ps1         # safe UTF-8 config transactions
│  ├─ injector.mjs            # CDP injector (watch/once/remove/verify + self-test)
│  ├─ install.ps1             # validate env + shortcuts (+optional base theme)
│  ├─ start.ps1               # launch+inject, state, verify
│  ├─ restore.ps1             # remove skin (--remove), close CDP, rollback, relaunch
│  ├─ verify.ps1              # verify live skin + optional screenshot
│  ├─ doctor.ps1              # runtime self-check
│  ├─ customize-theme.ps1     # pick preset + image -> clone -> hot-apply (Windows GUI)
│  └─ write-theme.mjs         # Node helper: copy image + clone preset theme.json (zero deps)
├─ tests/run-tests.ps1        # config/state/CDP/lifecycle/doctor regression suite
├─ wb-skin                    # WSL entry (bash): forwards subcommands to the ps1 scripts
├─ docs/
│  ├─ platforms.md            # Windows notes + macOS port status
│  └─ qa-inventory.md         # test/coverage inventory
├─ REVIEW.md                  # design review + known findings
├─ AGENTS.md                  # repository guidelines for contributors
└─ README.md / README_CN.md   # this file (EN) + Chinese version
```

## Quick start (Windows)

```powershell
cd workbuddy-skin
# 1. install: creates Desktop + Start Menu shortcuts (no app change needed)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install.ps1

# 2. launch with a skin (default aurora; pick a preset with -Theme milky/noir/muse;
#    asks before restarting an open WorkBuddy window)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme milky -PromptRestart

# 3. verify / screenshot
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify.ps1 -ScreenshotPath ./skin.png

# 4. restore (remove skin + close CDP, then reopen plain WorkBuddy)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/restore.ps1 -PromptRestart

# 5. runtime self-check
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/doctor.ps1

# 6. regression tests
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-tests.ps1
```

## WSL usage

The project also works from WSL: the `wb-skin` bash wrapper at the repo root drives the
Windows PowerShell lifecycle through WSL interop, translating WSL paths to Windows paths
and fixing the console encoding to UTF-8:

```bash
cd /path/to/workbuddy-skin       # this project (e.g. /www/wwwroot/WorkBuddy-Skin)
./wb-skin install                # install (validate env + shortcuts)
./wb-skin start -Theme milky -PromptRestart   # launch WorkBuddy with a preset skin
./wb-skin shot                   # verify + screenshot (written back to ./skin.png in WSL)
./wb-skin restore -PromptRestart # remove the skin and close the CDP port
./wb-skin doctor                 # runtime self-check
./wb-skin test                   # regression suite

# image theme: clone a preset and swap the picture; -Image accepts a WSL path,
# omit it for the Windows GUI file picker
./wb-skin customize -Preset milky -Image ~/Pictures/wp.jpg -PromptRestart
```

- Requires WSL interop (on by default; `powershell.exe` must be on PATH).
- The WorkBuddy install is auto-discovered (including `D:\WorkBuddy`); all other args
  pass through to the underlying ps1 unchanged.
- State and logs stay on the Windows side under `%LOCALAPPDATA%\WorkBuddySkin\`.

### Port

Default CDP port is `9341`. Override with `-Port <n>` (1024–65535) on any script. The
saved port is remembered in state; re-running uses the same port unless you pass `-Port`
explicitly. If the default port is taken by an unverified listener, `start.ps1` picks the
next free loopback port automatically.

### Base-theme alignment (optional)

WorkBuddy is skinned purely at runtime, so **no config change is required**. If you also
want the **base** appearance pinned to dark, pass `-AlignBaseTheme` to install; it only
acts if your settings already contain an `appearance.theme` key and backs them up first.
`-RestoreBaseTheme` / `-RecoverConfigBackup` on restore put them back.

## Preset skins

Each preset bundles the whole design — palette, glass-shell translucency, backdrop
filter, decorations — and works out of the box (an abstract SVG default art is included):

- `milky` — **light frosted glass**: translucent white shells + blur; for bright photos
  and light illustrations.
- `noir` — **dark texture**: dark glass + gold accents; for dark/moody photos.
- `muse` — **pastel beat**: pastel palette + star/heart stickers (decoration demo).
- `aurora` — **plain dark**: the no-image fallback theme (default).

```powershell
# launch with a preset
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme milky -PromptRestart
```

Image-theme mechanics: `assets/renderer-inject.js` turns the theme's `image` field (a
`file://` URL) into a full-screen `<img>` (z-index 0, filtered per `art.filter`) —
WorkBuddy's renderer does not paint `file:` URLs used as CSS backgrounds, but loads them
fine in `<img>`. Under an image theme the shells become translucent glass (theme-defined
alpha + blur) while cards/inputs stay solid, keeping text readable.

### Swap the picture (customize)

```powershell
# Opens a file picker, clones the milky preset with your image, then hot-applies
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -Preset milky -PromptRestart
```

Or pass everything inline (no dialog):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 `
  -Preset noir -Image "C:\Pictures\wallpaper.jpg" -PromptRestart
```

`customize-theme.ps1` calls `write-theme.mjs --preset`, which **clones** the preset's
`theme.json` (palette + art treatment inherited) and only swaps the image; `-Accent*` are
optional accent overrides, and `-Name`/`-Tagline`/`-Quote` change the theme texts. The
image is copied into a Windows-local dir (`%LOCALAPPDATA%\WorkBuddySkin\art\<theme>`) and
recorded by absolute path — on a UNC project (WSL `\\wsl.localhost`) the renderer refuses
`file://` URLs with a non-empty host. It then re-runs `start.ps1 -Theme custom`,
hot-swapping the running skin. Use `-NoApply` to only generate the theme without
applying, or `-Theme <name>` to write a named theme folder instead of `custom`.

### Manual image theme

1. Copy a preset folder (e.g. `assets/themes/milky/`) to `assets/themes/<name>/`.
2. Drop a JPG/PNG/WebP (<= 12 MB, ideally >= 1600px wide) inside and point `theme.json`'s
   `"image"` at it (optionally tweak `art.filter`/`art.position`/`art.glassBlur`).
3. Launch: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme <name>`.

> The macOS Codex project used the same `image` mechanism. This port originally embedded the
> picture as a data URL inside the injected payload, but Chromium drops inline custom
> properties beyond ~2–3 MB; it now passes a `file://` URL to the image instead, still
> capped at 12 MB.

## Recoloring / adding a theme

Colors live in the theme JSON under `colors`. Each key becomes a `--wb-*` CSS variable
consumed by the mode-agnostic engine `skins/aurora.css` (e.g. `colors.accent` →
`--wb-accent`). The `art` object controls the backdrop filter (`filter`), art position
(`position`), and glass blur (`glassBlur`); the `decorations` array declares stickers
(`{image, position, offset, width, opacity, rotate}` — position is a corner, offset the
`[x, y]` px from it). A new theme = a new `assets/themes/<name>/` folder + `theme.json`;
no CSS change needed. The CSS fallback palette only applies if the theme JSON fails to load.

## Requirements

- Windows 10/11
- Node.js 22+ (auto-discovered from PATH, else the managed runtime under
  `%USERPROFILE%\.workbuddy\binaries\node\versions`)
- WorkBuddy desktop app installed (auto-discovered; pass `-WorkBuddyPath` to override)

## Troubleshooting

- **start.ps1 says WorkBuddy is open without a CDP endpoint** — WorkBuddy's
  single-instance lock means the debug port is only read at startup. Allow it to restart
  (`-PromptRestart` or `-RestartExisting`), or close WorkBuddy yourself first.
- **doctor.ps1 shows all-green but no skin appears** — the doctor checks the environment,
  not a live injection. Run `start.ps1` to actually inject; then `verify.ps1`.
- **Skin disappears after a reload** — the watch daemon should re-inject automatically. If
  not, check `%LOCALAPPDATA%\WorkBuddySkin\injector-error.log` and restart via `start.ps1`.
- **restore left a stale state** — `restore.ps1` archives (never deletes) stale state
  files under `%LOCALAPPDATA%\WorkBuddySkin\`. Inspect or remove manually if needed.

## macOS

Not yet implemented. See `docs/platforms.md` for the planned port. The asset payloads
(`aurora.css`, `renderer-inject.js`, theme JSON, `injector.mjs`) are portable and only
need a thin launcher that sets the same env var and runs the injector.

## Status

Windows lifecycle is complete and at parity with (and in places beyond) the Codex
reference: install / start / restore / verify / doctor / tests, with port-ownership
validation, operation locks, state persistence, and rollback. The preset skin system
(milky/noir/muse + clone-based customize + decoration layer) is in place. See
`REVIEW.md` for the design review and `docs/qa-inventory.md` for the coverage matrix.
macOS is the main remaining gap.
