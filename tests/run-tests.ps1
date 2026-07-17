[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $Root 'scripts\common.ps1')

$temporaryRoot = Join-Path ([System.IO.Path]::GetTempPath()) "workbuddy-skin-tests-$PID-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $temporaryRoot | Out-Null

try {
  # -------------------------------------------------------------------------
  # 1. JSON config transactions: exact-byte backup, restore, unrelated-key safety
  # -------------------------------------------------------------------------
  $configPath = Join-Path $temporaryRoot 'settings.json'
  $backupPath = Join-Path $temporaryRoot 'settings.before-skin.json'
  $projectName = -join @([char]0x4EE3, [char]0x7801, [char]0x9879, [char]0x76EE, [char]0x7532)
  $laterValue = -join @([char]0x4FDD, [char]0x7559)
  $utf8NoBom = [System.Text.UTF8Encoding]::new($false, $true)
  $sample = "{`r`n  `"model`": `"gpt-5`",`r`n  `"other`": { `"appearanceTheme`": `"keep-other`" },`r`n  `"projects`": { `"C:\\$projectName`": { `"trust_level`": `"trusted`" } },`r`n  `"desktop`": { `"appearanceTheme`": `"system`", `"appearanceLightCodeThemeId`": `"theme-`$special`" }`r`n}`r`n"
  [System.IO.File]::WriteAllText($configPath, $sample, $utf8NoBom)
  $originalBytes = [System.IO.File]::ReadAllBytes($configPath)

  $setResult = Set-WorkBuddyConfigValue -ConfigPath $configPath -BackupPath $backupPath `
    -KeyPath 'desktop.appearanceTheme' -Value 'dark'
  if (-not $setResult) { throw 'Set-WorkBuddyConfigValue did not write an existing nested key.' }
  $installed = Read-WorkBuddyUtf8File -Path $configPath
  if ($installed -notmatch 'appearanceTheme":\s*"dark"') { throw 'Base theme key was not set to dark.' }
  if (-not $installed.Contains($projectName) -or $installed -notmatch 'keep-other') {
    throw 'Set changed a non-ASCII project name or an unrelated appearance key.'
  }
  $backupBytes = [System.IO.File]::ReadAllBytes($backupPath)
  if ([Convert]::ToBase64String($backupBytes) -cne [Convert]::ToBase64String($originalBytes)) {
    throw 'Install did not preserve an exact pre-change config backup.'
  }
  $writtenBytes = [System.IO.File]::ReadAllBytes($configPath)
  if ($writtenBytes.Length -ge 3 -and $writtenBytes[0] -eq 0xEF -and $writtenBytes[1] -eq 0xBB -and $writtenBytes[2] -eq 0xBF) {
    throw 'Config writer added an unexpected UTF-8 BOM.'
  }

  # absent key without -AllowCreate must skip silently
  $absentSkipped = Set-WorkBuddyConfigValue -ConfigPath $configPath -BackupPath (Join-Path $temporaryRoot 'x.json') `
    -KeyPath 'appearance.theme' -Value 'dark'
  if ($absentSkipped) { throw 'Set-WorkBuddyConfigValue modified config for an absent key without -AllowCreate.' }

  # restore returns the exact original bytes + keeps unrelated content
  $installedNow = Read-WorkBuddyUtf8File -Path $configPath
  $installedNow += "`r`n`"$laterValue`": true`r`n"
  Write-WorkBuddyUtf8FileAtomically -Path $configPath -Content $installedNow
  Restore-WorkBuddyConfigBackup -ConfigPath $configPath -BackupPath $backupPath
  $restoredBytes = [System.IO.File]::ReadAllBytes($configPath)
  if ([Convert]::ToBase64String($restoredBytes) -cne [Convert]::ToBase64String($originalBytes)) {
    throw 'Restore did not put the exact original config bytes back.'
  }
  $restoredText = Read-WorkBuddyUtf8File -Path $configPath
  if (-not $restoredText.Contains($projectName) -or $restoredText -notmatch 'keep-other') {
    throw 'Restore changed a project name or unrelated setting.'
  }

  # LF-only content stays LF through backup/restore
  $lfPath = Join-Path $temporaryRoot 'lf.json'
  $lfBackup = Join-Path $temporaryRoot 'lf.before.json'
  $lfOriginal = "{`n  `"desktop`": { `"appearanceTheme`": `"system`" }`n}`n"
  [System.IO.File]::WriteAllText($lfPath, $lfOriginal, $utf8NoBom)
  $lfBackupBytes = [System.IO.File]::ReadAllBytes($lfPath)
  $null = Set-WorkBuddyConfigValue -ConfigPath $lfPath -BackupPath $lfBackup -KeyPath 'desktop.appearanceTheme' -Value 'dark'
  Restore-WorkBuddyConfigBackup -ConfigPath $lfPath -BackupPath $lfBackup
  $lfRestored = [System.IO.File]::ReadAllBytes($lfPath)
  if ([Convert]::ToBase64String($lfRestored) -cne [Convert]::ToBase64String($lfBackupBytes)) {
    throw 'LF line endings were not preserved by backup/restore.'
  }

  # archive after completed restore
  $archivePath = Join-Path $temporaryRoot 'settings.restored.json'
  Archive-WorkBuddyConfigBackup -BackupPath $backupPath -ArchivePath $archivePath
  if ((Test-Path -LiteralPath $backupPath) -or -not (Test-Path -LiteralPath $archivePath)) {
    throw 'Completed config backup was not archived for a safe future reinstall.'
  }

  # exact recovery with a recovery snapshot of the replaced content
  $recoveryPath = Join-Path $temporaryRoot 'settings.before-recovery.json'
  Write-WorkBuddyUtf8FileAtomically -Path $configPath -Content 'intentionally changed'
  Restore-WorkBuddyConfigBackup -ConfigPath $configPath -BackupPath $archivePath -RecoveryBackupPath $recoveryPath
  $recoveredBytes = [System.IO.File]::ReadAllBytes($configPath)
  if ([Convert]::ToBase64String($recoveredBytes) -cne [Convert]::ToBase64String($originalBytes)) {
    throw 'Exact config recovery did not restore the original bytes.'
  }
  if ((Read-WorkBuddyUtf8File -Path $recoveryPath) -cne 'intentionally changed') {
    throw 'Exact config recovery did not preserve the replaced current config.'
  }

  # -------------------------------------------------------------------------
  # 2. Encoding hardening
  # -------------------------------------------------------------------------
  $invalidPath = Join-Path $temporaryRoot 'invalid.json'
  $invalidBackup = Join-Path $temporaryRoot 'invalid.before.json'
  [System.IO.File]::WriteAllBytes($invalidPath, [byte[]](0x66, 0x6f, 0x80))
  $rejected = $false
  try { Set-WorkBuddyConfigValue -ConfigPath $invalidPath -BackupPath $invalidBackup -KeyPath 'desktop.appearanceTheme' -Value 'dark' } catch { $rejected = $true }
  if (-not $rejected -or (Test-Path -LiteralPath $invalidBackup)) { throw 'Invalid UTF-8 input was not rejected before backup.' }

  $utf16Path = Join-Path $temporaryRoot 'utf16.json'
  $utf16Backup = Join-Path $temporaryRoot 'utf16.before.json'
  [System.IO.File]::WriteAllText($utf16Path, '{"a":1}', [System.Text.Encoding]::Unicode)
  $utf16Rejected = $false
  try { Set-WorkBuddyConfigValue -ConfigPath $utf16Path -BackupPath $utf16Backup -KeyPath 'desktop.appearanceTheme' -Value 'dark' } catch { $utf16Rejected = $true }
  if (-not $utf16Rejected -or (Test-Path -LiteralPath $utf16Backup)) { throw 'A UTF-16 config was silently transcoded instead of being rejected.' }

  # -------------------------------------------------------------------------
  # 3. Concurrent-modification detection
  # -------------------------------------------------------------------------
  $racePath = Join-Path $temporaryRoot 'race.json'
  [System.IO.File]::WriteAllText($racePath, 'before', $utf8NoBom)
  $raceExpected = [System.IO.File]::ReadAllBytes($racePath)
  [System.IO.File]::WriteAllText($racePath, 'after', $utf8NoBom)
  $raceRejected = $false
  try { Assert-WorkBuddyFileUnchanged -Path $racePath -ExpectedBytes $raceExpected } catch { $raceRejected = $true }
  if (-not $raceRejected) { throw 'Concurrent config modification was not detected.' }
  $raceWriteRejected = $false
  try { Write-WorkBuddyUtf8FileAtomically -Path $racePath -Content 'replacement' -ExpectedBytes $raceExpected } catch { $raceWriteRejected = $true }
  if (-not $raceWriteRejected -or (Read-WorkBuddyUtf8File -Path $racePath) -cne 'after') {
    throw 'Conditional atomic write replaced newer config content.'
  }

  # -------------------------------------------------------------------------
  # 4. Loopback CDP endpoint + page-target validation
  # -------------------------------------------------------------------------
  if (-not (Test-WorkBuddyWebSocketUrl -Value 'ws://127.0.0.1:9341/devtools/page/test' -Port 9341)) {
    throw 'PowerShell loopback WebSocket validation rejected a safe target.'
  }
  foreach ($unsafe in @(
    'ws://example.com:9341/devtools/page/test',
    'ws://127.0.0.1:9342/devtools/page/test',
    'wss://127.0.0.1:9341/devtools/page/test',
    'ws://user@127.0.0.1:9341/devtools/page/test',
    'ws://127.0.0.1:9341/unexpected/test',
    'ws://127.0.0.1:9341/devtools/page/test?query=1'
  )) {
    if (Test-WorkBuddyWebSocketUrl -Value $unsafe -Port 9341) { throw "Accepted unsafe CDP target: $unsafe" }
  }
  $safePageTarget = [pscustomobject]@{
    id = 'page-123'; type = 'page'; url = 'file:///renderer/index.html'
    webSocketDebuggerUrl = 'ws://127.0.0.1:9341/devtools/page/page-123'
  }
  if (-not (Test-WorkBuddyCdpPageTarget -Target $safePageTarget -Port 9341)) {
    throw 'A valid same-ID CDP page target was rejected.'
  }
  foreach ($unsafePageTarget in @(
    [pscustomobject]@{ id = 'page-123'; type = 'page'; url = 'file:///x'; webSocketDebuggerUrl = 'ws://127.0.0.1:9341/devtools/browser/page-123' },
    [pscustomobject]@{ id = 'other-page'; type = 'page'; url = 'file:///x'; webSocketDebuggerUrl = 'ws://127.0.0.1:9341/devtools/page/page-123' },
    [pscustomobject]@{ id = 123; type = 'page'; url = 'file:///x'; webSocketDebuggerUrl = 'ws://127.0.0.1:9341/devtools/page/123' },
    [pscustomobject]@{ id = 'page-123'; type = 'other'; url = 'file:///x'; webSocketDebuggerUrl = 'ws://127.0.0.1:9341/devtools/page/page-123' },
    [pscustomobject]@{ id = 'page-123'; type = 'page'; url = 'http://example.com'; webSocketDebuggerUrl = 'ws://127.0.0.1:9341/devtools/page/page-123' }
  )) {
    if (Test-WorkBuddyCdpPageTarget -Target $unsafePageTarget -Port 9341) {
      throw 'Accepted an inconsistent CDP page target.'
    }
  }

  # -------------------------------------------------------------------------
  # 5. Argument quoting + token boundary safety
  # -------------------------------------------------------------------------
  $watchCommand = '"C:\Program Files\nodejs\node.exe" "C:\WorkBuddySkin\injector.mjs" --watch --port 9341 --browser-id browser-123'
  if (-not (Test-WorkBuddyCommandLineToken -CommandLine $watchCommand -Token 'C:\WorkBuddySkin\injector.mjs') -or
      (Test-WorkBuddyCommandLineToken -CommandLine $watchCommand -Token 'Skin\injector.mjs')) {
    throw 'Injector command-line token validation is not boundary-safe.'
  }
  if (-not (Test-WorkBuddyBrowserId -Value 'browser-123') -or (Test-WorkBuddyBrowserId -Value 'browser 123')) {
    throw 'CDP browser ID validation is not boundary-safe.'
  }
  $quotedProfile = ConvertTo-WorkBuddyProcessArgument -Value '--user-data-dir=C:\WorkBuddy Skin\Profile\'
  if ($quotedProfile -cne '"--user-data-dir=C:\WorkBuddy Skin\Profile\\"') {
    throw 'Process argument quoting did not protect spaces and a trailing backslash.'
  }

  # -------------------------------------------------------------------------
  # 6. State safety (schema v1)
  # -------------------------------------------------------------------------
  $statePath = Join-Path $temporaryRoot 'state.json'
  $state = [pscustomobject]@{
    schemaVersion = 1
    platform = 'windows'
    port = 9341
    injectorPid = 1234
    injectorStartedAt = '2026-01-01T00:00:00.0000000Z'
    injectorPath = 'C:\WorkBuddy Skin\injector.mjs'
    nodePath = 'C:\Program Files\nodejs\node.exe'
    workbuddyExe = 'D:\WorkBuddy\WorkBuddy.exe'
    browserId = 'browser-123'
  }
  Write-WorkBuddyState -Path $statePath -State $state
  $loadedState = Read-WorkBuddyState -Path $statePath
  if ($loadedState.schemaVersion -ne 1 -or $loadedState.port -ne 9341 -or $loadedState.browserId -cne 'browser-123') {
    throw 'State round-trip failed.'
  }
  Write-WorkBuddyUtf8FileAtomically -Path $statePath -Content '[]'
  $badStateRejected = $false
  try { $null = Read-WorkBuddyState -Path $statePath } catch { $badStateRejected = $true }
  if (-not $badStateRejected) { throw 'A non-object state file was accepted.' }
  Write-WorkBuddyUtf8FileAtomically -Path $statePath -Content '{"schemaVersion":1,"platform":"linux","port":9341}'
  $wrongPlatformRejected = $false
  try { $null = Read-WorkBuddyState -Path $statePath } catch { $wrongPlatformRejected = $true }
  if (-not $wrongPlatformRejected) { throw 'A non-Windows state platform was accepted.' }
  Write-WorkBuddyUtf8FileAtomically -Path $statePath -Content '{"schemaVersion":1,"port":80}'
  $badPortRejected = $false
  try { $null = Read-WorkBuddyState -Path $statePath } catch { $badPortRejected = $true }
  if (-not $badPortRejected) { throw 'An out-of-range port was accepted in state.' }
  $staleStatePath = Archive-WorkBuddyStateFile -Path $statePath
  if ((Test-Path -LiteralPath $statePath) -or -not (Test-Path -LiteralPath $staleStatePath)) {
    throw 'Stale state was not preserved under an archive name.'
  }

  # -------------------------------------------------------------------------
  # 7. Injector self-test + payload build
  # -------------------------------------------------------------------------
  $node = Get-WorkBuddyNodeRuntime
  & $node.Path (Join-Path $Root 'scripts\injector.mjs') --self-test *> $null
  if ($LASTEXITCODE -ne 0) { throw 'Injector CDP self-test failed.' }
  & $node.Path (Join-Path $Root 'scripts\injector.mjs') --check-payload *> $null
  if ($LASTEXITCODE -ne 0) { throw 'Injector payload build failed.' }

  # -------------------------------------------------------------------------
  # 8. Lifecycle scripts parse cleanly (catch syntax errors early)
  # -------------------------------------------------------------------------
  foreach ($ps1 in (Get-ChildItem -LiteralPath (Join-Path $Root 'scripts') -Filter '*.ps1' -File)) {
    $raw = Get-Content -LiteralPath $ps1.FullName -Raw
    try { [void][scriptblock]::Create($raw) } catch {
      throw "PowerShell parse failed for $($ps1.Name): $($_.Exception.Message)"
    }
  }

  # -------------------------------------------------------------------------
  # 9. doctor.ps1 actually accumulates checks (guards the $script: scope trap)
  # -------------------------------------------------------------------------
  $doctorOutput = @(& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'scripts\doctor.ps1') 2>&1)
  $checkLines = @($doctorOutput | Where-Object { $_ -match '^\[(PASS|FAIL)\]' })
  if ($checkLines.Count -lt 6) {
    $dump = [string]::Join([char]10, $doctorOutput)
    throw "doctor.ps1 emitted $($checkLines.Count) check line(s); expected >= 6. Output: $dump"
  }

  Write-Host 'PASS: config transactions, restore scoping, encoding hardening, state safety, argument quoting, loopback CDP validation, lifecycle parse, doctor accumulation.'
} finally {
  Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}
