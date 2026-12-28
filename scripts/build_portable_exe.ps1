param(
    [string]$Version = "0.6.0"
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$releaseDirectory = Join-Path $projectRoot "build\windows\x64\runner\Release"
$outputDirectory = Join-Path $projectRoot "build\releases"
$launcherSource = Join-Path $PSScriptRoot "portable_launcher.cs"
$iconPath = Join-Path $projectRoot "assets\app_icon.ico"
$compiler = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not (Test-Path -LiteralPath (Join-Path $releaseDirectory "lan_drop.exe"))) {
    throw "Windows Release was not found. Run flutter build windows --release first."
}
if (-not (Test-Path -LiteralPath $compiler)) {
    throw "Windows .NET Framework C# compiler was not found: $compiler"
}

New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$temporaryDirectory = Join-Path $env:TEMP ("landrop-portable-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $temporaryDirectory | Out-Null

try {
    $payload = Join-Path $temporaryDirectory "payload.zip"
    $generatedSource = Join-Path $temporaryDirectory "portable_launcher.generated.cs"
    $output = Join-Path $outputDirectory "LanDrop-Portable-$Version.exe"

    Compress-Archive `
        -Path (Join-Path $releaseDirectory "*") `
        -DestinationPath $payload `
        -CompressionLevel Optimal

    $source = Get-Content -Raw -Encoding UTF8 -LiteralPath $launcherSource
    $source = $source.Replace("__LANDROP_VERSION__", $Version)
    [IO.File]::WriteAllText(
        $generatedSource,
        $source,
        [Text.UTF8Encoding]::new($true)
    )

    & $compiler `
        /nologo `
        /target:winexe `
        /platform:x64 `
        /optimize+ `
        /win32icon:$iconPath `
        /reference:System.dll `
        /reference:System.Windows.Forms.dll `
        /reference:System.IO.Compression.dll `
        /reference:System.IO.Compression.FileSystem.dll `
        /resource:"$payload,LanDrop.Payload.zip" `
        /out:$output `
        $generatedSource

    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $output)) {
        throw "Failed to compile the portable single-file EXE."
    }

    Get-Item -LiteralPath $output
}
finally {
    if (Test-Path -LiteralPath $temporaryDirectory) {
        Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force
    }
}
