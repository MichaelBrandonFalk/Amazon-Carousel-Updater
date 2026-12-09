param([Parameter(Mandatory=$true)][string]$Target, [Parameter(Mandatory=$true)][string]$Installer)
$ErrorActionPreference = "Stop"
$version = (Get-Content VERSION -Raw).Trim()
$exe = Join-Path $Target "amazon-carousel-updater.exe"
$metadata = (Get-Item $exe).VersionInfo
if ($metadata.ProductVersion -notin @($version, "$version.0") -or $metadata.FileVersion -notin @($version, "$version.0")) { throw "Executable version mismatch: $metadata" }
$sidecar = Get-Content (Join-Path $Target "app-version.json") -Raw | ConvertFrom-Json
if ($sidecar.appId -ne "amazon-carousel-updater" -or $sidecar.version -ne $version) { throw "Invalid portable metadata" }
$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\2392c4a5-1d82-5a17-b6ce-56fed1155818"
$entry = Get-ItemProperty $key
if ($entry.DisplayVersion -ne $version -or $entry.DisplayName -ne "Amazon Carousel Updater $version") { throw "Uninstall registry identity/version mismatch: $entry" }
if (-not $entry.DisplayIcon.Trim('"').StartsWith($exe, [StringComparison]::OrdinalIgnoreCase)) { throw "Uninstall entry points to a different executable" }
$bytes = [IO.File]::ReadAllBytes($exe)
$pe = [BitConverter]::ToInt32($bytes, 0x3c)
if ([BitConverter]::ToUInt16($bytes, $pe + 4) -ne 0x8664) { throw "Expected x64 PE executable" }
$record = @{
 version=$version; os="windows"; arch="x64"; format="exe"; filename=(Split-Path $Installer -Leaf)
 sha256=(Get-FileHash $Installer -Algorithm SHA256).Hash.ToLowerInvariant()
 installed=@{ packageId="2392c4a5-1d82-5a17-b6ce-56fed1155818"; appUserModelId="com.mbf.amazoncarouselupdater"; name=$entry.DisplayName; version=$entry.DisplayVersion; productVersion=$metadata.ProductVersion; registryKey=$key; portablePath="app-version.json" }
}
New-Item -ItemType Directory -Force .build | Out-Null
$record | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 .build/package-metadata-windows.json
Write-Output "WINDOWS PACKAGE METADATA PASS $version"
