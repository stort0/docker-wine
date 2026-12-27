#!/usr/bin/env bash
# Provision the Windows VM so it downloads/installs Visual Studio and writes
# the toolchain archives into:
#   vagrant/packages-vs2022/  for VS_TARGET=2022
#   vagrant/packages-vs2026/  for VS_TARGET=2026
#
# Usage: ./download-tools.sh [2022|2026|all]   (default: all)
#
# Requires: Vagrant + VirtualBox. The Vagrant box is downloaded if missing.
# The VM is halted and destroyed after a successful provision; the zips stay
# in the repository.

set -euo pipefail
cd "$(dirname "$0")/vagrant"

TARGET="${1:-all}"
VAGRANT_BOX="${WINDOWS_BOX:-gusztavvargadr/windows-11}"
export WINDOWS_BOX="$VAGRANT_BOX"

ensure_vagrant_box() {
  if VAGRANT_NO_COLOR=1 vagrant box list |
      grep -qE "^${VAGRANT_BOX//./\\.}[[:space:]]+\(virtualbox"; then
    echo "=== Vagrant box ${VAGRANT_BOX} already present ==="
  else
    echo "=== Downloading Vagrant box ${VAGRANT_BOX} ==="
    vagrant box add --provider virtualbox "$VAGRANT_BOX"
  fi
}

provision() {
  local vs="$1"
  echo "=== Provisioning toolchain archives for VS ${vs} ==="
  export VS_TARGET="$vs"
  export VAGRANT_DOTFILE_PATH=".vagrant-vs${vs}"
  vagrant up --provider=virtualbox
  vagrant halt
  vagrant destroy -f
}

case "$TARGET" in
  2022|2026|all) ;;
  *)
    echo "Usage: $0 [2022|2026|all]" >&2
    exit 2
    ;;
esac

ensure_vagrant_box

case "$TARGET" in
  2022|2026) provision "$TARGET" ;;
  all)
    provision 2022
    provision 2026
    ;;
esac
