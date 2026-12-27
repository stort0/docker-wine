@echo off
call C:\x64.bat >nul 2>&1
%*
set "_msvc_rc=%ERRORLEVEL%"
if defined MSVC_WINE_KILL_HELPERS (
  taskkill /F /IM mspdbsrv.exe >nul 2>&1
  taskkill /F /IM vctip.exe >nul 2>&1
)
exit /b %_msvc_rc%
