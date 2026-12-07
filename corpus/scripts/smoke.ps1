# Thin wrapper: runs scripts/smoke.sh under bash (Git Bash) from the corpus root.
$ErrorActionPreference = 'Stop'
$corpus = Split-Path -Parent $PSScriptRoot
Set-Location $corpus
& bash scripts/smoke.sh
exit $LASTEXITCODE
