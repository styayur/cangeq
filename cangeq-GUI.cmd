@echo off
setlocal
set "pane="
if /i "%~1"=="-Steward" set "pane=-Steward"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0ui\Whinset.Gui.ps1" %pane%
exit /b %errorlevel%
