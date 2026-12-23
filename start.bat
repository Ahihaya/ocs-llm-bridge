@echo off
cd /d "%~dp0"
netstat -ano | findstr ":8787" | findstr "LISTENING" >nul
if not errorlevel 1 (
  echo [!] Relay is already listening on port 8787.
  echo     Test: http://127.0.0.1:8787/health
  echo     Restart: run stop.bat first, then start.bat.
  echo.
  timeout /t 3 >nul
  exit /b
)

echo Starting relay in background...
wscript.exe "%~dp0start-hidden.vbs"
timeout /t 2 >nul
curl -s -m 5 http://127.0.0.1:8787/health
echo.
echo.
echo Relay is running in background. Log: %~dp0relay.log
echo Stop it with stop.bat. Check status with status.bat.
echo.
timeout /t 4 >nul
