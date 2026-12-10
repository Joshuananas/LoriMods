# Builds the Lori Mods product folder: dist\Lori Mods\
#   Lori Mods.exe        launcher (compiled from product\launcher\LoriMods.cs)
#   README.txt           end-user instructions
#   app\                 application script, images and USB payload
# The file list comes from product\manifest.py; check with product\check_product.py.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $root 'dist\Lori Mods'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "C# compiler not found: $csc" }

if (Test-Path $dist) {
    try { Remove-Item -LiteralPath $dist -Recurse -Force -ErrorAction Stop }
    catch { throw "Cannot replace $dist (a file is in use): close Lori Mods, then run the build again. $($_.Exception.Message)" }
}
New-Item -ItemType Directory -Path (Join-Path $dist 'app') -Force | Out-Null

$pairs = & python (Join-Path $PSScriptRoot 'manifest.py')
if ($LASTEXITCODE -ne 0) { throw 'manifest.py failed' }
foreach ($line in $pairs) {
    $src, $dst = $line -split "`t"
    $target = Join-Path $dist $dst
    New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
    [IO.File]::Copy((Join-Path $root $src), $target, $true)
}

# Generated files (e.g. _launcher.name holding the real on-USB launcher names)
$gen = & python (Join-Path $PSScriptRoot 'manifest.py') --generated
if ($LASTEXITCODE -ne 0) { throw 'manifest.py --generated failed' }
foreach ($line in $gen) {
    $dst, $content = $line -split "`t", 2
    $target = Join-Path $dist $dst
    New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
    [IO.File]::WriteAllText($target, $content + "`n", (New-Object System.Text.UTF8Encoding($false)))
}

$exe = Join-Path $dist 'Lori Mods.exe'
& $csc /nologo /target:winexe /optimize+ /out:"$exe" /win32icon:"$PSScriptRoot\launcher\lori.ico" /reference:System.Windows.Forms.dll "$PSScriptRoot\launcher\LoriMods.cs"
if ($LASTEXITCODE -ne 0) { throw 'launcher compilation failed' }

$launcher = [ordered]@{}
foreach ($f in @('product/launcher/LoriMods.cs', 'product/launcher/lori.ico')) {
    $launcher[$f] = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $root $f)).Hash.ToLower()
}
$build = [ordered]@{ product = 'Lori Mods'; version = '1.0.1'; built = (Get-Date).ToString('s'); launcher = $launcher }
[IO.File]::WriteAllText((Join-Path $dist 'app\build.json'), ($build | ConvertTo-Json -Depth 3), (New-Object Text.UTF8Encoding $false))

& python (Join-Path $PSScriptRoot 'check_product.py')
if ($LASTEXITCODE -ne 0) { throw 'product check failed' }
"Built: $dist"
