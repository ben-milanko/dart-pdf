# Offline regression test for windows-store-scripts. No Flutter or SDK needed.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$pack = Join-Path $PSScriptRoot 'package-symbols.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "store symbols $([guid]::NewGuid())"

function Assert-ZipContents {
  param([string]$Path, [string[]]$Sources)
  $zip = [IO.Compression.ZipFile]::OpenRead($Path)
  try {
    if ($zip.Entries.Count -ne $Sources.Count) { throw "Wrong entry count in $Path" }
    foreach ($source in $Sources) {
      $entry = $zip.GetEntry([IO.Path]::GetFileName($source))
      if (-not $entry) { throw "Missing root entry for $source in $Path" }
      $stream = $entry.Open()
      try {
        if ((Get-FileHash -InputStream $stream).Hash -ne (Get-FileHash -LiteralPath $source).Hash) {
          throw "Wrong contents for $source in $Path"
        }
      } finally {
        $stream.Dispose()
      }
    }
  } finally {
    $zip.Dispose()
  }
}

try {
  $bundle = Join-Path $root 'runner/Release'
  $symbols = Join-Path $root 'symbols/Release'
  $output = Join-Path $root 'msstore'
  New-Item -ItemType Directory -Path $bundle, $symbols, $output | Out-Null
  $exe = Join-Path $bundle 'dart_pdf_editor_app.exe'
  Set-Content $exe 'runner'
  $msix = Join-Path $output 'dartpdf-windows-store.msix'
  [IO.Compression.ZipFile]::CreateFromDirectory($bundle, $msix)
  $sym = Join-Path $output 'dartpdf-windows-store.appxsym'
  $upload = Join-Path $output 'upload/dartpdf-windows-store.msixupload'
  $engine = Join-Path $root 'flutter_windows.dll.pdb'
  $inputs = @{ MsixPath = $msix; SymbolDir = $symbols; EnginePdb = $engine }
  $sources = @($engine)
  foreach ($name in 'dart_pdf_editor_app', 'dart_pdf_printing_plugin', 'dartpdf_combine_menu', 'third_party') {
    $sources += Join-Path $symbols "$name.pdb"
  }
  foreach ($source in $sources) { Set-Content $source (Split-Path -Leaf $source) }
  Set-Content (Join-Path $symbols 'ignored.lib') 'unrelated'

  foreach ($missing in $sources[0..3]) {
    Move-Item $missing "$missing.bak"
    try {
      & $pack @inputs
      throw 'Packaging succeeded without required symbols'
    } catch {
      if (-not $_.Exception.Message.Contains($missing)) { throw }
    }
    Move-Item "$missing.bak" $missing
  }

  & $pack @inputs -PlainMsix
  Assert-ZipContents $sym $sources
  if (Test-Path $upload) { throw 'Storeflight received a second package candidate' }

  & $pack @inputs
  Assert-ZipContents $upload @($msix, $sym)
  Assert-ZipContents $sym $sources
  Assert-ZipContents $msix @($exe)
  if (@(Get-ChildItem (Split-Path $upload) -Recurse -File).Count -ne 1) {
    throw 'CLI input directory must contain only the upload'
  }
  if (Get-ChildItem $bundle, $output -Recurse -File -Filter '*.pdb') {
    throw 'Loose PDB in the runtime bundle or package folder'
  }

  $package = [IO.Compression.ZipFile]::Open($msix, 'Update')
  try {
    $package.CreateEntry('nested/stray.pdb') | Out-Null
  } finally {
    $package.Dispose()
  }
  try {
    & $pack @inputs
    throw 'Accepted an MSIX containing symbols'
  } catch {
    if ($_.Exception.Message -notlike '*Unexpected PDB in MSIX: nested/stray.pdb*') { throw }
  }
} finally {
  Remove-Item -LiteralPath $root -Recurse -Force
}
