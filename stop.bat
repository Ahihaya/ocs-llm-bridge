@echo off
echo Stopping relay on port 8787...
for /f "tokens=5" %%a in ('netstat -ano ^| findstr ":8787" ^| findstr "LISTENING"') do (
  echo   killing PID %%a
  taskkill /PID %%a /F >nul 2>&1
)
echo Done.
timeout /t 2 >nul