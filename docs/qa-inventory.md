# QA inventory — WorkBuddy Skin

Covers what is tested, where, and the known gaps. Run everything with
`tests/run-tests.ps1` (automated) plus `doctor.ps1` (live environment).

## Automated tests (`tests/run-tests.ps1`)

| Area | Covered | Notes |
| --- | --- | --- |
| Config transaction | Set nested key, exact-byte backup, restore, unrelated-key + non-ASCII safety | JSON settings instead of TOML |
| Absent key | `Set-WorkBuddyConfigValue` returns `$false` (skip) when key missing and `-AllowCreate` absent | Mirrors the "no appearance key" reality |
| LF preservation | Backup/restore keeps LF-only line endings | |
| Config archive | Completed backup archived after restore for safe reinstall | |
| Exact recovery | `-RecoverConfigBackup` restores original bytes + keeps replaced content snapshot | |
| Encoding hardening | Invalid UTF-8 rejected; UTF-16 (BOM + BOM-less) rejected before backup | No silent transcode |
| Concurrent edit | `Assert-WorkBuddyFileUnchanged` + conditional atomic write reject stale writes | |
| CDP WebSocket | Safe loopback target accepted; 6 unsafe shapes rejected | host/port/scheme/user/query |
| CDP page target | Same-id `file://` target accepted; 5 inconsistent shapes rejected | id/type/url/websocket mismatch |
| Argument quoting | Space + trailing-backslash protected; token boundary-safe | |
| Browser id | Valid accepted; space-separated rejected | |
| State safety | Round-trip; non-object rejected; non-Windows platform rejected; bad port rejected; stale archived | schema v1 |
| Injector self-test | Loopback CDP URL/target validation in Node | |
| Injector payload | `aurora.css` + `renderer-inject.js` + every preset theme (aurora/milky/noir/muse) build with no leftover placeholders | `--check-payload --theme <id>` |
| Renderer mechanics | jsdom smoke (ad-hoc harness, not committed — zero-dep rule): all presets inject, theme/art vars set-replace-remove, decorations render, hot-switch + cleanup clean | 46 assertions |

## Live checks (`scripts/doctor.ps1`)

Node runtime, WorkBuddy install, required project files, injector self-test +
payload, port validity/availability, active session + state consistency, and
CDP endpoint validation.

## Manual / live verification (not automatable headlessly)

- `start.ps1` actually launches WorkBuddy with the env var and the skin appears.
- `verify.ps1` returns pass and the screenshot shows the styled UI.
- `restore.ps1` removes the skin and relaunches plain WorkBuddy with no CDP port.
- Single-instance restart path (close → relaunch with env var).
- Watch daemon survives a renderer reload and re-injects.

## Known gaps / follow-ups

- **macOS port** not implemented (see `platforms.md`). The payloads are portable;
  only the launcher + shell helper remain.
- **Multiple simultaneous WorkBuddy windows**: injector watches all matching
  pages; not separately tested per-window headlessly.
- **Theme switching at runtime** is supported by passing `-Skin`/`-Theme` to
  `start.ps1`; presets milky/noir/muse ship in the repo. Visual quality per
  preset (glass readability over user photos) is verified by live screenshot —
  no automated visual regression.
- **write-theme.mjs --preset** clone path is covered by ad-hoc Node runs (clone,
  accent override, unknown preset error), not by run-tests.ps1.
- **Config auto-discovery** only checks three candidate paths; if WorkBuddy
  stores settings elsewhere, pass `-ConfigPath` explicitly.
