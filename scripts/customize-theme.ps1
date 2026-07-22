[CmdletBinding()]
param(
  [string]$Image,
  [string]$Theme = "custom",
  [string]$Preset = "milky",
  [string]$Name,
  [string]$Tagline,
  [string]$Quote,
  [string]$Accent,
  [string]$Accent2,
  [string]$Accent3,
  [switch]$PromptRestart,
  [switch]$NoApply
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

$node = Get-WorkBuddyNodeRuntime
# Nested Join-Path for Windows PowerShell 5.1 compatibility (multi-child Join-Path is PS 6+ only).
$ThemeDir = Join-Path (Join-Path (Join-Path (Join-Path $PSScriptRoot '..') 'assets') 'themes') $Theme
$WriteTheme = Join-Path $PSScriptRoot 'write-theme.mjs'
$StartScript = Join-Path $PSScriptRoot 'start.ps1'

# --- 1. Pick an image (OpenFileDialog when -Image not supplied) -------------
if (-not $Image) {
  try {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = "选择一张皮肤图片（预设 $Preset：milky 适合明亮图片，noir 适合暗色图片；横向、宽 >= 1600px，<= 12 MB）"
    $dialog.Filter = '图片文件 (*.jpg;*.jpeg;*.png;*.webp;*.gif;*.avif)|*.jpg;*.jpeg;*.png;*.webp;*.gif;*.avif'
    $dialog.RestoreDirectory = $true
    if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
      Write-Host '已取消：未选择图片。'
      return
    }
    $Image = $dialog.FileName
  } catch {
    throw "无法打开文件选择对话框（需在交互式 PowerShell 中运行）。请改用 -Image <路径> 直接传入图片。错误：$($_.Exception.Message)"
  }
}
if (-not (Test-Path -LiteralPath $Image)) { throw "图片不存在: $Image" }

# --- 2. Write the theme (copies image + writes theme.json) ------------------
# The image is copied to a Windows-LOCAL art dir and referenced by absolute
# path: when this project lives on a UNC path (WSL \\wsl.localhost), the
# renderer refuses file:// URLs with a non-empty host, so art must be local.
$ArtDir = Join-Path $env:LOCALAPPDATA "WorkBuddySkin\art\$Theme"
# Clone the preset so the custom theme inherits its palette + art treatment.
# Accents are OPTIONAL overrides — by default the preset's own accents win.
$wtArgs = @($WriteTheme, 'custom', '--image', $Image, '--output-dir', $ThemeDir,
  '--image-url-dir', $ArtDir, '--preset', $Preset)
if ($Name) { $wtArgs += @('--name', $Name) }
if ($Tagline) { $wtArgs += @('--tagline', $Tagline) }
if ($Quote) { $wtArgs += @('--quote', $Quote) }
if ($Accent) { $wtArgs += @('--accent', $Accent) }
if ($Accent2) { $wtArgs += @('--accent-2', $Accent2) }
if ($Accent3) { $wtArgs += @('--accent-3', $Accent3) }

Write-Host "正在生成主题 '$Theme' ..."
& $node.Path $wtArgs
if ($LASTEXITCODE -ne 0) { throw "write-theme.mjs 失败（退出码 $LASTEXITCODE）。" }

if ($NoApply) {
  Write-Host "已生成主题 '$Theme'（未应用）。运行 start.ps1 -Theme $Theme 以应用。"
  return
}

# --- 3. Apply / hot-swap the running skin to the new theme ------------------
Write-Host "正在应用主题 '$Theme' ..."
$startArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $StartScript, '-Theme', $Theme)
if ($PromptRestart) { $startArgs += '-PromptRestart' }
$psExe = (Get-Process -Id $PID).Path
# Call with & instead of Start-Process -Wait: -Wait blocks until the started
# process AND ALL ITS DESCENDANTS exit, and start.ps1 spawns the long-lived
# injector daemon — so -Wait would hang forever on a successful apply.
& $psExe @startArgs
if ($LASTEXITCODE -ne 0) { throw "应用主题失败：start.ps1 退出码 $LASTEXITCODE。" }
Write-Host "完成：主题 '$Theme' 已应用。若 WorkBuddy 已在运行，皮肤会在数秒内热更新为图片背景。"

