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
Write-Host "  Unified Web Arena (Zero-Python + .py Drop) : .\web\start-studio.ps1  (or node bin/moon-studio.mjs)"
Write-Host "  Zero-Python CLI Human-vs-MoonBit           : .\bin\moon-play.cmd     (or node bin/moon-play.mjs)"
Write-Host "  MoonBit AI-vs-AI Elo Duel Referee          : node bin/moon-duel.mjs"
Write-Host "  Live UCI Chess Engine                      : .\bin\moon-uci.cmd"
Write-Host "  Live UCCI Xiangqi Engine                   : .\bin\moon-ucci.cmd"
