param(
  [int]$Port = 8080,
  [switch]$NoOpen,
  [switch]$NoAutoExit
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
  if (!(Test-Path (Join-Path $PSScriptRoot "engine.js")) -and !(Test-Path (Join-Path $repoRoot "_build\js\release\build\bridge\web\web.js"))) {
    Write-Host "Building MoonBit JS engine first..."
    & (Join-Path $PSScriptRoot "build.ps1")
  }
  $cliArgs = @((Join-Path $repoRoot "bin\moon-studio.mjs"), "--port", "$Port")
  if (-not $NoOpen) { $cliArgs += "--open" }
  if (-not $NoAutoExit) { $cliArgs += "--auto-exit" }
  Write-Host "Starting moon-board-ai Unified Arena on http://127.0.0.1:$Port/ (auto-cleans all child processes on close)..."
  & node @cliArgs
} finally {
  Pop-Location
}
