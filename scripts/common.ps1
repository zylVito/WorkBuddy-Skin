# ===========================================================================
# common.ps1  —  Shared helpers for WorkBuddy Skin (Windows)
# ---------------------------------------------------------------------------
# Provides: per-user operation lock (mutex), port validation, WorkBuddy
# executable discovery, Node runtime discovery, CDP port-ownership
# verification, loopback WebSocket / page-target validation, CDP identity
# discovery, port selection, and state.json persistence.
#
# Adapted from Codex Dream Skin's common-windows.ps1 but generalized for
# WorkBuddy (a normal electron.exe, not a Store package) and made portable
# (no hardcoded user or install paths).
# ===========================================================================
. (Join-Path $PSScriptRoot 'config-utf8.ps1')

function Enter-WorkBuddyOperationLock {
  $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  $mutex = [System.Threading.Mutex]::new($false, "Local\WorkBuddySkin.$sid.Operation")
  $acquired = $false
  try {
    $acquired = $mutex.WaitOne(0)
  } catch [System.Threading.AbandonedMutexException] {
    $acquired = $true
  }
  if (-not $acquired) {
    $mutex.Dispose()
    throw 'Another WorkBuddy Skin install, start, restore, or verify operation is already running.'
  }
  return $mutex
}

function Exit-WorkBuddyOperationLock {
  param([Parameter(Mandatory = $true)][System.Threading.Mutex]$Mutex)
  try { $Mutex.ReleaseMutex() } finally { $Mutex.Dispose() }
}

function Assert-WorkBuddyPort {
  param([Parameter(Mandatory = $true)][int]$Port)
  if ($Port -lt 1024 -or $Port -gt 65535) { throw "Port must be between 1024 and 65535: $Port" }
}

