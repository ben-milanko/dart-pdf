# Package linker symbols separately from the installable MSIX. This step also
# runs on Linux in CI, so use ZipFile directly for both custom extensions.
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$MsixPath,
  [Parameter(Mandatory)][string]$SymbolDir,
  [Parameter(Mandatory)][string]$EnginePdb,
  [switch]$PlainMsix
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-FlatZip {
  param([string]$Path, [System.IO.FileInfo[]]$Files)

  if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path }
  $zip = [System.IO.Compression.ZipFile]::Open($Path, 'Create')
  try {
    foreach ($file in $Files) {
      [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $zip, $file.FullName, $file.Name) | Out-Null
    }
  } finally {
    $zip.Dispose()
  }

  $zip = [System.IO.Compression.ZipFile]::OpenRead($Path)
  try {
    if ($zip.Entries.Count -ne $Files.Count -or $zip.Entries.Count -eq 0) {
      throw "Unexpected entry count in $Path"
    }
    foreach ($file in $Files) {
      $entry = $zip.GetEntry($file.Name)
      if (-not $entry -or $entry.Length -ne $file.Length) {
        throw "Missing or incomplete $($file.Name) in $Path"
      }
    }
  } finally {
    $zip.Dispose()
  }
}

$msix = Get-Item -LiteralPath $MsixPath
# Check the actual installable payload, including files added by msix:create.
$package = [System.IO.Compression.ZipFile]::OpenRead($msix.FullName)
try {
  foreach ($entry in $package.Entries) {
    if ($entry.FullName -like '*.pdb') {
      throw "Unexpected PDB in MSIX: $($entry.FullName)"
    }
  }
} finally {
  $package.Dispose()
}

$symPath = Join-Path $msix.DirectoryName "$($msix.BaseName).appxsym"
$uploadDir = Join-Path $msix.DirectoryName 'upload'
$uploadPath = Join-Path $uploadDir "$($msix.BaseName).msixupload"
if ($PlainMsix -and (Test-Path -LiteralPath $uploadPath)) {
  throw "Stale Store upload at $uploadPath. Clean the output directory before building for Storeflight."
}

foreach ($name in 'dart_pdf_editor_app.pdb', 'dart_pdf_printing_plugin.pdb', 'dartpdf_combine_menu.pdb') {
  $path = Join-Path $SymbolDir $name
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
    throw "Missing Release linker PDB: $path"
  }
}
if (-not (Test-Path -LiteralPath $EnginePdb -PathType Leaf)) {
  throw "Missing Flutter engine PDB: $EnginePdb. Check the Flutter SDK's Windows x64 Release cache."
}

$pdbs = @(Get-ChildItem -LiteralPath $SymbolDir -File -Filter '*.pdb')
$pdbs += Get-Item -LiteralPath $EnginePdb
foreach ($pdb in $pdbs) {
  if ($pdb.Length -eq 0) { throw "Empty PDB: $($pdb.FullName)" }
}
Write-FlatZip -Path $symPath -Files $pdbs
Write-Host "Packaged $($pdbs.Count) PDBs in $symPath"
if ($PlainMsix) {
  Write-Output $msix.FullName
  return
}

New-Item -ItemType Directory -Force -Path $uploadDir | Out-Null
Write-FlatZip -Path $uploadPath -Files @($msix, (Get-Item -LiteralPath $symPath))
Write-Output $uploadPath
