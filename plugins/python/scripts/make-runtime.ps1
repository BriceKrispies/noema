# Builds the staged runtime of the pinned CPython 3.10.6 used by the Python plugin (WG-6551).
# The sandbox copies only the executable and the files it is given, and cannot read the install's Lib tree, so the
# pure-Python standard library is packed into python310.zip (entries at the zip root, as zipimport requires) and a
# python310._pth names that zip and the staging directory. Writes out/pyrt/. Refuses any other interpreter.
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$Py = 'C:\python\python.exe'
$Pinned = '32ce1d2650ea8b9d394f5b8f94677d27888dccdc3713365bf903a8c465c9d776'
$Lib = 'C:\python\Lib'
$Out = Join-Path $Root 'out\pyrt'
$sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $Py).Hash.ToLowerInvariant()
if ($sha -ne $Pinned) { throw "interpreter $Py has sha256 $sha, pinned is $Pinned" }
Add-Type -AssemblyName System.IO.Compression
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$zip = Join-Path $Out 'python310.zip'
if (Test-Path $zip) { Remove-Item -LiteralPath $zip }
# Test directories and bytecode caches are left out: the modules the plugin imports are pure Python without them.
$skip = @('test', 'tests', 'idlelib', 'site-packages', '__pycache__', 'turtledemo')
$fs = [System.IO.File]::Open($zip, 'Create')
$za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
$n = 0
Get-ChildItem -LiteralPath $Lib -Recurse -File -Filter *.py | Sort-Object FullName | ForEach-Object {
  $rel = $_.FullName.Substring($Lib.Length + 1).Replace('\', '/')
  $dirs = $rel.Split('/')[0..($rel.Split('/').Length - 2)]
  if (-not ($dirs | Where-Object { $skip -contains $_ })) {
    $e = $za.CreateEntry($rel, [System.IO.Compression.CompressionLevel]::Optimal)
    $s = $e.Open(); $b = [System.IO.File]::ReadAllBytes($_.FullName); $s.Write($b, 0, $b.Length); $s.Dispose(); $n++
  }
}
$za.Dispose(); $fs.Dispose()
Set-Content -LiteralPath (Join-Path $Out 'python310._pth') -Value "python310.zip`n.`n" -NoNewline -Encoding ASCII
"runtime: $n modules in $zip"
