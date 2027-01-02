# msix uses display_name for both fields. Change only the package name
# between msix:build and msix:pack, then verify what MakeAppx actually wrote.
function Get-StoreNameNode([System.IO.Stream]$Stream, [string]$Expected) {
  $doc = [xml]::new()
  $doc.XmlResolver = $null
  $reader = [System.Xml.XmlReader]::Create($Stream) # DTDs prohibited by default
  try { $doc.Load($reader) } finally { $reader.Dispose() }
  $ns = [System.Xml.XmlNamespaceManager]::new($doc.NameTable)
  $ns.AddNamespace('m', 'http://schemas.microsoft.com/appx/manifest/foundation/windows10')
  $ns.AddNamespace('u', 'http://schemas.microsoft.com/appx/manifest/uap/windows10')
  $names = $doc.SelectNodes('/m:Package/m:Properties/m:DisplayName', $ns)
  $tiles = $doc.SelectNodes('/m:Package/m:Applications/m:Application/u:VisualElements', $ns)
  if ($names.Count -ne 1 -or $names[0].InnerText -cne $Expected -or
      $tiles.Count -ne 1 -or $tiles[0].GetAttribute('DisplayName') -cne 'DartPDF') {
    throw 'Unexpected MSIX package or application display name.'
  }
  return $names[0]
}

function Get-StoreProductName {
  $listing = Get-Content -LiteralPath "$PSScriptRoot/listing/en-US.json" -Raw | ConvertFrom-Json
  if ([string]::IsNullOrWhiteSpace($listing.productName)) { throw 'Missing Store product name.' }
  return $listing.productName
}

function Set-StoreProductName([string]$Manifest) {
  $stream = [System.IO.File]::OpenRead($Manifest)
  try { $node = Get-StoreNameNode $stream 'DartPDF' } finally { $stream.Dispose() }
  $node.InnerText = Get-StoreProductName
  $node.OwnerDocument.Save($Manifest)
}

function Assert-StoreProductName([string]$Package) {
  $zip = [System.IO.Compression.ZipFile]::OpenRead($Package)
  try {
    $entries = @($zip.Entries | Where-Object FullName -eq 'AppxManifest.xml')
    if ($entries.Count -ne 1) { throw 'Expected one packed manifest.' }
    $stream = $entries[0].Open()
    try { $null = Get-StoreNameNode $stream (Get-StoreProductName) } finally { $stream.Dispose() }
  } finally { $zip.Dispose() }
}
