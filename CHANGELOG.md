# Changelog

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
