<#
.SYNOPSIS
  Builds the Microsoft Store MSIX for DartPDF.

.DESCRIPTION
  Runs `flutter build windows --release` and then `msix:build` and `msix:pack`
  over its output. Most settings come from `msix_config` in app/pubspec.yaml;
  the three Partner Center identity values are supplied here from the
  environment so no placeholder identity is checked in.

  `--store` makes msix skip signing: the Store re-signs every submission with
  the publisher's certificate, and a package we signed ourselves is rejected.

  Windows-only - msix shells out to the makeappx.exe/makepri.exe it bundles.

.PARAMETER Version
  Marketing version, e.g. 3.0.0. The MSIX version becomes <Version>.0 because
  the Store requires the revision field to be 0. Defaults to the `version:` in
  app/pubspec.yaml.

.PARAMETER BuildNumber
  Passed to Flutter as --build-number. Defaults to the pubspec build number.

.PARAMETER OutputDir
  Where the package and symbols are written. Defaults to app/build/windows/msstore.

.EXAMPLE
  $env:MSSTORE_IDENTITY_NAME       = '12345ABCDE.DartPDF'
  $env:MSSTORE_PUBLISHER           = 'CN=ABCD1234-...'
  $env:MSSTORE_PUBLISHER_DISPLAY_NAME = 'Ben Milanko'
  ./build-msix.ps1 -Version 3.0.0
#>
[CmdletBinding()]
param(
  [string]$Version,
  [string]$BuildNumber,
  [string]$OutputDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# app/ - the directory holding the pubspec msix reads.
$appDir = (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path

function Get-RequiredEnv {
  param([string]$Name, [string]$PartnerCenterPath)
  $value = [Environment]::GetEnvironmentVariable($Name)
  if ([string]::IsNullOrWhiteSpace($value)) {
    throw @"
$Name is not set.

Find it in Partner Center:
  $PartnerCenterPath

See app/packaging/msstore/README.md for the full one-time setup.
"@
  }
  return $value
}

# These identify the Store listing, so a wrong or missing value produces a
# package the Store silently refuses rather than a build error. Demand them up
# front, with the exact dashboard path to each.
$identityName = Get-RequiredEnv 'MSSTORE_IDENTITY_NAME' `
  'Product > Product identity > Package/Identity/Name'
$publisher = Get-RequiredEnv 'MSSTORE_PUBLISHER' `
  'Product > Product identity > Package/Properties/Publisher'
$publisherDisplayName = Get-RequiredEnv 'MSSTORE_PUBLISHER_DISPLAY_NAME' `
  'Product > Product identity > Package/Properties/PublisherDisplayName'

# Fall back to the pubspec version, which is the single source of truth for
# every other platform build (see app/RELEASING.md).
$pubspecVersion = (Select-String -Path (Join-Path $appDir 'pubspec.yaml') `
    -Pattern '^version:\s*(\S+)' | Select-Object -First 1
).Matches[0].Groups[1].Value
if (-not $pubspecVersion) { throw "Could not read version: from app/pubspec.yaml" }

if (-not $Version)     { $Version     = ($pubspecVersion -split '\+')[0] }
if (-not $BuildNumber) { $BuildNumber = ($pubspecVersion -split '\+')[1] }
if (-not $BuildNumber) { $BuildNumber = '1' }
if (-not $OutputDir)   { $OutputDir   = Join-Path $appDir 'build/windows/msstore' }

# The Store wants exactly four parts with a 0 revision; it rejects anything
# else and refuses a version <= the last published one.
if ($Version -notmatch '^\d+\.\d+\.\d+$') {
  throw "Version must be X.Y.Z (got '$Version'); the Store revision field is forced to 0."
}
$msixVersion = "$Version.0"

Write-Host "Building DartPDF $Version (build $BuildNumber) as MSIX $msixVersion"
# Safe to print: all three are embedded in the shipped MSIX manifest, so they
# are public by construction (anyone can unzip a Store package and read them).
# That is why they are repository *variables* rather than secrets - see
# packaging/msstore/README.md. The credentials in publish-msix.ps1 are never
# printed. This repo is public, so Actions logs are world-readable - keep it
# that way.
Write-Host "  identity_name          : $identityName"
Write-Host "  publisher              : $publisher"
Write-Host "  publisher_display_name : $publisherDisplayName"

$OutputDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDir)
$buildDir = Join-Path $appDir 'build/windows/x64'
# Windows can return both flutter and flutter.bat. Resolve one SDK path.
$flutterCommand = Get-Command flutter -CommandType Application | Select-Object -First 1
$flutterBin = Split-Path -Parent $flutterCommand.Source
$enginePdb = Join-Path $flutterBin 'cache/artifacts/engine/windows-x64-release/flutter_windows.dll.pdb'

Push-Location $appDir
try {
  $crashArgs = @(if ($env:CRASH_NOTES_URL) { "--dart-define=CRASH_NOTES_URL=$env:CRASH_NOTES_URL" })
  & flutter build windows --release @crashArgs `
    --build-name=$Version --build-number=$BuildNumber
  if ($LASTEXITCODE -ne 0) { throw "flutter build windows failed ($LASTEXITCODE)" }
  & build/windows/x64/runner/Release/dartpdf.exe --version
  if ($LASTEXITCODE -ne 0) { throw "dartpdf.exe smoke check failed ($LASTEXITCODE)" }

  # msix 3.18 copies matching VC runtime DLLs via copyVCLibsFiles.
  New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

  . "$PSScriptRoot/manifest.ps1"
  $msixArgs = @(
    '--store', '--version', $msixVersion, '--identity-name', $identityName,
    '--publisher', $publisher, '--publisher-display-name', $publisherDisplayName,
    '--output-path', $OutputDir
  )
  & dart run msix:build @msixArgs
  if ($LASTEXITCODE -ne 0) { throw "msix:build failed ($LASTEXITCODE)" }
  Set-StoreProductName (Join-Path $buildDir 'runner/Release/AppxManifest.xml')
  & dart run msix:pack @msixArgs
  if ($LASTEXITCODE -ne 0) { throw "msix:pack failed ($LASTEXITCODE)" }
} finally {
  Pop-Location
}

$msix = Get-Item -LiteralPath (Join-Path $OutputDir 'dartpdf-windows-store.msix')

Assert-StoreProductName $msix.FullName

# An unsigned package is the expected shape for a Store submission. Catch the
# opposite mistake - a signed one, which the Store rejects - before upload.
$signature = Get-AuthenticodeSignature $msix.FullName
if ($signature.Status -eq 'Valid') {
  throw "$($msix.Name) is signed; Store submissions must be unsigned (expected --store to skip signing)."
}

Write-Host "MSIX ready: $($msix.FullName) ($([math]::Round($msix.Length / 1MB, 1)) MB)"
& "$PSScriptRoot/package-symbols.ps1" -MsixPath $msix.FullName `
  -SymbolDir (Join-Path $buildDir 'symbols/Release') -EnginePdb $enginePdb
