param(
    [Parameter(Mandatory = $true)]
    [string]$PfxPath,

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

if (-not $PfxPassword -and -not [Environment]::GetEnvironmentVariable(
    $PasswordEnvironmentVariable,
    "Process"
)) {
    $PfxPassword = Read-Host "PFX password" -AsSecureString
}

Push-Location $projectRoot
try {
    & flutter build apk --release --target-platform "android-arm,android-arm64"
    if ($LASTEXITCODE -ne 0) {
        throw "Flutter Android build failed."
    }

    & flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "Flutter Windows build failed."
    }

    & $signScript `
        -PfxPath $PfxPath `
        -Files $releaseExecutable `
        -PfxPassword $PfxPassword `
        -PasswordEnvironmentVariable $PasswordEnvironmentVariable

    $portableExecutable = (& $portableScript).FullName

    & $signScript `
        -PfxPath $PfxPath `
        -Files $portableExecutable `
        -PfxPassword $PfxPassword `
        -PasswordEnvironmentVariable $PasswordEnvironmentVariable
} finally {
    Pop-Location
}
