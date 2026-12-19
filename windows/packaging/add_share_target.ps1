# Adds "Share → AirChat" to the MSIX manifest written by `dart run msix:build`
# (the msix package has no option for it). Run between msix:build and
# msix:pack; see docs/platforms/windows.md.
param(
  [string]$Manifest = 'build/windows/x64/runner/Release/AppxManifest.xml'
)
$ErrorActionPreference = 'Stop'
$xml = Get-Content -Raw -Path $Manifest
if ($xml -match 'windows\.shareTarget') { Write-Host 'Share target already declared'; exit 0 }
$share = @'
<uap:Extension Category="windows.shareTarget">
            <uap:ShareTarget Description="Send with AirChat">
              <uap:SupportedFileTypes>
                <uap:SupportsAnyFileType />
              </uap:SupportedFileTypes>
              <uap:DataFormat>StorageItems</uap:DataFormat>
              <uap:DataFormat>Text</uap:DataFormat>
              <uap:DataFormat>URI</uap:DataFormat>
            </uap:ShareTarget>
          </uap:Extension>
'@
if ($xml -match '<Extensions>') {
  $xml = $xml -replace '<Extensions>', ("<Extensions>`n          " + $share)
} else {
  $xml = $xml -replace '</Application>', ("  <Extensions>`n          " + $share + "`n        </Extensions>`n      </Application>")
}
if ($xml -notmatch 'windows\.shareTarget') { throw 'Could not add the share target' }
Set-Content -Path $Manifest -Value $xml -Encoding UTF8
Write-Host 'Share target added to' $Manifest
