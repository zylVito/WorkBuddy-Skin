[CmdletBinding()]
param(
  [int]$Port = 9341,
  [string]$ConfigPath,
  [switch]$Uninstall,
  [switch]$RestoreBaseTheme,
  [switch]$RecoverConfigBackup,
  [switch]$PromptRestart,
  [switch]$ForceRestart,
  [switch]$NoRelaunch
)

$ErrorActionPreference = 'Stop'
$PortExplicit = $PSBoundParameters.ContainsKey('Port')
$InjectorRef = Join-Path $PSScriptRoot 'injector.mjs'
. (Join-Path $PSScriptRoot 'common.ps1')

$operationLock = Enter-WorkBuddyOperationLock
try {
  if ($RestoreBaseTheme -and $RecoverConfigBackup) {
    throw 'Choose either -RestoreBaseTheme or -RecoverConfigBackup, not both.'
  }
  Assert-WorkBuddyPort -Port $Port

  $StateRoot = Join-Path $env:LOCALAPPDATA 'WorkBuddySkin'
  $StatePath = Join-Path $StateRoot 'state.json'
  $state = Read-WorkBuddyState -Path $StatePath
  if (-not $PortExplicit -and $null -ne $state -and $state.port) {
    $Port = [int]$state.port
    Assert-WorkBuddyPort -Port $Port
  }

  $node = Get-WorkBuddyNodeRuntime
  $workbuddy = Get-WorkBuddyInstall
  $currentProcesses = Get-WorkBuddyProcesses -WorkBuddy $workbuddy
  $currentRunning = $currentProcesses.Count -gt 0
  $cdpIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
  $portOwnedByWorkBuddy = $null -ne $cdpIdentity
  if ($null -eq $cdpIdentity -and $null -ne $state) {
    $statePathCandidate = if ($state.workbuddyExe) { $state.workbuddyExe } else { $null }
    if ($statePathCandidate -and (Test-WorkBuddyPathEqual -Left $statePathCandidate -Right $workbuddy.Executable)) {
      $cdpIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
      $portOwnedByWorkBuddy = $null -ne $cdpIdentity
    }
  }
  if ($null -ne $state -and $null -eq $cdpIdentity -and -not (Test-WorkBuddyPortAvailable -Port $Port)) {
    throw "Port $Port is still active, but WorkBuddy ownership cannot be verified. State was preserved."
  }

  $shouldClose = $currentRunning -or $portOwnedByWorkBuddy
  $forceAuthorized = [bool]$ForceRestart
  if ($shouldClose -and $PromptRestart) {
    $restartMessage = if ($NoRelaunch) {
      'Restore will close WorkBuddy and remove WorkBuddy Skin plus its CDP session. Continue?'
    } else {
      'Restore will close WorkBuddy, remove WorkBuddy Skin and its CDP session, then reopen the app. Continue?'
    }
    $forceAuthorized = Confirm-WorkBuddyRestart -Message $restartMessage
    if (-not $forceAuthorized) {
      Write-Host 'Restore was cancelled; no state or configuration was changed.'
      exit 0
    }
  }

  $configPath = Get-WorkBuddySettingsPath -ConfigPath $ConfigPath
  $backup = Join-Path $StateRoot 'settings.before-skin.json'
  if ($RecoverConfigBackup -or $RestoreBaseTheme) {
    if ($null -eq $configPath) { throw 'No WorkBuddy settings file discovered; cannot align base theme.' }
    if (-not (Test-Path -LiteralPath $backup)) { throw 'No pre-install settings backup is available.' }
    $null = Read-WorkBuddyUtf8File -Path $backup
    $null = Read-WorkBuddyUtf8File -Path $configPath
  }

  $restoreError = $null
  try {
    if ($null -ne $cdpIdentity -and $null -ne $state -and $state.browserId -and
        "$($state.browserId)" -cne $cdpIdentity.BrowserId) {
      Write-Warning 'The active CDP browser does not match the saved session; removing skin from the current browser only.'
    }

    if ($shouldClose) {
      if ($null -ne $cdpIdentity) {
        $removeArgs = @($InjectorRef, '--remove', '--port', "$Port", '--browser-id', $cdpIdentity.BrowserId, '--timeout-ms', '5000')
        & $node.Path @removeArgs *> $null
        if ($LASTEXITCODE -ne 0) { Write-Warning 'Live skin removal returned a failure status; continuing with shutdown.' }
      }
      Stop-WorkBuddy -WorkBuddy $workbuddy -AllowForce:$forceAuthorized
      if ($portOwnedByWorkBuddy -and -not (Wait-WorkBuddyPortAvailable -Port $Port -TimeoutSeconds 5)) {
        throw "Port $Port is still listening after WorkBuddy closed; state was preserved for inspection."
      }
    }

    $recordedInjectorStopped = Stop-WorkBuddyRecordedInjector -State $state
    if (-not $recordedInjectorStopped) {
      $staleStatePath = Archive-WorkBuddyStateFile -Path $StatePath
      Write-Warning "Archived stale WorkBuddy Skin state at $staleStatePath"
    }

    if ($RecoverConfigBackup) {
      $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff') + '-' + [guid]::NewGuid().ToString('N')
      $recoveryBackup = Join-Path $StateRoot "settings.before-recovery-$stamp.json"
      Restore-WorkBuddyConfigBackup -ConfigPath $configPath -BackupPath $backup -RecoveryBackupPath $recoveryBackup
      Write-Host "Recovered the exact pre-install settings; previous current settings saved at $recoveryBackup"
    } elseif ($RestoreBaseTheme) {
      Restore-WorkBuddyConfigBackup -ConfigPath $configPath -BackupPath $backup
      Write-Host 'Restored the pre-install base theme.'
    }
    if ($RecoverConfigBackup -or $RestoreBaseTheme) {
      $archiveStamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff') + '-' + [guid]::NewGuid().ToString('N')
      $archivePath = Join-Path $StateRoot "settings.restored-$archiveStamp.json"
      Archive-WorkBuddyConfigBackup -BackupPath $backup -ArchivePath $archivePath
      Write-Host "Archived the completed pre-install backup at $archivePath"
    }

    Remove-Item -LiteralPath $StatePath -Force -ErrorAction SilentlyContinue
    if ($Uninstall) {
      $desktop = [Environment]::GetFolderPath('Desktop')
      $startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
      @(
        (Join-Path $desktop 'WorkBuddy Skin.lnk'),
        (Join-Path $desktop 'WorkBuddy Skin - Restore.lnk'),
        (Join-Path $startMenu 'WorkBuddy Skin.lnk')
      ) | ForEach-Object { Remove-Item -LiteralPath $_ -Force -ErrorAction SilentlyContinue }
    }

    if ($shouldClose -and -not $NoRelaunch) {
      if (-not (Test-Path -LiteralPath $workbuddy.Executable)) {
        throw 'WorkBuddy cannot be reopened because its executable is unavailable.'
      }
      Start-WorkBuddyWithoutCdp -WorkBuddy $workbuddy
    }
  } catch {
    $restoreError = $_
    if ($shouldClose -and -not $NoRelaunch -and (Get-WorkBuddyProcesses -WorkBuddy $workbuddy).Count -eq 0 -and
        (Test-Path -LiteralPath $workbuddy.Executable)) {
      try { Start-WorkBuddyWithoutCdp -WorkBuddy $workbuddy } catch {
        Write-Warning 'Restore failed and WorkBuddy could not be reopened automatically.'
      }
    }
    throw $restoreError
  }

  Write-Host 'WorkBuddy Skin restore actions completed; any saved CDP session was closed.'
} finally {
  Exit-WorkBuddyOperationLock -Mutex $operationLock
}
