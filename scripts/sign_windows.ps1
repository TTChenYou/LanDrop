param(
    [Parameter(Mandatory = $true)]
    [string]$PfxPath,

    [Parameter(Mandatory = $true)]
    [string[]]$Files,

    [Security.SecureString]$PfxPassword,
    [string]$PasswordEnvironmentVariable = "LANDROP_PFX_PASSWORD",
    [string]$TimestampUrl = "https://timestamp.digicert.com"
)

$ErrorActionPreference = "Stop"

$resolvedPfxPath = (Resolve-Path -LiteralPath $PfxPath).Path
$password = $null
if ($PfxPassword) {
    $passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR(
        $PfxPassword
    )
    try {
        $password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR(
            $passwordPointer
        )
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
    }
} else {
    $password = [Environment]::GetEnvironmentVariable(
        $PasswordEnvironmentVariable,
        "Process"
    )
}
if ([string]::IsNullOrWhiteSpace($password)) {
    throw "Pass -PfxPassword or set the $PasswordEnvironmentVariable environment variable."
}

$signTool = Get-Command "signtool.exe" -ErrorAction SilentlyContinue |
    Select-Object -ExpandProperty Source -First 1
if (-not $signTool) {
    $windowsKits = Join-Path ${env:ProgramFiles(x86)} "Windows Kits\10\bin"
    $signTool = Get-ChildItem `
        -Path (Join-Path $windowsKits "*\x64\signtool.exe") `
        -File `
        -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending |
        Select-Object -ExpandProperty FullName -First 1
}
if (-not $signTool) {
    throw "signtool.exe was not found. Install a Windows 10/11 SDK."
}

foreach ($file in $Files) {
    $resolvedFile = (Resolve-Path -LiteralPath $file).Path
    & $signTool sign `
        /fd SHA256 `
        /tr $TimestampUrl `
        /td SHA256 `
        /f $resolvedPfxPath `
        /p $password `
        /d "Near Transfer LanDrop" `
        $resolvedFile
    if ($LASTEXITCODE -ne 0) {
        throw "SignTool failed for $resolvedFile."
    }

    & $signTool verify /pa /v $resolvedFile
    if ($LASTEXITCODE -ne 0) {
        throw "Signature verification failed for $resolvedFile."
    }
}

Write-Host "Signed and verified $($Files.Count) file(s)."
$password = $null
