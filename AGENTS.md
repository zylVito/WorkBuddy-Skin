# Repository Guidelines

This file guides AI agents and contributors working inside `workbuddy-skin/`, the
standalone WorkBuddy desktop skinning project. It mirrors the conventions of the parent
`Codex-Dream-Skin` repository but is scoped to this subproject.

## Project Structure & Module Organization

- `scripts/` holds the Windows lifecycle: `common.ps1` (shared helpers: locks, port/
  process/CDP discovery, state), `config-utf8.ps1` (safe UTF-8 config transactions),
  `injector.mjs` (Node CDP injector), and the lifecycle entry points `install.ps1`,
  `start.ps1`, `restore.ps1`, `verify.ps1`, `doctor.ps1`, plus `customize-theme.ps1`
  (Windows GUI: pick an image -> write a theme -> hot-apply) and `write-theme.mjs`
  (zero-dep Node helper that copies an image and emits `theme.json`).
- `assets/` holds the injected payload: `renderer-inject.js` (the IIFE that runs inside
  the WorkBuddy renderer), `skins/aurora.css` (the mode-agnostic theme ENGINE that only
  consumes `--wb-*` variables — dark/light/glass all run through it), and `themes/`
  (the single source of truth for colors and art treatment: flat `aurora.json`, image
  preset folders `milky/` and `noir/` with `theme.json` + default `art.svg`).
- `tests/run-tests.ps1` runs the regression suite: config transactions, encoding
  hardening, concurrent-edit detection, loopback CDP validation, argument quoting, state
  safety, injector self-test/payload, lifecycle-script parsing, and doctor check
  accumulation.
- `wb-skin` (bash, executable) is the WSL entry point: it forwards subcommands
  (`install`/`start`/`restore`/`verify`/`shot`/`doctor`/`customize`/`test`) to the ps1
  scripts via WSL interop, translating WSL paths to Windows paths and forcing UTF-8
  console output.
- `docs/` holds `platforms.md` (Windows notes + macOS port plan) and `qa-inventory.md`
  (coverage matrix and known gaps).
- `REVIEW.md` records the design review and confirmed findings.

There is no `macos/` tree yet; the asset payloads are portable and a macOS port only
needs a shell launcher + `common.sh` (see `docs/platforms.md`).

## Build, Test, and Development Commands

- `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-tests.ps1` — run the
  full regression suite. Must pass before any change is considered done.
- `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/doctor.ps1` — runtime
  self-check of Node, WorkBuddy install, project files, injector self-test/payload,
  port, state, and CDP validation.
- `node scripts/injector.mjs --self-test` — loopback CDP URL/target validation.
- `node scripts/injector.mjs --check-payload` — verifies `aurora.css` +
  `renderer-inject.js` + `aurora.json` build with no leftover placeholders.
- `node --check scripts/injector.mjs` and `node --check assets/renderer-inject.js` —
  syntax validation.

Do not bypass failing checks. Document platform-only test blockers in the PR.

## Coding Style & Naming Conventions

- Two-space indentation in PowerShell, JavaScript, JSON, and CSS. Shell/PowerShell entry
  points use `$ErrorActionPreference = 'Stop'`; Node files use ESM (`import`).
- Follow existing kebab-case / camelCase split: `injector.mjs`, `renderer-inject.js`,
  `aurora.css`; PowerShell uses `Verb-Noun` cmdlet naming (`Get-WorkBuddyInstall`,
  `Test-WorkBuddyPortOwner`).
- Prefer existing platform helpers over new dependencies. The project has zero runtime
  dependencies — keep it that way.
- PowerShell files containing non-ASCII text MUST be saved as UTF-8 **with BOM**:
  Windows PowerShell 5.1 reads BOM-less files as ANSI and mangles non-ASCII content
  (Chinese strings, em dashes). File-editing tools may silently drop the BOM when
  rewriting — re-check with `head -c3 file.ps1 | xxd -p` (expect `efbbbf`) after edits.
- Keep comments short and focused on safety or non-obvious behavior (e.g. why
  `-ArgumentList` is NOT used with the `&` call operator, why `$script:` scope is
  required when accumulating across function calls).

## Theme System

- `themes/*.json` is the single source of truth for colors AND art treatment.
  `renderer-inject.js`'s `applyTheme` maps every `colors` key to a `--wb-{key}` CSS
  variable (inline on `<html>`, overriding the stylesheet fallback). `skins/*.css`
  must only `var(--wb-*)`, never hardcode a color that also exists in the theme JSON.
- **Art treatment.** A theme may declare an `art` object: `filter` (CSS filter for the
  backdrop `<img>`), `position` (`object-position`), and `glassBlur` (backdrop-filter
  strength of the translucent shells). `applyTheme` maps them to `--wb-art-filter`,
  `--wb-art-position`, `--wb-glass-blur` with set-or-remove semantics (a hot-switched
  theme that omits a field falls back to the CSS default, never to the previous theme).