function Test-WorkBuddyPathEqual {
  param([string]$Left, [string]$Right)
  if (-not $Left -or -not $Right) { return $false }
  try {
    return ([System.IO.Path]::GetFullPath($Left).TrimEnd('\') -ieq [System.IO.Path]::GetFullPath($Right).TrimEnd('\'))
  } catch { return $false }
}

function Test-WorkBuddyPathWithin {
  param([string]$Path, [string]$Root)
  if (-not $Path -or -not $Root) { return $false }
  try {
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $prefix = [System.IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    return $fullPath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
  } catch { return $false }
}

function Test-WorkBuddyCommandLineToken {
  param([string]$CommandLine, [string]$Token)
  if (-not $CommandLine -or -not $Token) { return $false }
  $pattern = '(?i)(?:^|[\s"])' + [regex]::Escape($Token) + '(?=$|[\s"])'
  return [regex]::IsMatch($CommandLine, $pattern)
}

function ConvertTo-WorkBuddyProcessArgument {
  param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value)
  if ($Value.Contains('"')) { throw 'Process arguments containing a double quote are not supported.' }
  if ($Value -notmatch '\s') { return $Value }
  $escaped = [regex]::Replace($Value, '(\\+)$', '$1$1')
  return '"' + $escaped + '"'
}

function Get-WorkBuddyProcessExecutablePath {
  param([Parameter(Mandatory = $true)][object]$ProcessInfo)
  if ($ProcessInfo.ExecutablePath) { return "$($ProcessInfo.ExecutablePath)" }
  try {
    $process = Get-Process -Id ([int]$ProcessInfo.ProcessId) -ErrorAction Stop
    if ($process.Path) { return "$($process.Path)" }
    return "$($process.MainModule.FileName)"
  } catch { return $null }
}

function Get-WorkBuddyNodeRuntime {
  param([int]$MinimumMajor = 22)
  $command = Get-Command node.exe -ErrorAction SilentlyContinue
  if (-not $command) { $command = Get-Command node -ErrorAction SilentlyContinue }
  if ($command) {
    $version = "$(& $command.Source -p 'process.versions.node' 2>$null)".Trim()
    if ($LASTEXITCODE -eq 0 -and $version) {
      $major = 0
      if ([int]::TryParse(($version -split '\.')[0], [ref]$major) -and $major -ge $MinimumMajor) {
        $runtimePath = "$(& $command.Source -p 'process.execPath' 2>$null)".Trim()
        if ($LASTEXITCODE -eq 0 -and $runtimePath -and (Test-Path -LiteralPath $runtimePath)) {
          return [pscustomobject]@{ Path = $runtimePath; Version = $version; Major = $major }
        }
      }
    }
  }
  $managedRoot = Join-Path $env:USERPROFILE '.workbuddy\binaries\node\versions'
  if (Test-Path -LiteralPath $managedRoot) {
    foreach ($verDir in (Get-ChildItem -LiteralPath $managedRoot -Directory | Sort-Object Name -Descending)) {
      $candidate = Join-Path $verDir.FullName 'node.exe'
      if (Test-Path -LiteralPath $candidate) {
        $version = "$(& $candidate -p 'process.versions.node' 2>$null)".Trim()
        if ($LASTEXITCODE -eq 0 -and $version) {
          $major = 0
          if ([int]::TryParse(($version -split '\.')[0], [ref]$major) -and $major -ge $MinimumMajor) {
            return [pscustomobject]@{ Path = $candidate; Version = $version; Major = $major }
          }
        }
      }
    }
  }
  throw "Node.js $MinimumMajor or newer is required and was not found (checked PATH and managed runtimes under $managedRoot)."
}

function Get-WorkBuddyInstall {
  param([string]$WorkBuddyPath)
  if ($WorkBuddyPath) {
    if (-not (Test-Path -LiteralPath $WorkBuddyPath)) { throw "WorkBuddy executable not found at: $WorkBuddyPath" }
    return [pscustomobject]@{ Executable = [System.IO.Path]::GetFullPath($WorkBuddyPath); Running = $false }
  }
  $running = Get-Process -Name 'WorkBuddy' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($running -and $running.Path -and (Test-Path -LiteralPath $running.Path)) {
    return [pscustomobject]@{ Executable = $running.Path; Running = $true }
  }
  $cmd = Get-Command 'WorkBuddy.exe' -ErrorAction SilentlyContinue
  if ($cmd -and (Test-Path -LiteralPath $cmd.Source)) {
    return [pscustomobject]@{ Executable = $cmd.Source; Running = $false }
  }
  $candidates = @(
    'D:\WorkBuddy\WorkBuddy.exe',
    'C:\Program Files\WorkBuddy\WorkBuddy.exe',
    'C:\Program Files (x86)\WorkBuddy\WorkBuddy.exe',
    (Join-Path $env:LOCALAPPDATA 'WorkBuddy\WorkBuddy.exe')
  )
  foreach ($c in $candidates) {
    if (Test-Path -LiteralPath $c) { return [pscustomobject]@{ Executable = [System.IO.Path]::GetFullPath($c); Running = $false } }
  }
  throw 'WorkBuddy executable could not be located. Pass -WorkBuddyPath explicitly or install WorkBuddy.'
}

function Get-WorkBuddySettingsPath {
  <#
    WorkBuddy's desktop appearance is controlled at runtime by CSS injection,
    so a config change is OPTIONAL. This returns the path of a WorkBuddy
    settings.json if one is discoverable, otherwise $null. Callers must pass
    an explicit -ConfigPath to override discovery, or treat $null as "skip".
  #>
  param([string]$ConfigPath)
  if ($ConfigPath) {
    if (Test-Path -LiteralPath $ConfigPath) { return [System.IO.Path]::GetFullPath($ConfigPath) }
    return $null
  }
  $candidates = @(
    (Join-Path $env:APPDATA 'WorkBuddy\User\settings.json')
    (Join-Path $env:LOCALAPPDATA 'WorkBuddy\User\settings.json')
    (Join-Path $env:USERPROFILE '.workbuddy\settings.json')
  )
  foreach ($c in $candidates) {
    if (Test-Path -LiteralPath $c) { return [System.IO.Path]::GetFullPath($c) }
  }
  return $null
}

function Test-WorkBuddyWebSocketUrl {
  param([string]$Value, [int]$Port)
  try {
    $uri = [Uri]$Value
    $hostName = $uri.Host.ToLowerInvariant()
    return ($uri.IsAbsoluteUri -and $uri.Scheme -eq 'ws' -and $uri.Port -eq $Port -and
      $hostName -in @('127.0.0.1', 'localhost', '::1', '[::1]') -and -not $uri.UserInfo -and
      -not $uri.Query -and -not $uri.Fragment -and
      $uri.AbsolutePath -cmatch '^/devtools/(?:page|browser)/[A-Za-z0-9._-]{1,200}$')
  } catch { return $false }
}

function Test-WorkBuddyBrowserId {
  param([string]$Value)
  return [bool]($Value -and $Value.Length -le 200 -and $Value -cmatch '^[A-Za-z0-9._-]+$')
}

function Test-WorkBuddyCdpPageTarget {
  param([AllowNull()][object]$Target, [int]$Port)
  if ($null -eq $Target -or "$($Target.type)" -cne 'page') { return $false }
  $url = "$($Target.url)"
  if ($url -notlike 'file://*' -and $url -notlike 'vscode-file://*') { return $false }
  if ($Target.id -isnot [string]) { return $false }
  $targetId = "$($Target.id)"
  $webSocketUrl = "$($Target.webSocketDebuggerUrl)"
  if (-not (Test-WorkBuddyBrowserId -Value $targetId) -or
    -not (Test-WorkBuddyWebSocketUrl -Value $webSocketUrl -Port $Port)) { return $false }
  try { return ([Uri]$webSocketUrl).AbsolutePath -ceq "/devtools/page/$targetId" }
  catch { return $false }
}

function Get-WorkBuddyCdpTargets {
  param([int]$Port)
  try {
    $targets = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json/list" -TimeoutSec 2 `
      -MaximumRedirection 0 -ErrorAction Stop
    return @($targets | Where-Object { Test-WorkBuddyCdpPageTarget -Target $_ -Port $Port })
  } catch { return @() }
}

function Get-WorkBuddyCdpBrowserIdentity {
  param([int]$Port)
  try {
    $version = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json/version" -TimeoutSec 2 `
      -MaximumRedirection 0 -ErrorAction Stop
    $webSocketUrl = "$($version.webSocketDebuggerUrl)"
    if (-not (Test-WorkBuddyWebSocketUrl -Value $webSocketUrl -Port $Port)) { return $null }
    $uri = [Uri]$webSocketUrl
    $match = [regex]::Match($uri.AbsolutePath, '^/devtools/browser/(?<id>[A-Za-z0-9._-]{1,200})$')
    if (-not $match.Success -or $uri.Query -or $uri.Fragment) { return $null }
    $browserId = $match.Groups['id'].Value
    if (-not (Test-WorkBuddyBrowserId -Value $browserId)) { return $null }
    return [pscustomobject]@{
      BrowserId = $browserId
      WebSocketDebuggerUrl = $webSocketUrl
      Browser = "$($version.Browser)"
    }
  } catch { return $null }
}

function Get-WorkBuddyPortListeners {
  param([int]$Port)
  if (-not (Get-Command Get-NetTCPConnection -ErrorAction SilentlyContinue)) {
    throw 'Get-NetTCPConnection is required to verify CDP listener ownership.'
  }
  return @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue)
}

function Test-WorkBuddyPortAvailable {
  param([int]$Port)
  return (Get-WorkBuddyPortListeners -Port $Port).Count -eq 0
}

function Test-WorkBuddyPortOwner {
  param([int]$Port, [Parameter(Mandatory = $true)][object]$WorkBuddy)
  $listeners = Get-WorkBuddyPortListeners -Port $Port
  if ($listeners.Count -eq 0) { return $false }
  foreach ($listener in $listeners) {
    # Only a loopback bind is acceptable; reject 0.0.0.0 / :: / public IPs.
    if ($listener.LocalAddress -notin @('127.0.0.1', '::1', '[::1]')) { return $false }
    $process = Get-CimInstance Win32_Process -Filter "ProcessId = $([int]$listener.OwningProcess)" -ErrorAction SilentlyContinue
    $processPath = if ($process) { Get-WorkBuddyProcessExecutablePath -ProcessInfo $process } else { $null }
    if (-not $processPath -or -not (Test-WorkBuddyPathEqual -Left $processPath -Right $WorkBuddy.Executable)) {
      return $false
    }
  }
  return $true
}

function Get-WorkBuddyVerifiedCdpIdentity {
  param([int]$Port, [Parameter(Mandatory = $true)][object]$WorkBuddy)
  if (-not (Test-WorkBuddyPortOwner -Port $Port -WorkBuddy $WorkBuddy)) { return $null }
  $browser = Get-WorkBuddyCdpBrowserIdentity -Port $Port
  if ($null -eq $browser) { return $null }
  $targets = Get-WorkBuddyCdpTargets -Port $Port
  if ($targets.Count -eq 0) { return $null }
  if (-not (Test-WorkBuddyPortOwner -Port $Port -WorkBuddy $WorkBuddy)) { return $null }
  return [pscustomobject]@{
    BrowserId = $browser.BrowserId
    BrowserWebSocketDebuggerUrl = $browser.WebSocketDebuggerUrl
    Browser = $browser.Browser
    TargetCount = $targets.Count
  }
}

function Select-WorkBuddyPort {
  param([int]$PreferredPort)
  for ($candidate = $PreferredPort; $candidate -le [Math]::Min(65535, $PreferredPort + 100); $candidate++) {
    if (Test-WorkBuddyPortAvailable -Port $candidate) { return $candidate }
  }
  throw "No free loopback port was found between $PreferredPort and $([Math]::Min(65535, $PreferredPort + 100))."
}

function Wait-WorkBuddyPortAvailable {
  param([int]$Port, [int]$TimeoutSeconds = 5)
  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  do {
    if (Test-WorkBuddyPortAvailable -Port $Port) { return $true }
    Start-Sleep -Milliseconds 200
  } while ((Get-Date) -lt $deadline)
  return $false
}

function Read-WorkBuddyState {
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try {
    $state = (Read-WorkBuddyUtf8File -Path $Path) | ConvertFrom-Json -ErrorAction Stop
    if ($null -eq $state -or $state -is [string] -or $state -is [array]) { throw 'State root must be an object.' }
    $properties = @($state.PSObject.Properties.Name)
    if ($properties -contains 'platform' -and "$($state.platform)" -ine 'windows') {
      throw 'State platform is not Windows.'
    }
    $schemaVersion = 1
    if ($properties -contains 'schemaVersion') {
      if (-not [int]::TryParse("$($state.schemaVersion)", [ref]$schemaVersion) -or $schemaVersion -lt 1 -or $schemaVersion -gt 1) {
        throw 'State schema is not supported.'
      }
    }
    if ($properties -contains 'port') {
      $statePort = 0
      if (-not [int]::TryParse("$($state.port)", [ref]$statePort)) { throw 'State port is invalid.' }
      Assert-WorkBuddyPort -Port $statePort
    }
    if ($properties -contains 'injectorPid' -and $null -ne $state.injectorPid) {
      $statePid = 0
      if (-not [int]::TryParse("$($state.injectorPid)", [ref]$statePid) -or $statePid -le 0) {
        throw 'State injector PID is invalid.'
      }
    }
    if ($properties -contains 'browserId' -and $state.browserId -and
      -not (Test-WorkBuddyBrowserId -Value "$($state.browserId)")) {
      throw 'State browser ID is invalid.'
    }
    return $state
  } catch {
    throw "WorkBuddy Skin state is unreadable; it was preserved for inspection: $Path"
  }
}

function Write-WorkBuddyState {
  param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][object]$State)
  $json = $State | ConvertTo-Json -Depth 6
  Write-WorkBuddyUtf8FileAtomically -Path $Path -Content ($json + "`r`n")
}

