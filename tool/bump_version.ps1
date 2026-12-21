param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version
)

# Bumps the version using SemVer: MAJOR.MINOR.PATCH and the +N build number.
# Source of truth: pubspec.yaml; installer.iss is kept in sync.
$root = Split-Path -Parent $PSScriptRoot
$pubspecPath = Join-Path $root 'pubspec.yaml'
$issPath = Join-Path $root 'installer.iss'

$pubspec = Get-Content -Raw -Encoding utf8 $pubspecPath
$m = [regex]::Match($pubspec, '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$')
if (-not $m.Success) {
    throw 'pubspec.yaml has no version: X.Y.Z+N line'
}
$build = [int]$m.Groups[2].Value + 1
$newVersion = "$Version+$build"
$pubspec = $pubspec.Remove($m.Index, $m.Length).Insert($m.Index, "version: $newVersion")
Set-Content -Path $pubspecPath -Value $pubspec -Encoding utf8 -NoNewline

$iss = Get-Content -Raw -Encoding utf8 $issPath
$issNew = [regex]::Replace($iss, '(?m)^#define MyAppVersion\s+"[^"]+"', "#define MyAppVersion `"$Version`"")
if ($issNew -eq $iss) {
    throw 'installer.iss has no #define MyAppVersion'
}
Set-Content -Path $issPath -Value $issNew -Encoding utf8 -NoNewline

Write-Host "Version: $Version (build $build)"
Write-Host "  pubspec.yaml -> version: $newVersion"
Write-Host "  installer.iss -> $Version"
