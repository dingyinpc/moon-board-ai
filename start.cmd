@echo off
setlocal
cd /d "%~dp0"

where node >nul 2>nul
if errorlevel 1 (
  echo [moon-board-ai] Error: Node.js 18+ is required. Please install Node.js first.
  pause
  exit /b 1
)

if not exist "web\engine.js" (
  if not exist "_build\js\release\build\bridge\web\web.js" (
    echo [moon-board-ai] Building MoonBit JS bridge for first launch...
    where moon >nul 2>nul
    if errorlevel 1 (
      echo [moon-board-ai] Error: web\engine.js missing and moon toolchain not found.
      pause
      exit /b 1
    )
    call moon build bridge/web --target js --release
    if errorlevel 1 (
      echo [moon-board-ai] MoonBit build failed.
      pause
      exit /b 1
    )
    copy /Y "_build\js\release\build\bridge\web\web.js" "web\engine.js" >nul
    call moon build bridge/stdio --target js --release
  )
)

echo ============================================================
echo   moon-board-ai ^| One-Click MoonBit Arena
echo   Close browser tab, click Exit, or close this window to
echo   automatically stop ALL background processes.
echo ============================================================
node "%~dp0bin\moon-studio.mjs" --open --auto-exit %*
if errorlevel 1 (
  echo.
  echo [moon-board-ai] Server exited with an error.
  pause
)
endlocal
