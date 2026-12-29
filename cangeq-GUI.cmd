@echo off
setlocal DisableDelayedExpansion
set "pane="
set "view=ui\Architecture.ps1"
if /i "%~1"=="-Restore" set "pane=-Restore"
if /i "%~1"=="-Capture" set "pane=-Capture"
if /i "%~1"=="-Classic" set "view=ui\Whinset.Gui.ps1"
if /i "%~1"=="-Steward" (
 set "view=ui\Whinset.Gui.ps1"
 set "pane=-Steward"
)
if /i "%pane%"=="-Restore" if defined CANGEQ_PROFILE_PATH goto profile
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%~dp0%view%" %pane%
exit /b %errorlevel%
:profile
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%~dp0%view%" -Restore -ProfilePath "%CANGEQ_PROFILE_PATH%"
exit /b %errorlevel%
