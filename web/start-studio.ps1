param(
  [int]$Port = 8080
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
  if (!(Test-Path (Join-Path $PSScriptRoot "engine.js"))) {
    Write-Host "Building MoonBit JS engine first..."
    & (Join-Path $PSScriptRoot "build.ps1")
  }
  Write-Host "Starting moon-board-ai Visual Python Bot Studio on http://127.0.0.1:$Port/ ..."
  python (Join-Path $repoRoot "tools\web_studio.py") --port $Port
} finally {
  Pop-Location
}
