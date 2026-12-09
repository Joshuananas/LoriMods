# Packages the product folder for download: dist\LoriMods-<version>-windows.zip
# (contains the "Lori Mods" folder) + .sha256. Run product\build.ps1 first.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$root = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $root 'dist\Lori Mods'
& python (Join-Path $PSScriptRoot 'check_product.py')
if ($LASTEXITCODE -ne 0) { throw 'Product folder out of date: run product\build.ps1 first' }
$version = (Get-Content -Raw (Join-Path $dist 'app\build.json') | ConvertFrom-Json).version
$zip = Join-Path $root "dist\LoriMods-$version-windows.zip"
if (Test-Path $zip) { Remove-Item -LiteralPath $zip -Force }
# Entries use '/' (ZIP spec): CreateFromDirectory on PowerShell 5.1 writes ''.
$archive = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in Get-ChildItem -LiteralPath $dist -Recurse -File) {
        $entry = 'Lori Mods/' + $file.FullName.Substring($dist.Length + 1).Replace([char]92, [char]47)
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, $entry, [IO.Compression.CompressionLevel]::Optimal)
    }
} finally { $archive.Dispose() }
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLower()
[IO.File]::WriteAllText("$zip.sha256", "$hash  $(Split-Path $zip -Leaf)`n")
"Package: $zip ($([math]::Round((Get-Item $zip).Length / 1MB, 1)) MB)"
"SHA-256: $hash"
