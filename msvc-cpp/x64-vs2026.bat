@echo off

set CONAN_REVISIONS_ENABLED=1
set CONAN_USE_ALWAYS_SHORT_PATHS=1
set CONAN_NON_INTERACTIVE=1

set CMAKE_GENERATOR=Ninja

call "C:\Tools\VS2026\VC\Auxiliary\Build\vcvarsall.bat" x64 >nul
if errorlevel 1 exit /b %errorlevel%

set PATH=C:\Tools\Git\cmd;C:\Tools\Conan\conan;C:\Tools\CMake\bin;C:\Tools\Wix;C:\Tools\Ninja;%PATH%

rem Optional extra tool paths (added by update-portable-tools.sh)
if exist C:\x64.extra.bat call C:\x64.extra.bat
