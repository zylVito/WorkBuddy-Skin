# ===========================================================================
# config-utf8.ps1  —  Safe UTF-8 config transactions for WorkBuddy
# ---------------------------------------------------------------------------
# Hardening carried over from Codex Dream Skin, generalized for WorkBuddy's
# JSON settings file:
#   * strict UTF-8, NO BOM, never silently transcode UTF-16
#   * atomic writes; never clobber a file that changed after it was read
#   * exact-byte backup + recovery + archive
#   * reject invalid UTF-8 / unsupported encodings BEFORE writing
#   * never rewrite config through an encoding-dependent API
#
# WorkBuddy's base theme is applied purely via CSS injection, so aligning a
# config key is OPTIONAL. Set-WorkBuddyConfigValue only touches a key that
# already exists unless -AllowCreate is given; the installer skips silently
# when no appearance key is present.
# ===========================================================================

function Read-WorkBuddyUtf8File {
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { throw "Config file not found: $Path" }
  $bytes = [System.IO.File]::ReadAllBytes($Path)
  if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
    throw "Config file must be strict UTF-8 without BOM: $Path"
  }
  if (Test-WorkBuddyBytesAreUtf16 -Bytes $bytes) {
    throw "Config file is UTF-16; strict UTF-8 is required: $Path"
  }
  try { return [System.Text.Encoding]::UTF8.GetString($bytes) }
  catch { throw "Config file is not valid UTF-8: $Path" }
}

function Test-WorkBuddyBytesAreUtf16 {
  param([byte[]]$Bytes)
  if ($null -eq $Bytes -or $Bytes.Length -lt 2) { return $false }
  if ($Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { return $true }   # UTF-16 LE BOM
  if ($Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) { return $true }   # UTF-16 BE BOM
  return $false
}

function Test-WorkBuddyBytesEqual {
  param([byte[]]$Left, [byte[]]$Right)
  if ($null -eq $Left -or $null -eq $Right) { return $false }
  if ($Left.Length -ne $Right.Length) { return $false }
  for ($i = 0; $i -lt $Left.Length; $i++) { if ($Left[$i] -ne $Right[$i]) { return $false } }
  return $true
}

function Write-WorkBuddyUtf8FileAtomically {
  param(
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$Content,
    [byte[]]$ExpectedBytes
  )
  $utf8NoBom = [System.Text.UTF8Encoding]::new($false, $true)
  $newBytes = $utf8NoBom.GetBytes($Content)
  if ($null -ne $ExpectedBytes) {
    $current = [System.IO.File]::ReadAllBytes($Path)
    if (-not (Test-WorkBuddyBytesEqual -Left $current -Right $ExpectedBytes)) {
      throw "Config changed concurrently; refusing to overwrite: $Path"
    }
  }
  $dir = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($Path))
  $tmp = Join-Path $dir ("tmp-" + [guid]::NewGuid().ToString('N') + ".utf8")
  [System.IO.File]::WriteAllBytes($tmp, $newBytes)
  Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Assert-WorkBuddyFileUnchanged {
  param([Parameter(Mandatory = $true)][string]$Path, [byte[]]$ExpectedBytes)
  $current = [System.IO.File]::ReadAllBytes($Path)
  if (-not (Test-WorkBuddyBytesEqual -Left $current -Right $ExpectedBytes)) {
    throw "Config changed concurrently: $Path"
  }
}

function Backup-WorkBuddyConfig {
  param([Parameter(Mandatory = $true)][string]$ConfigPath, [Parameter(Mandatory = $true)][string]$BackupPath)
  $bytes = [System.IO.File]::ReadAllBytes($ConfigPath)
  if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
    throw "Config has a UTF-8 BOM; strict no-BOM UTF-8 required: $ConfigPath"
  }
  if (Test-WorkBuddyBytesAreUtf16 -Bytes $bytes) { throw "Config is UTF-16; cannot back up safely: $ConfigPath" }
  try { [System.Text.Encoding]::UTF8.GetString($bytes) | Out-Null } catch { throw "Config is not valid UTF-8: $ConfigPath" }
  Copy-Item -LiteralPath $ConfigPath -Destination $BackupPath -Force
}

