[CmdletBinding()]
param(
  [int]$Port = 9341,
  [string]$WorkBuddyPath,
  [string]$ConfigPath,
  [switch]$AlignBaseTheme,
  [switch]$NoShortcuts
)

$ErrorActionPreference = 'Stop'
$PortExplicit = $PSBoundParameters.ContainsKey('Port')
$SkillRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'common.ps1')

$operationLock = Enter-WorkBuddyOperationLock
try {
  Assert-WorkBuddyPort -Port $Port
  $null = Get-WorkBuddyNodeRuntime

  $workbuddy = Get-WorkBuddyInstall -WorkBuddyPath $WorkBuddyPath
  $StateRoot = Join-Path $env:LOCALAPPDATA 'WorkBuddySkin'
  $StatePath = Join-Path $StateRoot 'state.json'
  New-Item -ItemType Directory -Force -Path $StateRoot | Out-Null

  # --- Optional base-theme alignment ------------------------------------
  # WorkBuddy is skinned purely at runtime via CSS injection, so changing a
  # config key is NOT required. We only align the base theme if the user asks
  # AND a theme key already exists. Set-WorkBuddyConfigValue returns $false
  # (skip silently) when the key is absent, which matches our earlier finding
  # that WorkBuddy's settings.json has no appearance key.
  $configPath = Get-WorkBuddySettingsPath -ConfigPath $ConfigPath
  if ($AlignBaseTheme) {
    if ($null -eq $configPath) {
      Write-Host 'No WorkBuddy settings file discovered; skipping base-theme alignment (runtime skin is sufficient).'
    } else {
      $backupPath = Join-Path $StateRoot 'settings.before-skin.json'
      $aligned = Set-WorkBuddyConfigValue -ConfigPath $configPath -BackupPath $backupPath `
        -KeyPath 'appearance.theme' -Value 'dark'
      if ($aligned) {
        Write-Host "Aligned base theme to dark; pre-install backup at $backupPath"
      } else {
        Write-Host 'Settings file has no appearance.theme key; skipping base-theme alignment.'
      }
    }
  } else {
    Write-Host 'Base-theme alignment skipped (use -AlignBaseTheme to also pin the dark base theme).'
  }

  # --- Shortcuts ---------------------------------------------------------
  if (-not $NoShortcuts) {
    $shell = New-Object -ComObject WScript.Shell
    $desktop = Get-WorkBuddyShortcutDesktop
    $startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
    $powershell = (Get-Command powershell.exe -ErrorAction Stop).Source
    $startScript = Join-Path $PSScriptRoot 'start.ps1'
    $restoreScript = Join-Path $PSScriptRoot 'restore.ps1'
    $portArgument = if ($PortExplicit) { " -Port $Port" } else { '' }
    $savedCount = 0
    $failedPaths = @()

    $saveShortcut = {
      param([string]$Path, [string]$Target, [string]$Arguments, [string]$Description)
      try {
        $sc = $shell.CreateShortcut($Path)
        $sc.TargetPath = $Target
        $sc.Arguments = $Arguments
        $sc.WorkingDirectory = $SkillRoot
        $sc.Description = $Description
        $sc.Save()
        $script:savedCount++
      } catch {
        $script:failedPaths += $Path
        Write-Warning "Could not save shortcut '$Path': $($_.Exception.Message)"
      }
    }

    foreach ($folder in @($desktop, $startMenu)) {
      & $saveShortcut (Join-Path $folder 'WorkBuddy Skin.lnk') $powershell `
        "-NoProfile -ExecutionPolicy Bypass -File `"$startScript`"$portArgument -PromptRestart" `
        'Launch WorkBuddy with WorkBuddy Skin'
    }
    & $saveShortcut (Join-Path $desktop 'WorkBuddy Skin - Restore.lnk') $powershell `
      "-NoProfile -ExecutionPolicy Bypass -File `"$restoreScript`"$portArgument -PromptRestart" `
      'Restore the WorkBuddy appearance and close the CDP session'

    if ($failedPaths.Count -gt 0) {
      Write-Warning "Some shortcuts could not be saved ($($failedPaths.Count) failed). The install itself succeeded; run start.ps1 manually."
    }
  }

  if ($NoShortcuts) {
    Write-Host 'WorkBuddy Skin installed. Run start.ps1 to launch it.'
  } else {
    Write-Host 'WorkBuddy Skin installed. The launch shortcut asks before restarting an open WorkBuddy window.'
  }
} finally {
  Exit-WorkBuddyOperationLock -Mutex $operationLock
}
