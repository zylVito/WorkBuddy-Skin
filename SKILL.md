---
name: workbuddy-skin
description: Apply / customize / troubleshoot the WorkBuddy desktop dark skin (Aurora) on Windows — live CDP injection, color + image themes, borders.
---

# WorkBuddy Skin (Windows)

Runtime-only dark skin for the WorkBuddy desktop app on Windows. No `app.asar`, binary,
signature, API key, or Base URL is ever modified — everything is injected live via CDP.

## When to use
- User wants to launch WorkBuddy with the Aurora dark skin.
- User wants to recolor the skin or add a **background image** theme (like Codex Dream Skin).
- User reports a visual gap vs WorkBuddy's built-in dark (e.g. a missing window-edge border).
- User wants to verify / restore / doctor the skin.

## Core flow
```powershell
cd workbuddy-skin
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start.ps1 -PromptRestart
```

## Image theme (most-asked)
```powershell
# GUI picker -> write theme -> hot apply
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -PromptRestart
# or inline
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/customize-theme.ps1 -Image "C:\Pictures\wp.jpg" -Name "星空" -Accent "#5b8cff" -PromptRestart
```
- Image themes live in `assets/themes/<name>/` (`theme.json` + image). The image shows as a
  full-screen `<img>` (file:// URL, dimmed via filter); `customize-theme.ps1` copies it to
  `%LOCALAPPDATA%\WorkBuddySkin\art\` and records the absolute path so UNC/WSL projects work.
- `write-theme.mjs` is the zero-dep Node helper that copies the image and emits `theme.json`.

## Recolor without image
Edit `assets/themes/aurora.json` `colors.*` (each key -> `--wb-*` CSS variable consumed by
`aurora.css`). No CSS edit needed.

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
