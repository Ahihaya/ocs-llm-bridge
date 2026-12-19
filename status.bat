@echo off
cd /d "%~dp0"
echo ===== relay status =====
curl -s -m 5 http://127.0.0.1:8787/health
echo.
echo.
echo ===== recent log =====
powershell -NoProfile -Command "Get-Content '%~dp0relay.log' -Tail 15 -ErrorAction SilentlyContinue"
echo.
pause