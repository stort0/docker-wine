#!/usr/bin/env bash
# Generate the MSVC/Windows SDK libc paths file for Zig inside an image.
# Invoked by install-portable-tool.sh as:
#   windows-setup.sh TOOL_DIR FOLDER EXTRA_BAT
set -euo pipefail

tool_dir="$1"
folder="$2"
extra="$3"
drive="/home/wine/.wine/drive_c"

# Remove the old Linux Zig installation if this image was previously updated
# with it.
rm -rf /opt/portable-tools/zig

sdk_include="$(find "$drive/Tools/SDK/10/Include" -mindepth 1 -maxdepth 1 -type d -name '10.0.*' 2>/dev/null | sort -V | tail -n 1 || true)"
[ -n "$sdk_include" ] || {
    echo "zig setup: Windows SDK include directory not found" >&2
    exit 1
}
sdk_version="$(basename "$sdk_include")"
sdk_root="$drive/Tools/SDK/10"

vs_include="$(find "$drive/Tools" -type f -path '*/VC/Tools/MSVC/*/include/vcruntime.h' -printf '%h\n' 2>/dev/null | sort -V | tail -n 1 || true)"
[ -n "$vs_include" ] || {
    echo "zig setup: MSVC include directory not found" >&2
    exit 1
}
vs_tools="$(dirname "$vs_include")"

winpath() {
    local p="${1#"$drive"/}"
    printf 'C:\\%s' "$(printf '%s' "$p" | tr '/' '\\')"
}

{
    printf 'include_dir=%s\n' "$(winpath "$sdk_root/Include/$sdk_version/ucrt")"
    printf 'sys_include_dir=%s\n' "$(winpath "$vs_include")"
    printf 'crt_dir=%s\n' "$(winpath "$sdk_root/Lib/$sdk_version/ucrt/x64")"
    printf 'msvc_lib_dir=%s\n' "$(winpath "$vs_tools/lib/x64")"
    printf 'kernel32_lib_dir=%s\n' "$(winpath "$sdk_root/Lib/$sdk_version/um/x64")"
    printf 'cc_dir=\n'
    printf 'darwin_sdk_dir=\n'
} > "$tool_dir/zig-libc.txt"

line="set ZIG_LIBC=C:\\Tools\\${folder}\\zig-libc.txt"
if ! grep -qF 'ZIG_LIBC=' "$extra" 2>/dev/null; then
    printf '%s\r\n' "$line" >> "$extra"
fi

chown wine:root "$tool_dir/zig-libc.txt" "$extra"
chmod 664 "$extra"