- **Image themes.** A theme may declare an `image` field. The injector hands the image
  to the renderer as a `file://` URL — not a data URL, because Chromium drops oversized
  inline custom properties — and `renderer-inject.js` shows it as a full-screen
  `<img id="wb-dream-skin-art">` (z-index:0, themed via `--wb-art-filter`):
  WorkBuddy's renderer loads `file:` URLs in `<img>` but does not paint them as CSS
  backgrounds, and a negative z-index falls behind solid containers. `aurora.css` turns
  the app root and primary shells translucent under `wb-has-art` (grid items, their
  children and the `:hover` elevation included) so the art shows through; the glass
  colors come from `colors.surface-glass` / `colors.surface-glass-hover`.
  `customize-theme.ps1` copies the image to a Windows-local dir
  (`%LOCALAPPDATA%\WorkBuddySkin\art\<theme>`) and records the absolute path in
  `theme.json`, because a UNC-hosted project (`\\wsl.localhost`) produces `file://`
  URLs with a non-empty host that the renderer refuses. Manually placed images under
  `assets/themes/<name>/` still work when the project is on a local drive.
  Image themes therefore live in a **folder** `assets/themes/<name>/` (`theme.json` +
  image); plain color themes stay as a single `assets/themes/<name>.json` (flat). The
  injector's `resolveThemePath` resolves both layouts. Image payloads are capped at 12 MB.
  **One glass layer per region** (measured on WorkBuddy 5.2.6): nested translucent
  shells compound to near-opaque and erase the art. In art mode all shells go
  transparent; the glass lives on the `gridViewItem` panels (home) or the outer shells
  (chat, when `wb-art-grid` is off — renderer-inject toggles that class).
  WorkBuddy's own styles include high-specificity `!important` text rules (e.g.
  `.conversation-agent-card [class*="title"]:not(...)` at (0,5,0)) — our overrides
  double attribute selectors (0,5,1) or mirror the selector (0,6,1) to win.
  WorkBuddy also uses the `--wb-*` namespace internally (e.g.
  `--wb-todo-menu-text-default`): no collisions so far, but check before adding keys.
- **Presets.** `milky/` (light frosted glass, for bright images) and `noir/` (dark
  glass + gold accents, for dark images) are the curated presets; each ships an
  abstract SVG `art.svg` as default art so the preset works out of the box.
  `customize-theme.ps1 -Preset <id>` (default `milky`) makes `write-theme.mjs --preset`
  CLONE the preset's `theme.json` — palette and art treatment are inherited, only the
  image and explicitly passed fields (`--name`/`--tagline`/`--quote`/`--accent*`)
  are overridden. Presets are the product; accent overrides are the only supported
  per-user tweak.
- **Decorations.** A theme may declare a `decorations` array of sticker images:
  `{ image, position, offset, width, opacity, rotate }` where `position` is
  `top-left|top-right|bottom-left|bottom-right` and `offset` is `[x, y]` px from that
  corner. The injector rewrites relative image paths to absolute `file://` URLs (same
  UNC-host rule as the art); `renderer-inject.js` renders them as `<img>` inside the
  fixed `pointer-events:none` chrome overlay, re-rendering only when the declaration
  signature changes. `muse/` is the demo preset (`deco/star.svg` + `deco/heart.svg`).
- The CSS fallback palette in `skins/aurora.css` is a safety net for when the theme JSON
  fails to load — keep its values in sync with `themes/aurora.json` if you edit either.
- When adding a **color** theme, add matching `themes/<name>.json` + `skins/<name>.css` and
  launch with `-Theme <name> -Skin <name>`. For an **image** theme, use the folder layout
  above (or run `customize-theme.ps1 -Preset <preset>`).

## Testing Guidelines

- Tests must cover changed install, start, inject, verify, pause, and restore behavior.
- Configuration tests must include Chinese/non-ASCII project names and prove unrelated
  JSON content survives install/restore.
- Never rewrite config through an encoding-dependent API; require strict UTF-8 (no BOM,
  UTF-16 rejected), atomic writes, and a recoverable byte-exact backup.
- `run-tests.ps1` section 8 parse-checks every `scripts/*.ps1` via
  `[scriptblock]::Create`; section 9 asserts `doctor.ps1` emits at least 6 check lines
  (guards the `$script:` scope accumulation trap). Any new lifecycle script or doctor
  check must keep both green.
- For renderer or CSS changes, run `--check-payload` and, where feasible, live
  verification inspecting both the conversation and detail routes.

## Commit & Pull Request Guidelines

- Prefer `type(scope): summary`, e.g. `fix(restore): use splatting for injector --remove`
  or `feat(theme): add dusk skin`.
- Complete the PR description with: platform, rationale, actual test results
  (`run-tests.ps1` + `doctor.ps1` output), linked issues, and screenshots for visual
  changes.
- Do not include private chats, API keys, `auth.json`, customer data, or anything under
  the WorkBuddy install directory.

## Security & Release Notes

- CDP must remain loopback-only. Never disable `Test-WorkBuddyPortOwner` or accept a
  non-loopback listener.
- Never modify WorkBuddy's official `app.asar`, `WorkBuddy.exe`, signatures, API keys, or
  Base URLs. The skin is pure runtime injection.
- `remote-allow-origins:"*"` is WorkBuddy's own setting. Document the loopback-only
  mitigation; advise users to close the port (quit WorkBuddy or run `restore.ps1`) on
  shared machines.
- Bump `SKIN_VERSION` in `scripts/injector.mjs` for release-worthy work, and note
  user-visible changes in `REVIEW.md` or a future `CHANGELOG.md`.
