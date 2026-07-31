[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
    throw 'Flutter was not found. Install it before running this script.'
}
if (-not (Test-Path -LiteralPath (Join-Path $projectRoot 'windows'))) {
    throw 'The windows platform project is missing. Run scripts/bootstrap.ps1 first.'
}

Push-Location $projectRoot
try {
    & $flutter.Source pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }
    & $flutter.Source analyze
    if ($LASTEXITCODE -ne 0) { throw 'flutter analyze failed' }
    & $flutter.Source test
    if ($LASTEXITCODE -ne 0) { throw 'flutter test failed' }
    & $flutter.Source build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'Windows build failed' }
}
finally {
    Pop-Location
}

Write-Host "Build complete: $projectRoot\build\windows\x64\runner\Release"
