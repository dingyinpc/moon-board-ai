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
  Write-Host "Starting moon-board-ai Pure-MoonBit Arena (Zero Python) on http://127.0.0.1:$Port/ ..."
  node (Join-Path $repoRoot "bin\moon-studio.mjs") --port $Port
} finally {
  Pop-Location
}
