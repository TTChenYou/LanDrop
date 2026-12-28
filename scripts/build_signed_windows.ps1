param(
    [Parameter(Mandatory = $true)]
    [string]$PfxPath,

    [string]$Version = "0.6.0",
    [Security.SecureString]$PfxPassword,
    [string]$PasswordEnvironmentVariable = "LANDROP_PFX_PASSWORD"
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$signScript = Join-Path $PSScriptRoot "sign_windows.ps1"
$portableScript = Join-Path $PSScriptRoot "build_portable_exe.ps1"
$releaseExecutable = Join-Path `
    $projectRoot `
    "build\windows\x64\runner\Release\lan_drop.exe"
$portableExecutable = Join-Path `
    $projectRoot `
    "build\releases\LanDrop-Portable-$Version.exe"

if (-not $PfxPassword -and -not [Environment]::GetEnvironmentVariable(
    $PasswordEnvironmentVariable,
    "Process"
)) {
    $PfxPassword = Read-Host "PFX password" -AsSecureString
}

Push-Location $projectRoot
try {
    & flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "Flutter Windows build failed."
    }

    & $signScript `
        -PfxPath $PfxPath `
        -Files $releaseExecutable `
        -PfxPassword $PfxPassword `
        -PasswordEnvironmentVariable $PasswordEnvironmentVariable

    & $portableScript -Version $Version

    & $signScript `
        -PfxPath $PfxPath `
        -Files $portableExecutable `
        -PfxPassword $PfxPassword `
        -PasswordEnvironmentVariable $PasswordEnvironmentVariable
} finally {
    Pop-Location
}
