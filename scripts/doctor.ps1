[CmdletBinding()]
param(
  [int]$Port = 9341
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

$SkinRoot = Split-Path -Parent $PSScriptRoot
$script:checks = @()

function Add-Check {
  param([string]$Name, [bool]$Ok, [string]$Detail)
  $script:checks += [pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail }
}

# 1. Node runtime
try {
  $node = Get-WorkBuddyNodeRuntime
  Add-Check -Name 'Node runtime' -Ok $true -Detail "node $($node.Version) at $($node.Path)"
} catch {
  Add-Check -Name 'Node runtime' -Ok $false -Detail $_.Exception.Message
}

# 2. WorkBuddy install
try {
  $workbuddy = Get-WorkBuddyInstall
  Add-Check -Name 'WorkBuddy install' -Ok $true -Detail $workbuddy.Executable
} catch {
  Add-Check -Name 'WorkBuddy install' -Ok $false -Detail $_.Exception.Message
}

# 3. Required script + asset files
$assetsDir = Join-Path $SkinRoot 'assets'
$required = @(
  (Join-Path $PSScriptRoot 'common.ps1'),
  (Join-Path $PSScriptRoot 'config-utf8.ps1'),
  (Join-Path $PSScriptRoot 'injector.mjs'),
  (Join-Path $PSScriptRoot 'start.ps1'),
  (Join-Path $PSScriptRoot 'install.ps1'),
  (Join-Path $PSScriptRoot 'restore.ps1'),
  (Join-Path $PSScriptRoot 'verify.ps1'),
  (Join-Path $assetsDir 'renderer-inject.js'),
  (Join-Path (Join-Path $assetsDir 'skins') 'aurora.css'),
  (Join-Path (Join-Path $assetsDir 'themes') 'aurora.json')
)
$missing = @($required | Where-Object { -not (Test-Path -LiteralPath $_) })
if ($missing.Count -eq 0) { Add-Check -Name 'Project files' -Ok $true -Detail "$($required.Count) required files present" }
else { Add-Check -Name 'Project files' -Ok $false -Detail "Missing: $($missing -join ', ')" }

# 4. Injector self-test + check-payload (only if node + injector present)
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'injector.mjs')) {
  if ($null -ne (Get-Variable -Name node -ErrorAction SilentlyContinue)) {
    & $node.Path (Join-Path $PSScriptRoot 'injector.mjs') --self-test *> $null
    $selfTest = $LASTEXITCODE -eq 0
    & $node.Path (Join-Path $PSScriptRoot 'injector.mjs') --check-payload *> $null
    $payloadTest = $LASTEXITCODE -eq 0
    Add-Check -Name 'Injector self-test' -Ok $selfTest -Detail $(if ($selfTest) { 'loopback CDP validation passed' } else { 'self-test failed' })
    Add-Check -Name 'Injector payload' -Ok $payloadTest -Detail $(if ($payloadTest) { 'skin/theme payload builds cleanly' } else { 'payload build failed' })
  }
}

# 5. Port validity + availability
try {
  Assert-WorkBuddyPort -Port $Port
  $available = Test-WorkBuddyPortAvailable -Port $Port
  Add-Check -Name "Port $Port" -Ok $true -Detail $(if ($available) { 'valid and currently free' } else { 'valid but already in use; a running session may own it' })
} catch {
  Add-Check -Name "Port $Port" -Ok $false -Detail $_.Exception.Message
}

# 6. Active session + state consistency
try {
  $StateRoot = Join-Path $env:LOCALAPPDATA 'WorkBuddySkin'
  $StatePath = Join-Path $StateRoot 'state.json'
  $state = Read-WorkBuddyState -Path $StatePath
  if ($null -eq $state) {
    Add-Check -Name 'State' -Ok $true -Detail 'no active session state'
  } else {
    $consistent = [bool]($state.schemaVersion -eq 1 -and $state.port -and $state.injectorPid -and $state.browserId)
    Add-Check -Name 'State' -Ok $consistent -Detail $(if ($consistent) { "active session on port $($state.port), pid $($state.injectorPid)" } else { 'state file present but structurally incomplete' })
  }
} catch {
  Add-Check -Name 'State' -Ok $false -Detail $_.Exception.Message
}

# 7. Loopback WebSocket + page-target validation sanity
$wsOk = (Test-WorkBuddyWebSocketUrl -Value "ws://127.0.0.1:$Port/devtools/page/test" -Port $Port) -and
        -not (Test-WorkBuddyWebSocketUrl -Value 'ws://example.com:9999/devtools/page/test' -Port $Port)
Add-Check -Name 'CDP endpoint validation' -Ok $wsOk -Detail $(if ($wsOk) { 'loopback-only WebSocket validation is working' } else { 'loopback WebSocket validation is broken' })

Write-Host ''
Write-Host 'WorkBuddy Skin — doctor'
Write-Host '======================='
foreach ($c in $script:checks) {
  $mark = if ($c.Ok) { 'PASS' } else { 'FAIL' }
  Write-Host ("[{0}] {1,-22} {2}" -f $mark, $c.Name, $c.Detail)
}

$failed = @($script:checks | Where-Object { -not $_.Ok }).Count
if ($failed -gt 0) {
  Write-Host ''
  Write-Host "Doctor found $failed problem(s)."
  exit 1
}
Write-Host ''
Write-Host 'Doctor found no problems.'
exit 0
