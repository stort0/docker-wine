#!/usr/bin/env bash
# Replace the generic wine-run symlink for `node` with a wrapper that handles
# act's process.execPath probe and then execs node through wine-run.
# Invoked by install-portable-tool.sh as: windows-setup.sh TOOL_DIR FOLDER EXTRA_BAT
set -euo pipefail

rm -f /usr/local/bin/node
cat > /usr/local/bin/node <<'WRAPPER'
#!/bin/sh
# act probes `node --no-warnings -e "console.log(process.execPath)"` and then
# executes the reported path directly in the Linux container. Report this
# Linux wrapper so actions run through Wine instead of trying to execute the
# Windows Node executable path from Linux.
if [ "$#" -eq 3 ] && [ "$1" = "--no-warnings" ] && [ "$2" = "-e" ] && [ "$3" = "console.log(process.execPath)" ]; then
    printf '%s\n' /usr/local/bin/node
    exit 0
fi
export WINE_RUN_TOOL=node
exec /usr/local/bin/wine-run "$@"
WRAPPER
chmod 755 /usr/local/bin/node
chown root:root /usr/local/bin/node
