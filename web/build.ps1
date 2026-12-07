# Builds both MoonBit JS bridges:
# 1) bridge/web   -> web/engine.js (browser playground)
# 2) bridge/stdio -> bin/moon-uci.cmd & bin/moon-ucci.cmd (live UCI/UCCI engines)
$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot
moon build bridge/web --target js --release
Copy-Item "_build\js\release\build\bridge\web\web.js" "web\engine.js" -Force
moon build bridge/stdio --target js --release
Write-Host "Built web\engine.js and bridge/stdio successfully!"
Write-Host "  Web Studio     : python tools/web_studio.py --port 8080"
Write-Host "  Live UCI Chess : .\bin\moon-uci.cmd"
Write-Host "  Live UCCI XQ   : .\bin\moon-ucci.cmd"
