#!/usr/bin/env bash
# Wrap the Windows Node executable so its stdio works when Wine maps Unix
# pipes/files to plain handles. Invoked by update-portable-tools.sh with the
# extracted tool directory as argument.
set -euo pipefail

context="$1"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${CACHE_DIR:?CACHE_DIR must be set}"
: "${TOOL_BUILD_IMAGE:?TOOL_BUILD_IMAGE must be set}"

shim_hash="$(sha256sum "$script_dir/node-stdio.c" | awk '{print $1}')"
shim="$CACHE_DIR/shims/node-stdio-${shim_hash}.exe"
if [ ! -f "$shim" ]; then
    echo "Building the Node Wine stdio shim ..."
    workdir="$(mktemp -d "${TMPDIR:-/tmp}/node-stdio.XXXXXX")"
    cp "$script_dir/node-stdio.c" "$workdir/"
    chmod 777 "$workdir"
    chmod 644 "$workdir/node-stdio.c"
    if ! docker run --rm --entrypoint bash -v "$workdir:/work" \
        "$TOOL_BUILD_IMAGE" -c '
        set -e
        export HOME=/home/wine WINEPREFIX=/home/wine/.wine WINEARCH=win64
        export XDG_RUNTIME_DIR=/tmp/runtime-wine
        mkdir -p "$XDG_RUNTIME_DIR"
        chmod 700 "$XDG_RUNTIME_DIR"
        wine64 cmd /c "C:\\x64.bat >nul 2>&1 && cd /d Z:\\work && cl /nologo /O2 /MT node-stdio.c" > /work/build.log 2>&1
        [ -f /work/node-stdio.exe ]
    '; then
        cat "$workdir/build.log" >&2 || true
        rm -rf "$workdir"
        echo "prepare-node: failed to build node-stdio.exe" >&2
        exit 1
    fi
    [ -f "$workdir/node-stdio.exe" ] || {
        rm -rf "$workdir"
        echo "prepare-node: node-stdio.exe was not produced" >&2
        exit 1
    }
    mkdir -p "$(dirname "$shim")"
    mv "$workdir/node-stdio.exe" "$shim.tmp.$$"
    rm -rf "$workdir"
    mv "$shim.tmp.$$" "$shim"
fi

mv "$context/node.exe" "$context/node-real.exe"
cp "$shim" "$context/node.exe"
chmod 755 "$context/node.exe" "$context/node-real.exe"
