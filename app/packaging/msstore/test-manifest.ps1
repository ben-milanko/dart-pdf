# Exercise the same XML edit and pack a tiny unsigned fixture with the Windows SDK.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/manifest.ps1"
$sdk = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
$makeappx = Get-ChildItem "$sdk\10.*\x64\makeappx.exe" | Sort-Object FullName -Descending | Select-Object -First 1
$root = Join-Path $env:RUNNER_TEMP 'test-msix'
$dir = New-Item -ItemType Directory -Path "$root/package" -Force
$manifest = "$dir/AppxManifest.xml"
@'
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
 xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
 xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
 IgnorableNamespaces="uap rescap">
 <Identity Name="Example.DartPDF" Publisher="CN=Example" Version="1.2.3.0" ProcessorArchitecture="x64"/>
 <Properties><DisplayName>DartPDF</DisplayName><PublisherDisplayName>Example</PublisherDisplayName><Logo>logo.png</Logo></Properties>
 <Dependencies><TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0" MaxVersionTested="10.0.19041.0"/></Dependencies>
 <Resources><Resource Language="en-US"/></Resources>
 <Applications><Application Id="App" Executable="fixture.exe" EntryPoint="Windows.FullTrustApplication">
 <uap:VisualElements DisplayName="DartPDF" Description="Example" BackgroundColor="transparent"
 Square150x150Logo="logo.png" Square44x44Logo="logo.png"/>
 </Application></Applications>
 <Capabilities><rescap:Capability Name="runFullTrust"/></Capabilities>
</Package>
'@ | Set-Content $manifest
Copy-Item doc/icon-1024.png "$dir/logo.png"
Copy-Item "$env:SystemRoot/System32/whoami.exe" "$dir/fixture.exe"
Set-StoreProductName $manifest
$package = "$root/test.msix"
& $makeappx.FullName pack /d $dir.FullName /p $package /o
if ($LASTEXITCODE) { throw 'MakeAppx failed.' }
Assert-StoreProductName $package
if ((Get-StoreProductName) -cne 'DartPDF: Edit PDF Documents') { throw 'Unexpected reserved title.' }
try {
  Set-StoreProductName $manifest
  throw 'Accepted an unexpected input name.'
} catch {
  if ($_.Exception.Message -ne 'Unexpected MSIX package or application display name.') { throw }
}
