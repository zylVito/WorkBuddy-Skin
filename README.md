# WorkBuddy Skin (Windows)

A standalone project that skins the **WorkBuddy** desktop app on Windows with a dark,
fully restyled "Aurora" theme applied **live at runtime** via the Chromium DevTools
Protocol (CDP). It does not modify `app.asar`, the WorkBuddy binary, signatures, API
keys, or any Base URL. This is the WorkBuddy counterpart of `Codex-Dream-Skin` and is
fully independent of it.

A Chinese version of this document is available at [README_CN.md](README_CN.md).

## How it works

1. WorkBuddy is launched once with the env var `WORKBUDDY_REMOTE_DEBUGGING_PORT` set.
   WorkBuddy reads this (regex `\d+`) and opens a **loopback-only** CDP endpoint
   (`127.0.0.1`), appending `remote-debugging-port` and `remote-allow-origins:*`.
2. A small Node injector (`scripts/injector.mjs`) connects to that endpoint, finds the
   WorkBuddy renderer page (probe: `file://` / `vscode-file://` + `body.agent-ui-theme`
   / `html.vscode-light` + antd / `#root`), and injects:
   - `assets/skins/aurora.css` — the full styling
   - `assets/renderer-inject.js` — a self-healing injector (MutationObserver)
   - `assets/themes/aurora.json` — the **single source of truth** for colors
3. `renderer-inject.js` maps every key in `theme.colors` to a `--wb-*` CSS variable, so
   the theme JSON — not a hardcoded palette — drives the look. Edit `aurora.json` to
   recolor the skin; no CSS change needed.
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
│  ├─ skins/aurora.css        # full-coverage dark theme (consumes --wb-*)
│  └─ themes/
│     ├─ aurora.json          # palette: the single source of truth (flat theme)
│     └─ custom/              # image theme (folder): theme.json + background image
├─ scripts/
│  ├─ common.ps1              # locks, port/process/CDP discovery, state
│  ├─ config-utf8.ps1         # safe UTF-8 config transactions
│  ├─ injector.mjs            # CDP injector (watch/once/remove/verify + self-test)
│  ├─ install.ps1             # validate env + shortcuts (+optional base theme)
│  ├─ start.ps1               # launch+inject, state, verify
│  ├─ restore.ps1             # remove skin (--remove), close CDP, rollback, relaunch
│  ├─ verify.ps1              # verify live skin + optional screenshot
│  ├─ doctor.ps1              # runtime self-check
│  ├─ customize-theme.ps1     # pick an image -> write theme -> hot-apply (Windows GUI)
│  └─ write-theme.mjs         # Node helper: copy image + emit theme.json (zero deps)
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

# 2. launch with the skin (asks before restarting an open WorkBuddy window)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -PromptRestart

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
./wb-skin start -PromptRestart   # launch WorkBuddy with the skin
./wb-skin shot                   # verify + screenshot (written back to ./skin.png in WSL)
./wb-skin restore -PromptRestart # remove the skin and close the CDP port
./wb-skin doctor                 # runtime self-check
./wb-skin test                   # regression suite

# image theme: -Image accepts a WSL path; omit it for the Windows GUI file picker
./wb-skin customize -Image ~/Pictures/wp.jpg -Name "星空" -PromptRestart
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

## Image themes

The Aurora skin can use a background photo, exactly like the original Codex Dream
Skin. Two pieces make it work:

- `assets/renderer-inject.js` turns the theme's `image` field (a `file://` URL) into a
  full-screen `<img>` (z-index 0, dimmed via `filter`) — WorkBuddy's renderer does not
  paint `file:` URLs used as CSS backgrounds, but loads them fine in `<img>`. Under an
  image theme the shells go translucent while cards/inputs stay solid, keeping text
  readable.
- A theme that carries an image lives in a **folder**: `assets/themes/<name>/`
  with `theme.json` + the image file. Plain color themes stay as a single
  `assets/themes/<name>.json` (flat) — the injector resolves both layouts.

### Configure an image theme (Windows GUI)

```powershell
# Opens a file picker, writes the theme, then hot-applies it
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -PromptRestart
```

Or pass everything inline (no dialog):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 `
  -Image "C:\Pictures\wallpaper.jpg" -Name "星空" -Accent "#5b8cff" -PromptRestart
```

`customize-theme.ps1` calls `write-theme.mjs`, which copies the image into a Windows-local
dir (`%LOCALAPPDATA%\WorkBuddySkin\art\<theme>`) and records the absolute path in
`theme.json` — on a UNC project (WSL `\\wsl.localhost`) the renderer refuses `file://`
URLs with a non-empty host. It then re-runs `start.ps1 -Theme custom`, hot-swapping the
running skin to the new background. Use `-NoApply` to only generate the theme without
applying, or `-Theme <name>` to write a named theme folder instead of `custom`.

### Manual image theme

1. Drop a JPG/PNG/WebP (<= 12 MB, ideally >= 1600px wide) into `assets/themes/custom/`.
2. Edit `assets/themes/custom/theme.json` and set `"image": "<filename>"` (optionally
   tweak the `colors.*` accents).
3. Launch: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme custom`.

> The macOS Codex project used the same `image` mechanism. This port originally embedded the
> picture as a data URL inside the injected payload, but Chromium drops inline custom
> properties beyond ~2–3 MB; it now passes a `file://` URL to the image instead, still
> capped at 12 MB.

## Recoloring / adding a theme

Colors live in `assets/themes/aurora.json` under `colors`. Each key becomes a `--wb-*`
CSS variable consumed by `aurora.css` (e.g. `colors.accent` → `--wb-accent`). To add a
second **color** theme, drop `assets/themes/<name>.json` + `assets/skins/<name>.css` and
launch with `-Theme <name> -Skin <name>`. For an **image** theme, use a folder
(`assets/themes/<name>/theme.json` + image) as described above. The CSS fallback
palette in `aurora.css` only applies if the theme JSON fails to load.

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
(`aurora.css`, `renderer-inject.js`, `aurora.json`, `injector.mjs`) are portable and only
need a thin launcher that sets the same env var and runs the injector.

## Status

Windows lifecycle is complete and at parity with (and in places beyond) the Codex
reference: install / start / restore / verify / doctor / tests, with port-ownership
validation, operation locks, state persistence, and rollback. See `REVIEW.md` for the
design review and `docs/qa-inventory.md` for the coverage matrix. macOS is the main
remaining gap.
