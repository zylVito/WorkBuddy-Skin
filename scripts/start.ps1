[CmdletBinding()]
param(
  [int]$Port = 9341,
  [string]$WorkBuddyPath,
  [string]$Theme = "aurora",
  [string]$Skin = "aurora",
  [switch]$RestartExisting,
  [switch]$PromptRestart,
  [switch]$SkipInject
)
$ErrorActionPreference = 'Stop'
$PortExplicit = $PSBoundParameters.ContainsKey('Port')
$Injector = Join-Path $PSScriptRoot 'injector.mjs'
. (Join-Path $PSScriptRoot 'common.ps1')

$operationLock = Enter-WorkBuddyOperationLock
try {
  Assert-WorkBuddyPort -Port $Port
  $node = Get-WorkBuddyNodeRuntime
  $workbuddy = Get-WorkBuddyInstall -WorkBuddyPath $WorkBuddyPath
  $StateRoot = Join-Path $env:LOCALAPPDATA 'WorkBuddySkin'
  $StatePath = Join-Path $StateRoot 'state.json'
  $StdoutPath = Join-Path $StateRoot 'injector.log'
  $StderrPath = Join-Path $StateRoot 'injector-error.log'
  $VerifyPath = Join-Path $StateRoot 'verify.log'
  New-Item -ItemType Directory -Force -Path $StateRoot | Out-Null

  $previousState = Read-WorkBuddyState -Path $StatePath
  if (-not $PortExplicit -and $null -ne $previousState -and $previousState.port) {
    $savedPort = [int]$previousState.port
    Assert-WorkBuddyPort -Port $savedPort
    $Port = $savedPort
  }

  $currentProcesses = Get-WorkBuddyProcesses -WorkBuddy $workbuddy
  $cdpIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
  $debugReady = $null -ne $cdpIdentity

  $closedExisting = $false
  if (-not $debugReady -and $currentProcesses.Count -gt 0) {
    $restartAuthorized = [bool]$RestartExisting
    if (-not $restartAuthorized -and $PromptRestart) {
      $restartAuthorized = Confirm-WorkBuddyRestart -Message 'WorkBuddy must restart once to enable the skin. Unsaved input may be lost. Restart now?'
      if (-not $restartAuthorized) {
        Write-Host 'Skin launch was cancelled; WorkBuddy was not changed.'
        exit 0
      }
    }
    if (-not $restartAuthorized) {
      throw 'WorkBuddy is open without a verified skin CDP endpoint. Close it first or explicitly use -RestartExisting.'
    }
    Stop-WorkBuddy -WorkBuddy $workbuddy -AllowForce
    $closedExisting = $true
  }

  $launchedWithCdp = $false
  try {
    if ($null -eq (Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy)) {
      if (-not (Test-WorkBuddyPortAvailable -Port $Port)) {
        if ($PortExplicit) { throw "Port $Port is already occupied by an unverified listener. Choose another port." }
        $Port = Select-WorkBuddyPort -PreferredPort $Port
      }
      $env:WORKBUDDY_REMOTE_DEBUGGING_PORT = "$Port"
      Start-Process -FilePath $workbuddy.Executable | Out-Null
      $launchedWithCdp = $true
    }

    $deadline = (Get-Date).AddSeconds(45)
    $cdpIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
    while ($null -eq $cdpIdentity) {
      if ((Get-Date) -ge $deadline) {
        throw "WorkBuddy did not expose a verified loopback CDP endpoint on port $Port within 45 seconds."
      }
      Start-Sleep -Milliseconds 400
      $cdpIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
    }
  } catch {
    $launchError = $_
    if ($launchedWithCdp) {
      try { Stop-WorkBuddy -WorkBuddy $workbuddy -AllowForce } catch { Write-Warning 'Launch rollback could not fully close the failed CDP session.' }
    }
    if (($closedExisting -or $launchedWithCdp) -and (Get-WorkBuddyProcesses -WorkBuddy $workbuddy).Count -eq 0) {
      if ($launchedWithCdp) { Write-Warning 'Skin launch failed; reopening WorkBuddy without a debugging port.' }
      try { Start-WorkBuddyWithoutCdp -WorkBuddy $workbuddy } catch { Write-Warning 'Launch rollback could not reopen WorkBuddy automatically.' }
    }
    throw $launchError
  }

  if ($SkipInject) {
    Write-Host "WorkBuddy is running with a verified loopback CDP port $Port (inject skipped)."
    return
  }

  try {
    $recordedInjectorStopped = Stop-WorkBuddyRecordedInjector -State $previousState
    if (-not $recordedInjectorStopped) {
      $staleStatePath = Archive-WorkBuddyStateFile -Path $StatePath
      Write-Warning "Archived stale WorkBuddy Skin state at $staleStatePath"
    }
  } catch {
    if ($launchedWithCdp) {
      try { Stop-WorkBuddy -WorkBuddy $workbuddy -AllowForce; Start-WorkBuddyWithoutCdp -WorkBuddy $workbuddy } catch { Write-Warning 'State validation rollback could not fully restart WorkBuddy.' }
    }
    throw
  }

  $state = $null
  $daemon = $null
  try {
    $injectorArgs = @(
      (ConvertTo-WorkBuddyProcessArgument -Value $Injector),
      '--watch', '--port', "$Port", '--browser-id', $cdpIdentity.BrowserId,
      '--theme', $Theme, '--skin', $Skin
    )
    $daemon = Start-Process -FilePath $node.Path -ArgumentList $injectorArgs -WindowStyle Hidden -PassThru `
      -RedirectStandardOutput $StdoutPath -RedirectStandardError $StderrPath
    Start-Sleep -Milliseconds 500
    if ($daemon.HasExited) { throw "The injector exited during startup. See $StderrPath" }

    $injectorStartedAt = Get-WorkBuddyProcessStartedAt -ProcessId $daemon.Id
    if (-not $injectorStartedAt) { throw 'The injector process identity could not be recorded safely.' }
    $state = [pscustomobject]@{
      schemaVersion = 1
      platform = 'windows'
      port = $Port
      injectorPid = $daemon.Id
      injectorStartedAt = $injectorStartedAt
      injectorPath = $Injector
      nodePath = $node.Path
      nodeVersion = $node.Version
      workbuddyExe = $workbuddy.Executable
      browserId = $cdpIdentity.BrowserId
      themeId = $Theme
      skinId = $Skin
      createdAt = (Get-Date).ToUniversalTime().ToString('o')
    }
    Write-WorkBuddyState -Path $StatePath -State $state

    $verifyOutput = @(& $node.Path $Injector --verify --port $Port --browser-id $cdpIdentity.BrowserId `
      --timeout-ms 30000 2>&1)
    $verifyExitCode = $LASTEXITCODE
    Write-WorkBuddyUtf8FileAtomically -Path $VerifyPath -Content (($verifyOutput -join "`r`n") + "`r`n")
    if ($verifyExitCode -ne 0) { throw "WorkBuddy Skin verification failed. See $VerifyPath" }
  } catch {
    $startupError = $_
    $injectorStopped = $true
    if ($null -ne $state) {
      try { $injectorStopped = Stop-WorkBuddyRecordedInjector -State $state } catch { $injectorStopped = $false; Write-Warning $_.Exception.Message }
    } elseif ($null -ne $daemon -and -not $daemon.HasExited) {
      try { Stop-Process -InputObject $daemon -Force -ErrorAction Stop; [void]$daemon.WaitForExit(5000); $injectorStopped = $daemon.HasExited } catch { $injectorStopped = $false; Write-Warning 'The newly created injector could not be stopped during startup rollback.' }
    }
    if ($injectorStopped -and -not $launchedWithCdp -and $null -ne $cdpIdentity) {
      try {
        $rollbackIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
        if ($null -ne $rollbackIdentity -and $rollbackIdentity.BrowserId -ceq $cdpIdentity.BrowserId) {
          & $node.Path $Injector --remove --port $Port --browser-id $cdpIdentity.BrowserId --timeout-ms 5000 *> $null
          if ($LASTEXITCODE -ne 0) { throw 'Injector removal returned a failure status.' }
        }
      } catch { Write-Warning 'Startup rollback could not remove the partially applied live skin; reload or close WorkBuddy to clear it.' }
    }
    if ($injectorStopped) { Remove-Item -LiteralPath $StatePath -Force -ErrorAction SilentlyContinue }
    if ($launchedWithCdp) {
      try { Stop-WorkBuddy -WorkBuddy $workbuddy -AllowForce; Start-WorkBuddyWithoutCdp -WorkBuddy $workbuddy } catch { Write-Warning 'Startup rollback could not fully restart WorkBuddy.' }
    }
    throw $startupError
  }

  Write-Host "WorkBuddy Skin is active on verified loopback port $Port (theme=$Theme, skin=$Skin)."
} finally {
  if ($null -ne $operationLock) { Exit-WorkBuddyOperationLock -Mutex $operationLock }
}