function Archive-WorkBuddyStateFile {
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  $directory = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($Path))
  $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
  $archivePath = Join-Path $directory "state.stale-$stamp-$([guid]::NewGuid().ToString('N')).json"
  Move-Item -LiteralPath $Path -Destination $archivePath -ErrorAction Stop
  return $archivePath
}

function Get-WorkBuddyProcessStartedAt {
  param([int]$ProcessId)
  try {
    return (Get-Process -Id $ProcessId -ErrorAction Stop).StartTime.ToUniversalTime().ToString('o')
  } catch { return $null }
}

function Stop-WorkBuddyRecordedInjector {
  param([AllowNull()][object]$State)
  if ($null -eq $State -or -not $State.injectorPid) { return $true }
  $processId = [int]$State.injectorPid
  $process = Get-CimInstance Win32_Process -Filter "ProcessId = $processId" -ErrorAction SilentlyContinue
  if (-not $process) { return $true }

  $expectedInjector = if ($State.injectorPath) { "$($State.injectorPath)" }
  elseif ($State.skillRoot) { Join-Path "$($State.skillRoot)" 'scripts\injector.mjs' }
  else { $null }
  $processPath = Get-WorkBuddyProcessExecutablePath -ProcessInfo $process
  $commandLine = "$($process.CommandLine)"
  if (-not $processPath -or -not $commandLine) {
    throw "The recorded injector PID $processId is running, but its identity cannot be inspected. State was preserved."
  }
  $isNodeExecutable = [System.IO.Path]::GetFileName("$processPath") -ieq 'node.exe'
  $nodeMatches = -not $State.nodePath -or (Test-WorkBuddyPathEqual -Left $processPath -Right "$($State.nodePath)")
  $injectorMatches = [bool]($expectedInjector -and
    (Test-WorkBuddyCommandLineToken -CommandLine $commandLine -Token $expectedInjector) -and
    (Test-WorkBuddyCommandLineToken -CommandLine $commandLine -Token '--watch'))
  if ($State.port) {
    $portPattern = '(?i)(?:^|\s)--port(?:=|\s+)' + [regex]::Escape("$($State.port)") + '(?=$|\s)'
    $injectorMatches = $injectorMatches -and [regex]::IsMatch($commandLine, $portPattern)
  } else { $injectorMatches = $false }
  if ($State.browserId) {
    $browserPattern = '(?:^|\s)(?i:--browser-id)(?:=|\s+)' + [regex]::Escape("$($State.browserId)") + '(?=$|\s)'
    $injectorMatches = $injectorMatches -and [regex]::IsMatch($commandLine, $browserPattern)
  }
  $startedAt = Get-WorkBuddyProcessStartedAt -ProcessId $processId
  $startMatches = -not $State.injectorStartedAt -or $startedAt -eq "$($State.injectorStartedAt)"
  $identityMatches = [bool]($isNodeExecutable -and $nodeMatches -and $injectorMatches -and $startMatches)

  if (-not $identityMatches) {
    Write-Warning "Skipped stale injector PID $processId because its visible identity does not match the saved session."
    return $false
  }

  Stop-Process -Id $processId -Force -ErrorAction Stop
  # TerminateProcess is asynchronous; a node.exe running from a UNC path can
  # take several seconds to tear down (redirector handles). Poll up to 10s
  # instead of a single fixed wait so a slow-but-successful exit is not
  # misreported as a failed stop.
  $stopDeadline = (Get-Date).AddSeconds(10)
  do {
    Start-Sleep -Milliseconds 300
  } while ((Get-Process -Id $processId -ErrorAction SilentlyContinue) -and (Get-Date) -lt $stopDeadline)
  if (Get-Process -Id $processId -ErrorAction SilentlyContinue) {
    throw "The recorded WorkBuddy Skin injector did not stop: PID $processId"
  }
  return $true
}

