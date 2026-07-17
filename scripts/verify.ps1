[CmdletBinding()]
param(
  [int]$Port = 9341,
  [string]$ScreenshotPath
)

$ErrorActionPreference = 'Stop'
$PortExplicit = $PSBoundParameters.ContainsKey('Port')
$Injector = Join-Path $PSScriptRoot 'injector.mjs'
. (Join-Path $PSScriptRoot 'common.ps1')

$operationLock = Enter-WorkBuddyOperationLock
$verifyExitCode = 1
try {
  $StatePath = Join-Path $env:LOCALAPPDATA 'WorkBuddySkin\state.json'
  $state = Read-WorkBuddyState -Path $StatePath
  if (-not $PortExplicit -and $null -ne $state -and $state.port) { $Port = [int]$state.port }
  Assert-WorkBuddyPort -Port $Port
  $node = Get-WorkBuddyNodeRuntime
  $workbuddy = Get-WorkBuddyInstall
  $cdpIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
  if ($null -eq $cdpIdentity -and $null -ne $state -and $state.workbuddyExe -and
      (Test-WorkBuddyPathEqual -Left "$($state.workbuddyExe)" -Right $workbuddy.Executable)) {
    $cdpIdentity = Get-WorkBuddyVerifiedCdpIdentity -Port $Port -WorkBuddy $workbuddy
  }
  if ($null -eq $cdpIdentity) {
    throw "No verified WorkBuddy CDP endpoint is active on loopback port $Port."
  }
  if ($null -ne $state -and $state.browserId -and "$($state.browserId)" -cne $cdpIdentity.BrowserId) {
    throw 'The active CDP browser does not match the saved WorkBuddy Skin session; state was preserved.'
  }

  $arguments = @($Injector, '--verify', '--port', "$Port", '--browser-id', $cdpIdentity.BrowserId,
    '--timeout-ms', '30000')
  if ($ScreenshotPath) { $arguments += @('--screenshot', $ScreenshotPath) }
  & $node.Path @arguments
  $verifyExitCode = $LASTEXITCODE
} finally {
  Exit-WorkBuddyOperationLock -Mutex $operationLock
}
exit $verifyExitCode
