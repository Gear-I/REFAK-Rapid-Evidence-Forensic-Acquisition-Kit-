@echo off
setlocal
rem REFAK 1.3 LAB launcher. Applies execution policy Bypass to THIS PowerShell process only.
rem It does not change the machine or user policy, and Group Policy (MachinePolicy/UserPolicy) still overrides it.
rem Use only where the release authority has approved it (see 06_Authorization\ReleaseGate.md).
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Technician.ps1"
set "RC=%ERRORLEVEL%"
echo Exit code: %RC%  (0 complete, 1 failure, 2 partial)
pause
exit /b %RC%
