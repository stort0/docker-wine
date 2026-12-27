#!/usr/bin/env bash
# Runs inside the image build. Registers an extracted portable tool for either
# the Windows/Wine environment or the native Linux environment.
set -euo pipefail

platform="$1"; shift
tool_dir="$1"; shift
folder="$1"; shift

binaries=()
while (($#)) && [ "$1" != "--" ]; do
    binaries+=("$1")
    shift
done
[ "${1:-}" = "--" ] && shift

path_dirs=()
aliases=()
in_aliases=0
while (($#)); do
    if [ "$1" = "--" ]; then
        in_aliases=1
        shift
        continue
    fi
    if ((in_aliases)); then
        aliases+=("$1")
    else
        path_dirs+=("$1")
    fi
    shift
done
((${#path_dirs[@]})) || path_dirs=(.)

if [ "$(id -u)" -ne 0 ]; then
    echo "install-portable-tool.sh: must run as root" >&2
    exit 1
fi

case "$platform" in
    windows)
        extra=/home/wine/.wine/drive_c/x64.extra.bat
        touch "$extra"

        for rel in "${path_dirs[@]}"; do
            if [ "$rel" = "." ] || [ -z "$rel" ]; then
                win_dir="C:\\Tools\\$folder"
            else
                rel_win="${rel//\//\\}"
                win_dir="C:\\Tools\\$folder\\$rel_win"
            fi
            if ! grep -qF "$win_dir" "$extra"; then
                printf 'set PATH=%%PATH%%;%s\r\n' "$win_dir" >> "$extra"
            fi
        done

        chown wine:root "$extra"
        chmod 664 "$extra"

        # Optional extra Windows commands (e.g. python3.exe, pip.cmd) that
        # wrap an executable in the tool directory.
        for alias_entry in "${aliases[@]}"; do
            alias_name="${alias_entry%%=*}"
            alias_cmd="${alias_entry#*=}"
            first="${alias_cmd%% *}"
            if [ ! -f "$tool_dir/$first.exe" ]; then
                echo "install-portable-tool.sh: alias target missing: $tool_dir/$first.exe" >&2
                exit 1
            fi
            if [ "$alias_cmd" = "$first" ]; then
                cp -f "$tool_dir/$first.exe" "$tool_dir/$alias_name.exe"
            else
                rest="${alias_cmd#"$first" }"
                {
                    printf '@echo off\r\n'
                    printf '"%%~dp0%s.exe" %s %%*\r\n' "$first" "$rest"
                } > "$tool_dir/$alias_name.cmd"
            fi
        done

        chown -R wine:root "$tool_dir"
        chmod -R u+rwX,g+rwX "$tool_dir"

        for b in "${binaries[@]}"; do
            name="$(basename -- "$b")"
            ln -sf msvc-wine-run "/usr/local/bin/$name"
        done
        ;;
    linux)
        chown -R root:root "$tool_dir"
        chmod -R u+rwX,go+rX "$tool_dir"

        for b in "${binaries[@]}"; do
            src="$tool_dir/$b"
            if [ ! -e "$src" ]; then
                echo "install-portable-tool.sh: missing binary: $src" >&2
                exit 1
            fi
            chmod 755 "$src"
            name="$(basename -- "$b")"
            ln -sfn "$src" "/usr/local/bin/$name"
        done

        # Also expose Windows .exe launchers in C:\Tools\<folder> so Windows
        # CMake (find_program) and Windows CMD can find the tool. Each launcher
        # is a small shim that runs the corresponding native Linux binary.
        shim="$tool_dir/.msvc-unix-shim.exe"
        if [ -f "$shim" ] && ((${#binaries[@]})); then
            extra=/home/wine/.wine/drive_c/x64.extra.bat
            win_dir="/home/wine/.wine/drive_c/Tools/$folder"
            win_dir_win="C:\\Tools\\$folder"

            rm -rf "$win_dir"
            mkdir -p "$win_dir"
            for b in "${binaries[@]}"; do
                name="$(basename -- "$b")"
                install -o wine -g root -m 755 "$shim" "$win_dir/$name.exe"
            done
            chown wine:root "$win_dir"
            chmod 755 "$win_dir"

            touch "$extra"
            if ! grep -qF "$win_dir_win" "$extra"; then
                printf 'set PATH=%%PATH%%;%s\r\n' "$win_dir_win" >> "$extra"
            fi
            chown wine:root "$extra"
            chmod 664 "$extra"
        fi
        rm -f "$shim"
        ;;
    *)
        echo "install-portable-tool.sh: unknown platform '$platform'" >&2
        exit 1
        ;;
esac

rm -f "$tool_dir/.msvc-install-portable-tool.sh"
