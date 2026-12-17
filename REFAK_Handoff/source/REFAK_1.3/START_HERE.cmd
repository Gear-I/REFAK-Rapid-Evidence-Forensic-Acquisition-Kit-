@echo off
setlocal
rem REFAK 1.3 launcher. Respects the configured PowerShell execution policy.
rem If scripts are blocked, use signed scripts (see docs\DEPLOYMENT.md) or, in an authorized lab, START_HERE_LAB.cmd.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File "%~dp0Technician.ps1"
set "RC=%ERRORLEVEL%"
if "%RC%"=="1" echo If the message above says "running scripts is disabled", see docs\DEPLOYMENT.md section "Execution policy".
echo Exit code: %RC%  (0 complete, 1 failure, 2 partial)
pause
exit /b %RC%
