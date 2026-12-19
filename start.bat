@echo off
cd /d "%~dp0"
title LLM relay - do not close

netstat -ano | findstr ":8787" | findstr "LISTENING" >nul
if not errorlevel 1 (
  echo [!] Port 8787 is already in use - the relay is probably running.
  echo     Open http://127.0.0.1:8787/ to test.
  echo     To restart, run stop.bat first.
  echo.
  pause
  exit /b
)

echo Starting relay...
echo.
node server.mjs
echo.
echo Relay stopped. Press any key to close.
pause >nul