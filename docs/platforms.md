# Platform notes — WorkBuddy Skin

## Windows (supported)

The full lifecycle is implemented in `scripts/*.ps1`:

| Script | Purpose |
| --- | --- |
| `install.ps1` | Validate Node + WorkBuddy, create Desktop/Start-Menu shortcuts, optionally align the base theme. |
| `start.ps1` | Launch WorkBuddy with `WORKBUDDY_REMOTE_DEBUGGING_PORT`, poll a verified loopback CDP identity, start the watch daemon, write `state.json`, run verify. |
| `restore.ps1` | Remove the live skin (`--remove`), stop the injector, close the CDP session, optionally restore config, relaunch plain WorkBuddy. |
| `verify.ps1` | Run the injector's `--verify` against the active session, optional screenshot. |
| `doctor.ps1` | Runtime self-check: Node, WorkBuddy, project files, injector self-test/check-payload, port, state, CDP validation. |

### CDP endpoint

WorkBuddy honors the env var `WORKBUDDY_REMOTE_DEBUGGING_PORT` (regex `\d+`),
appending `remote-debugging-port` and `remote-allow-origins:*`. The injector
only ever talks to `127.0.0.1`; any listener bound to a public address is
rejected by `Test-WorkBuddyPortOwner`.

### Single-instance behavior

WorkBuddy uses Electron's single-instance lock. Starting it with the env var
while an instance is already open does **not** open a new debugging session — the
existing instance is reused and the port may stay closed. `start.ps1` therefore
closes the running instance (with prompt/force) before relaunching with the
env var set, and `restore.ps1` relaunches without it.

### State

`%LOCALAPPDATA%\WorkBuddySkin\state.json` records `schemaVersion`, `port`,
`injectorPid`, `injectorStartedAt`, `browserId`, `themeId`, `skinId`, and the
executable/node paths. Stale states are archived (never deleted) before being
overwritten.

### Config (optional)

WorkBuddy's appearance is controlled at runtime; the skin is pure CSS injection,
so **no config change is required**. If a user opts into `-AlignBaseTheme`, the
settings file (auto-discovered, or `-ConfigPath`) is backed up byte-for-byte and
the existing `appearance.theme` key is set to `dark`. Restore recovers the exact
original bytes.

## macOS (planned, not implemented)

The payloads are portable:

- `assets/skins/aurora.css` — CSS, no OS dependency.
- `assets/renderer-inject.js` — pure browser JS.
- `assets/themes/aurora.json` — data.
- `scripts/injector.mjs` — Node CDP injector, OS-agnostic.

What needs building for macOS:

1. A `macos/start-dream-skin.sh` launcher that sets
   `WORKBUDDY_REMOTE_DEBUGGING_PORT` and launches the `.app`
   (`open -n` / `defaults write` is **not** used; we must not modify the app).
2. A `macos/common.sh` with the same safety model: port-ownership check via
   `lsof -iTCP:<port> -sTCP:LISTEN` + process-identity verification,
   `Get-WorkBuddyVerifiedCdpIdentity` equivalent, `state.json` handling, and a
   `launchctl`/`mkdir` lock for `Enter-WorkBuddyOperationLock`.
3. `macos/install-dream-skin.sh` / `restore-dream-skin.sh` / `verify-dream-skin.sh`
   mirroring the Windows scripts.
4. Shortcuts: a `.command` or `Contents/MacOS` helper, or a SwiftBar-free
   alias in `~/Applications`.

The macOS probe markers (`file://`, `body.agent-ui-theme`, `html.vscode-light`,
antd / `#root`) are identical, so `injector.mjs` and `renderer-inject.js` need no
changes — only the launcher and the shell helper differ.

## Cross-platform invariants (must hold on every platform)

- CDP endpoint is loopback-only and identity-pinned.
- Theme JSON is the single source of truth for colors (`--wb-*` variables).
- All config writes are byte-exact, UTF-8 no-BOM, atomic, and backed up.
- A failed install/start/restore rolls back to a clean state.
