[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$RexPath,
    [string]$Distro = 'Ubuntu',
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')][string]$SshHost = 'rex-wsl',
    [string]$WslPath = '',
    [ValidateRange(5,600)][int]$TimeoutSeconds = 90
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $RexPath -PathType Leaf)) { throw "Rex executable not found: $RexPath" }
$RexPath = (Resolve-Path -LiteralPath $RexPath).Path
$launcher = Join-Path $PSScriptRoot 'Start-Rex.ps1'
if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) { throw 'Start-Rex.ps1 must be beside this script.' }
# Reject characters that could break the Windows command-line quoting below.
foreach ($value in @($RexPath,$Distro,$SshHost,$WslPath,$launcher)) {
    if ($value -match '["\r\n]' -or $value.EndsWith('\')) { throw 'Unsupported quote, newline or trailing backslash in argument.' }
}
$desktop = [Environment]::GetFolderPath('Desktop')
$shell = New-Object -ComObject WScript.Shell
$link = $shell.CreateShortcut((Join-Path $desktop 'Rex - WSL.lnk'))
$link.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$link.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$launcher`" -RexPath `"$RexPath`" -Distro `"$Distro`" -SshHost `"$SshHost`" -TimeoutSeconds $TimeoutSeconds"
if ($WslPath) { $link.Arguments += " -WslPath `"$WslPath`"" }
$link.WorkingDirectory = $PSScriptRoot
$link.IconLocation = "$RexPath,0"
$link.Description = 'Start WSL and verify Rex Server before opening Rex'
$link.Save()
Write-Information -InformationAction Continue 'Created Rex - WSL on the desktop. Keep these scripts in their current folder.'
