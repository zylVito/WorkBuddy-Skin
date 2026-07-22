---
name: workbuddy-skin
description: Apply / customize / troubleshoot preset skins for the WorkBuddy desktop app on Windows — live CDP injection, image presets (milky/noir/muse), decorations.
---

# WorkBuddy Skin (Windows)

Runtime-only skin for the WorkBuddy desktop app on Windows. No `app.asar`, binary,
signature, API key, or Base URL is ever modified — everything is injected live via CDP.

The product is **presets**: curated theme folders under `assets/themes/` carry the whole
design (palette + art treatment + decorations). The user only picks a preset and,
optionally, swaps the background image. Pure recoloring is NOT the goal — WorkBuddy's
built-in dark/light modes already cover that.

- `milky/` — light frosted glass; for bright images (photos, light illustrations)
- `noir/` — dark glass + gold accents; for dark/moody images
- `muse/` — pastel beat + sticker decorations (demo of the decoration layer)
- `aurora.json` (flat) — plain dark fallback theme

## When to use
- User wants to launch WorkBuddy with a preset skin.
- User wants to put their own picture behind WorkBuddy (`customize`).
- User wants to verify / restore / doctor the skin.

## Core flow
```powershell
cd workbuddy-skin
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -Theme milky -PromptRestart
```

## Image theme (most-asked): swap the picture on a preset
```powershell
# GUI picker -> clone preset -> hot apply
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -Preset milky -PromptRestart
# or inline
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -Preset noir -Image "C:\Pictures\wp.jpg" -PromptRestart
```
- `write-theme.mjs --preset <id>` CLONES the preset's `theme.json` (palette + art
  treatment inherited); only the image and explicitly passed fields are overridden.
  `-Accent*` are optional overrides.
- Image themes live in `assets/themes/<name>/` (`theme.json` + image). The image shows as a
  full-screen `<img>` (file:// URL, themed filter); `customize-theme.ps1` copies it to
  `%LOCALAPPDATA%\WorkBuddySkin\art\` and records the absolute path so UNC/WSL projects work.

## Theme JSON anatomy
- `colors.*` — each key becomes a `--wb-*` CSS variable consumed by the engine CSS
  (`skins/aurora.css`; mode-agnostic, dark/light/glass all run through it).
- `art` — `{filter, position, glassBlur}`: backdrop `<img>` filter/position and the
  frosted-glass blur of the translucent shells (`colors.surface-glass*`).
- `decorations` — sticker images `[{image, position, offset, width, opacity, rotate}]`
  rendered in the fixed pointer-events:none chrome overlay.

## Safety musts
- CDP is loopback-only (`127.0.0.1`); never accept a non-loopback listener.
- Never modify anything under the WorkBuddy install directory.
- `restore.ps1 -PromptRestart` removes the live skin and closes the CDP port.

## Verify / troubleshoot
- `verify.ps1 -ScreenshotPath ./skin.png` to confirm injection + screenshot.
- `doctor.ps1` for environment self-check.
- If a reload drops the skin, check `%LOCALAPPDATA%\WorkBuddySkin\injector-error.log`.
- Bump `SKIN_VERSION` in `scripts/injector.mjs` for any release-worthy change and log it in
  `CHANGELOG.md`.
