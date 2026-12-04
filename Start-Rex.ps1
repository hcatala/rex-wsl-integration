# Community launcher for Rex on Windows + WSL2. PowerShell 5.1 compatible.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$RexPath,
    [string]$Distro = 'Ubuntu',
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')][string]$SshHost = 'rex-wsl',
    [string]$WslPath = '',
    [ValidateRange(5,600)][int]$TimeoutSeconds = 90
)
$ErrorActionPreference = 'Stop'
if (-not $WslPath) {
    $WslPath = Join-Path $env:ProgramFiles 'WSL\wsl.exe'
    if (-not (Test-Path -LiteralPath $WslPath -PathType Leaf)) {
        $WslPath = (Get-Command wsl.exe -CommandType Application).Source
    }
}
if (-not (Test-Path -LiteralPath $RexPath -PathType Leaf)) { throw "Rex executable not found: $RexPath" }
if (-not (Test-Path -LiteralPath $WslPath -PathType Leaf)) { throw "WSL executable not found: $WslPath" }
$RexPath = (Resolve-Path -LiteralPath $RexPath).Path
$ssh = (Get-Command ssh.exe -CommandType Application).Source
$logDir = Join-Path $env:LOCALAPPDATA 'RexWslLauncher'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$log = Join-Path $logDir 'last-launch.log'
function Write-Status([string]$Message) {
    Write-Information -InformationAction Continue $Message
    Add-Content -LiteralPath $log -Value "$(Get-Date -Format o) $Message" -Encoding UTF8
}
Set-Content -LiteralPath $log -Value 'Rex WSL launcher' -Encoding UTF8
try {
    Write-Status '[1/3] Starting WSL2...'
    & $WslPath -d $Distro --exec /bin/true
    if ($LASTEXITCODE -ne 0) { throw "WSL startup failed (exit $LASTEXITCODE)." }
    Write-Status '[2/3] Checking authenticated SSH and Rex Server...'
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $ready = $false
    # Expected native stderr during startup must not terminate Windows PowerShell 5.1.
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        do {
            $result = & $ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=3 -o ConnectionAttempts=1 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 $SshHost 'rex ls' 2>&1
            $code = $LASTEXITCODE
            if ($code -eq 0) { $ready = $true; break }
            Add-Content -LiteralPath $log -Value "SSH exit $code`: $($result | Out-String)" -Encoding UTF8
            Start-Sleep -Seconds 2
        } while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds)
    } finally { $ErrorActionPreference = $previous }
    if (-not $ready) { throw "SSH or Rex unavailable. Check $log and your SSH agent/key." }
    Write-Status '[3/3] Rex Server ready. Launching Rex!'
    Start-Process -FilePath $RexPath -WorkingDirectory (Split-Path -Parent $RexPath)
} catch {
    Write-Status "ERROR: $($_.Exception.Message)"
    throw
}