function Restore-WorkBuddyConfigBackup {
  param(
    [Parameter(Mandatory = $true)][string]$ConfigPath,
    [Parameter(Mandatory = $true)][string]$BackupPath,
    [string]$RecoveryBackupPath
  )
  if (-not (Test-Path -LiteralPath $BackupPath)) { throw "No config backup to restore: $BackupPath" }
  $original = [System.IO.File]::ReadAllBytes($BackupPath)
  # Truthiness, not `$null -ne`: an unprovided [string] parameter defaults to
  # EMPTY STRING in Windows PowerShell 5.1 (not $null), and '' would make
  # Copy-Item -Destination resolve to the CURRENT directory — silently
  # dropping a config copy into the caller's cwd.
  if ($RecoveryBackupPath) { Copy-Item -LiteralPath $ConfigPath -Destination $RecoveryBackupPath -Force }
  [System.IO.File]::WriteAllBytes($ConfigPath, $original)
}

function Archive-WorkBuddyConfigBackup {
  param([Parameter(Mandatory = $true)][string]$BackupPath, [string]$ArchivePath)
  if (-not (Test-Path -LiteralPath $BackupPath)) { return $null }
  if (-not $ArchivePath) {
    $directory = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($BackupPath))
    $ArchivePath = Join-Path $directory ("config.restored-" + (Get-Date).ToString('yyyyMMdd-HHmmss-fff') + '-' + [guid]::NewGuid().ToString('N') + '.json')
  }
  Move-Item -LiteralPath $BackupPath -Destination $ArchivePath -Force
  return $ArchivePath
}

# Set a JSON value at a dotted key path, atomically, after backing up.
# Returns $true if a value was written, $false if the key path was absent
# and -AllowCreate was not given (caller then skips alignment).
function Set-WorkBuddyConfigValue {
  param(
    [Parameter(Mandatory = $true)][string]$ConfigPath,
    [Parameter(Mandatory = $true)][string]$BackupPath,
    [Parameter(Mandatory = $true)][string]$KeyPath,
    [Parameter(Mandatory = $true)][string]$Value,
    [switch]$AllowCreate,
    [string]$RecoveryBackupPath
  )
  $content = Read-WorkBuddyUtf8File -Path $ConfigPath
  $baseline = [System.IO.File]::ReadAllBytes($ConfigPath)
  $obj = $content | ConvertFrom-Json -ErrorAction Stop
  $keys = $KeyPath -split '\.'
  $node = $obj
  for ($i = 0; $i -lt $keys.Length - 1; $i++) {
    $segment = $keys[$i]
    if ($node.PSObject.Properties.Name -notcontains $segment) {
      if (-not $AllowCreate) { return $false }
      $node | Add-Member -MemberType NoteProperty -Name $segment -Value ([pscustomobject]@{})
    }
    $node = $node.$segment
  }
  $leaf = $keys[-1]
  if (($node.PSObject.Properties.Name -notcontains $leaf) -and -not $AllowCreate) { return $false }

  Backup-WorkBuddyConfig -ConfigPath $ConfigPath -BackupPath $BackupPath
  # See Restore-WorkBuddyConfigBackup: must be truthiness, `$null -ne` fires on
  # the 5.1 empty-string default and would copy ConfigPath into the caller cwd.
  if ($RecoveryBackupPath) { Copy-Item -LiteralPath $ConfigPath -Destination $RecoveryBackupPath -Force }
  if ($node.PSObject.Properties.Name -contains $leaf) { $node.$leaf = $Value }
  else { $node | Add-Member -MemberType NoteProperty -Name $leaf -Value $Value }
  $newContent = $obj | ConvertTo-Json -Depth 20
  Write-WorkBuddyUtf8FileAtomically -Path $ConfigPath -Content $newContent -ExpectedBytes $baseline
  return $true
}
