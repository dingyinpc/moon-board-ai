# Builds the MoonBit JS bridge and copies it to web/engine.js for zero-build local serving.
$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot
moon build bridge/web --target js --release
Copy-Item "_build\js\release\build\bridge\web\web.js" "web\engine.js" -Force
Write-Host "Built web\engine.js successfully! Start a local server:"
Write-Host "  python -m http.server 8080 -d web"
Write-Host "Then open http://localhost:8080"
