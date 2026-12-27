#!/usr/bin/env bash
# Prepare the extracted Windows Zig tool for Wine 12. Invoked by
# update-portable-tools.sh with the extracted tool directory as argument.
set -euo pipefail

context="$1"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${CACHE_DIR:?CACHE_DIR must be set}"
: "${TOOL_BUILD_IMAGE:?TOOL_BUILD_IMAGE must be set}"

command -v python3 >/dev/null 2>&1 || {
    echo "prepare-zig: python3 is required" >&2
    exit 1
}

# Build (and cache) the small compatibility DLL imported by the patched zig.exe.
dll_hash="$(
    cat "$script_dir/zighk.c" "$script_dir/zighk.def" |
        sha256sum | awk '{print $1}'
)"
dll="$CACHE_DIR/shims/zighk-${dll_hash}.dll"
if [ ! -f "$dll" ]; then
    echo "Building the Zig Wine compatibility DLL ..."
    workdir="$(mktemp -d "${TMPDIR:-/tmp}/zig-hook.XXXXXX")"
    cp "$script_dir/zighk.c" "$script_dir/zighk.def" "$workdir/"
    chmod 777 "$workdir"
    chmod 644 "$workdir/zighk.c" "$workdir/zighk.def"
    if ! docker run --rm --entrypoint bash -v "$workdir:/work" \
        "$TOOL_BUILD_IMAGE" -c '
        set -e
        export HOME=/home/wine WINEPREFIX=/home/wine/.wine WINEARCH=win64
        export XDG_RUNTIME_DIR=/tmp/runtime-wine
        mkdir -p "$XDG_RUNTIME_DIR"
        chmod 700 "$XDG_RUNTIME_DIR"
        wine64 cmd /c "C:\\x64.bat >nul 2>&1 && cd /d Z:\\work && cl /nologo /LD /MT /wd4005 zighk.c /link /DEF:zighk.def ntdll.lib /OUT:zighk.dll" > /work/build.log 2>&1
        [ -f /work/zighk.dll ]
    '; then
        cat "$workdir/build.log" >&2 || true
        rm -rf "$workdir"
        echo "prepare-zig: failed to build zighk.dll" >&2
        exit 1
    fi
    [ -f "$workdir/zighk.dll" ] || {
        rm -rf "$workdir"
        echo "prepare-zig: zighk.dll was not produced" >&2
        exit 1
    }
    mkdir -p "$(dirname "$dll")"
    mv "$workdir/zighk.dll" "$dll.tmp.$$"
    rm -rf "$workdir"
    mv "$dll.tmp.$$" "$dll"
fi

cp "$dll" "$context/zighk.dll"

python3 "$script_dir/patch-zig.py" "$context/zig.exe" "$context/zig.exe.tmp.$$"
chmod 755 "$context/zig.exe.tmp.$$"
mv "$context/zig.exe.tmp.$$" "$context/zig.exe"

python3 "$script_dir/patch-lib.py" "$context/lib"
