# Builds everything that is handed out: the Android app, the Windows program
# and the portable single-file EXE that contains both.
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$outputDirectory = Join-Path $projectRoot "build\releases"
$androidOutput = Join-Path $projectRoot "build\app\outputs"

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
    & (Join-Path $PSScriptRoot "build_portable_exe.ps1")

    # Without a private key the APK carries the debug key of this computer.
    $suffix = ""
    if (-not (Test-Path -LiteralPath (Join-Path $projectRoot "android\key.properties"))) {
        $suffix = "-test-signed"
    }
    $metadata = Join-Path $androidOutput "apk\release\output-metadata.json"
    $version = (Get-Content -Raw -LiteralPath $metadata | ConvertFrom-Json).elements[0].versionName
    $apk = Join-Path $outputDirectory "LanDrop-Android-$version$suffix.apk"
    Copy-Item -LiteralPath (Join-Path $androidOutput "flutter-apk\app-release.apk") -Destination $apk -Force
    Get-Item -LiteralPath $apk
}
finally {
    Pop-Location
}
