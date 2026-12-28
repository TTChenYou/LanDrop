[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
    throw 'Flutter was not found. Install Flutter 3.35+ and add flutter/bin to PATH.'
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "landrop-scaffold-$PID"
if (Test-Path -LiteralPath $tempRoot) {
    throw "临时目录已存在，拒绝覆盖：$tempRoot"
}

New-Item -ItemType Directory -Path $tempRoot | Out-Null
try {
    Push-Location $tempRoot
    try {
        & $flutter.Source create --project-name lan_drop --org com.landrop --platforms 'android,ios,windows' .
        if ($LASTEXITCODE -ne 0) {
            throw "flutter create failed with exit code $LASTEXITCODE"
        }
    }
    finally {
        Pop-Location
    }

    $generated = @()
    foreach ($platform in @('android', 'ios', 'windows')) {
        $source = Join-Path $tempRoot $platform
        $destination = Join-Path $projectRoot $platform
        if (Test-Path -LiteralPath $destination) {
            Write-Host "Keeping existing directory: $destination"
        }
        else {
            Copy-Item -LiteralPath $source -Destination $destination -Recurse
            $generated += $platform
            Write-Host "Generated: $destination"
        }
    }

    # Existing projects already contain these settings and more.
    if ($generated -contains 'android') {
        Copy-Item `
            -LiteralPath (Join-Path $projectRoot 'platform_overrides\android\AndroidManifest.xml') `
            -Destination (Join-Path $projectRoot 'android\app\src\main\AndroidManifest.xml') `
            -Force
    }
    if ($generated -contains 'ios') {
        Copy-Item `
            -LiteralPath (Join-Path $projectRoot 'platform_overrides\ios\Info.plist') `
            -Destination (Join-Path $projectRoot 'ios\Runner\Info.plist') `
            -Force
        Copy-Item `
            -LiteralPath (Join-Path $projectRoot 'platform_overrides\ios\DebugProfile.entitlements') `
            -Destination (Join-Path $projectRoot 'ios\Runner\DebugProfile.entitlements') `
            -Force
        Copy-Item `
            -LiteralPath (Join-Path $projectRoot 'platform_overrides\ios\Release.entitlements') `
            -Destination (Join-Path $projectRoot 'ios\Runner\Release.entitlements') `
            -Force
    }

    $xcodeProject = Join-Path $projectRoot 'ios\Runner.xcodeproj\project.pbxproj'
    $xcodeContent = [System.IO.File]::ReadAllText($xcodeProject)
    if (-not $xcodeContent.Contains('CODE_SIGN_ENTITLEMENTS = Runner/Release.entitlements;')) {
        $xcodeContent = $xcodeContent.Replace(
            'INFOPLIST_FILE = Runner/Info.plist;',
            "CODE_SIGN_ENTITLEMENTS = Runner/Release.entitlements;`n`t`t`t`tINFOPLIST_FILE = Runner/Info.plist;"
        )
        [System.IO.File]::WriteAllText(
            $xcodeProject,
            $xcodeContent,
            (New-Object System.Text.UTF8Encoding($false))
        )
    }

    $gradleKts = Join-Path $projectRoot 'android\app\build.gradle.kts'
    $gradleGroovy = Join-Path $projectRoot 'android\app\build.gradle'
    if (Test-Path -LiteralPath $gradleKts) {
        $content = Get-Content -LiteralPath $gradleKts -Raw
        $content = $content.Replace('minSdk = flutter.minSdkVersion', 'minSdk = 24')
        [System.IO.File]::WriteAllText(
            $gradleKts,
            $content,
            (New-Object System.Text.UTF8Encoding($false))
        )
    }
    elseif (Test-Path -LiteralPath $gradleGroovy) {
        $content = Get-Content -LiteralPath $gradleGroovy -Raw
        $content = $content.Replace('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 24')
        [System.IO.File]::WriteAllText(
            $gradleGroovy,
            $content,
            (New-Object System.Text.UTF8Encoding($false))
        )
    }

    Write-Host 'Resolving dependencies...'
    Push-Location $projectRoot
    try {
        & $flutter.Source pub get
        if ($LASTEXITCODE -ne 0) {
            throw "flutter pub get failed with exit code $LASTEXITCODE"
        }
    }
    finally {
        Pop-Location
    }

    Write-Host 'Platform projects are ready.'
}
finally {
    if (Test-Path -LiteralPath $tempRoot) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force
    }
}
