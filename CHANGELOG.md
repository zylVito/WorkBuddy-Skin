# Changelog

## 1.2.0

- **WSL entry point (`wb-skin`).** New bash wrapper at the repo root: subcommands
  `install`/`start`/`restore`/`verify`/`shot`/`doctor`/`customize`/`test` drive the
  PowerShell lifecycle through WSL interop, converting WSL paths to Windows paths
  (`wslpath`) and forcing UTF-8 console output. Commands that spawn long-lived
  processes (start/restore/customize) poll for an exit-code sentinel instead of
  waiting on the interop proxy: children started with
  `Start-Process -RedirectStandardOutput` inherit the stdout pipe and would hang
  the proxy forever (verified by experiment).
- **Image themes actually render now (three layered bugs fixed).**
  - The art is now a real `<img id="wb-dream-skin-art">` (z-index:0, `object-fit:cover`,
    dimmed via `filter: brightness()`) instead of a `body::before` CSS background:
    WorkBuddy's renderer loads `file:` URLs in `<img>` but never paints them as CSS
    backgrounds. A negative z-index was equally invisible (behind solid containers),
    and the old `::after` scrim at z-index:-1 never painted at all (removed).
  - `customize-theme.ps1` copies the image to a Windows-LOCAL dir
    (`%LOCALAPPDATA%\WorkBuddySkin\art\<theme>`) and records the absolute path in
    `theme.json` (new `--image-url-dir` in `write-theme.mjs`): when the project lives
    on a UNC path (WSL `\\wsl.localhost`) the renderer refuses `file://` URLs with a
    non-empty host.
  - Under `wb-has-art` the app root and primary shells (incl. grid items, their
    children, and the `:hover` elevation) become translucent so the art shows through
    while cards/inputs keep solid fills.
- **`customize-theme.ps1` hang / false-success fixes.** Applying used
  `Start-Process -Wait`, which waits for the started process AND ALL ITS DESCENDANTS —
  the injector daemon never exits, so a successful apply hung forever (and a failed
  one printed "done" anyway). Now invokes start.ps1 with `&`, checks `$LASTEXITCODE`,
  and `exit` in script branches became `return`/`throw` so wrappers can observe results.
- **Config copy no longer leaks into the caller's cwd.** `Set-WorkBuddyConfigValue` and
  `Restore-WorkBuddyConfigBackup` guarded the recovery-copy with `$null -ne`, but an
  unprovided `[string]` parameter defaults to EMPTY STRING in Windows PowerShell 5.1 —
  `$null -ne ''` is true, so every call dropped a copy of the config into the current
  directory. (This is where the committed repo-root `settings.json`/`lf.json` came from.)
  Both guards are now truthiness checks.
- **Tolerate slow injector shutdown.** `Stop-WorkBuddyRecordedInjector` polls up to 10s
  instead of a single 5s wait — a UNC-hosted node.exe takes several seconds to tear
  down and was misreported as "did not stop".
- **Encoding: UTF-8 BOM for non-ASCII ps1.** `common.ps1`, `config-utf8.ps1` and
  `doctor.ps1` now carry a BOM (`customize-theme.ps1` already did): Windows PowerShell
  5.1 reads BOM-less files as ANSI and mangles non-ASCII text (doctor title, Chinese
  strings). With the wrapper forcing UTF-8 output, WSL terminals show no mojibake.
- **Docs & hygiene.** New "WSL usage" section in both READMEs; image-theme mechanism
  description (data URL → file:// URL → `<img>`) synchronized across README/
  README_CN/AGENTS/SKILL/write-theme.mjs; removed repo-root test leftovers
  `settings.json`/`lf.json`.
- Bumped `SKIN_VERSION` to `1.2.0`.

## 1.1.0

- **Image themes (port of Codex Dream Skin).** Themes can now carry a background
  image. `renderer-inject.js` turns a theme's `image` field into a `--wb-art` data-URL
  variable; `aurora.css` paints it full-screen behind all content with a dark gradient
  scrim. Image themes live in a folder (`assets/themes/<name>/theme.json` + image); plain
  color themes stay as a single `assets/themes/<name>.json`. The injector resolves both
  layouts.
- **`write-theme.mjs`** (Node, zero deps): copies an image into the theme folder and emits
  a `theme.json` with the matching `--wb-*` palette.
- **`customize-theme.ps1`** (Windows): opens a file picker, writes the theme, then
  hot-applies it via `start.ps1 -Theme custom`. Also accepts inline `-Image`/`-Name`/
  `-Accent*`/`-Theme`/`-NoApply`.
- **Window-edge border alignment.** Added the 1px window-edge hairline (matches
  WorkBuddy's built-in dark) plus a top-bar / title-bar bottom divider via inset shadow,
  so the custom dark skin no longer leaves a bright residual line at the top of the window.
- **Fix:** `renderer-inject.js` no longer ignored the `version` parameter (used the
  placeholder directly); now `const VERSION = version`.
- Bumped `SKIN_VERSION` to `1.1.0`.

## 1.0.0

- Initial Windows standalone WorkBuddy skin: install / start / restore / verify / doctor /
  tests, CDP injection (watch/once/remove/verify + self-heal), loopback validation, port
  ownership, operation lock, state persistence, rollback. Multi-theme skeleton
  (`skins/` + `themes/`). Theme JSON drives `--wb-*` CSS variables.