function Get-WorkBuddyProcesses {
  param([Parameter(Mandatory = $true)][object]$WorkBuddy)
  return @(Get-CimInstance Win32_Process -Filter "Name = 'WorkBuddy.exe'" -ErrorAction SilentlyContinue |
    Where-Object {
      $processPath = Get-WorkBuddyProcessExecutablePath -ProcessInfo $_
      Test-WorkBuddyPathEqual -Left $processPath -Right $WorkBuddy.Executable
    })
}

function Stop-WorkBuddy {
  param([Parameter(Mandatory = $true)][object]$WorkBuddy, [switch]$AllowForce)
  $processes = Get-WorkBuddyProcesses -WorkBuddy $WorkBuddy
  if ($processes.Count -eq 0) { return }
  foreach ($item in $processes) {
    try { [void](Get-Process -Id $item.ProcessId -ErrorAction Stop).CloseMainWindow() } catch {}
  }
  $deadline = (Get-Date).AddSeconds(15)
  while ((Get-WorkBuddyProcesses -WorkBuddy $WorkBuddy).Count -gt 0 -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 250
  }
  $remaining = Get-WorkBuddyProcesses -WorkBuddy $WorkBuddy
  if ($remaining.Count -eq 0) { return }
  if (-not $AllowForce) {
    throw 'WorkBuddy did not close within 15 seconds. Close it manually or explicitly authorize a forced restart.'
  }
  foreach ($item in $remaining) {
    $current = Get-CimInstance Win32_Process -Filter "ProcessId = $([int]$item.ProcessId)" -ErrorAction SilentlyContinue
    $currentPath = if ($current) { Get-WorkBuddyProcessExecutablePath -ProcessInfo $current } else { $null }
    if ($currentPath -and (Test-WorkBuddyPathEqual -Left $currentPath -Right $WorkBuddy.Executable)) {
      Stop-Process -Id $item.ProcessId -Force -ErrorAction SilentlyContinue
    }
  }
  Start-Sleep -Milliseconds 500
  if ((Get-WorkBuddyProcesses -WorkBuddy $WorkBuddy).Count -gt 0) { throw 'WorkBuddy could not be stopped safely.' }
}

