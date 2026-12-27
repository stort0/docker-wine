#!/usr/bin/env bash
# Register the SDK/VS paths in the Wine registry and compile vswhere.exe.
set -euo pipefail

vs_major="${1:?VS_MAJOR is required}"
vs_dir="${2:?VS_DIR is required}"

export XDG_RUNTIME_DIR=/tmp/runtime-wine
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

wine64 reg add 'HKLM\SOFTWARE\Microsoft\Microsoft SDKs\Windows\v10.0' /v InstallationFolder /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null
wine64 reg add 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Microsoft SDKs\Windows\v10.0' /v InstallationFolder /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null
wine64 reg add 'HKLM\SOFTWARE\Microsoft\Windows Kits\Installed Roots' /v KitsRoot10 /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null
wine64 reg add 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots' /v KitsRoot10 /t REG_SZ /d 'C:\Tools\SDK\10\' /f >/dev/null
wine64 reg add 'HKLM\SOFTWARE\Microsoft\VisualStudio\SxS\VS7' /v "${vs_major}.0" /t REG_SZ /d "C:\\Tools\\${vs_dir}\\" /f >/dev/null
wine64 reg add 'HKLM\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\SxS\VS7' /v "${vs_major}.0" /t REG_SZ /d "C:\\Tools\\${vs_dir}\\" /f >/dev/null

wineserver -w
wine64 cmd /c 'C:\x64.bat >nul 2>&1 && cl /nologo /O2 /Fe:C:\vswhere.exe /Fo:C:\vswhere.obj C:\vswhere.c'
mv /home/wine/.wine/drive_c/vswhere.exe "/home/wine/.wine/drive_c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
rm -f /home/wine/.wine/drive_c/vswhere.c /home/wine/.wine/drive_c/vswhere.obj
wine64 cmd /c 'taskkill /F /IM vctip.exe' >/dev/null 2>&1 || true
