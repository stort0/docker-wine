#!/usr/bin/env bash
# Create the Linux-side command aliases and fix ownership of the VS installer metadata.
set -euo pipefail

chmod 755 /usr/local/bin/wine-run
ln -sf /usr/local/bin/wine64-entrypoint /usr/local/bin/cmd

for t in cmake ctest cpack ninja conan cl link lib nmake ml64 rc dumpbin editbin \
    git candle light heat insignia; do
    ln -sf wine-run "/usr/local/bin/${t}"
done

installer_dir="/home/wine/.wine/drive_c/Program Files (x86)/Microsoft Visual Studio/Installer"
mkdir -p "$installer_dir"
install -o wine -g root -m 0644 /tmp/vswhere.json "$installer_dir/vswhere.json"
rm -f /tmp/vswhere.json

chown -R wine:root "/home/wine/.wine/drive_c/Program Files (x86)"