function Confirm-WorkBuddyRestart {
  param([string]$Message)
  $shell = New-Object -ComObject WScript.Shell
  return $shell.Popup($Message, 0, 'WorkBuddy Skin', 52) -eq 6
}

function Get-WorkBuddyShortcutDesktop {
  <#
    Resolve a WRITABLE Desktop folder. [Environment]::GetFolderPath('Desktop')
    can be redirected to a non-writable location outside the user profile on
    some machines (e.g. C:\Users\Desktop). Prefer it when it lives under
    USERPROFILE; otherwise fall back to $env:USERPROFILE\Desktop.
  #>
  $desktop = [Environment]::GetFolderPath('Desktop')
  if ($desktop -and $desktop.StartsWith($env:USERPROFILE, [System.StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $desktop)) {
    return $desktop
  }
  return Join-Path $env:USERPROFILE 'Desktop'
}

function Start-WorkBuddyWithoutCdp {
  <#
    Relaunch WorkBuddy as a plain instance (no CDP port). A rollback or restore
    relaunch must NOT inherit WORKBUDDY_REMOTE_DEBUGGING_PORT, otherwise the
    relaunched WorkBuddy tries to bind the debug port again and fails if the
    previous instance has not released it yet.
  #>
  param([Parameter(Mandatory = $true)][object]$WorkBuddy)
  Remove-Item Env:WORKBUDDY_REMOTE_DEBUGGING_PORT -ErrorAction SilentlyContinue
  Start-Process -FilePath $WorkBuddy.Executable | Out-Null
}
