#!/usr/bin/env bash
# Build the base Wine image and the MSVC images from the archives in this repo.
#
# Usage: ./build-docker-images.sh [all|base|2022|2026]   (default: all)
#
# Images:
#   stort0/docker-wine:base             base: Wine (winehq-devel) + .NET 4.8
#   stort0/docker-wine:full-2022        VS 2022 / MSVC 14.44 / SDK 10.0.26100
#   stort0/docker-wine:full-2026        VS 2026 / MSVC 14.52 / SDK 10.0.28000
#
# Base build args WINE_UID/WINE_GID default to the current host user's IDs.
#
# The base image is shared by both MSVC images; Docker reuses its layers.
# The toolchain zips must already exist in vagrant/packages-vs2022 (VS 2022)
# and vagrant/packages-vs2026 (VS 2026). Use ./download-tools.sh to regenerate them.

set -euo pipefail
cd "$(dirname "$0")"

TARGET="${1:-all}"
BASE_IMAGE="stort0/docker-wine:base"

check_packages() {
  local dir="$1" vc="$2"
  local missing=()
  for z in "$vc" SDK.zip CMake.zip Conan.zip Ninja.zip WIX.zip; do
    [ -f "$dir/$z" ] || missing+=("$dir/$z")
  done
  if ((${#missing[@]})); then
    echo "Missing toolchain archive(s):" >&2
    printf '  %s\n' "${missing[@]}" >&2
    echo "Run ./download-tools.sh (requires Vagrant + VirtualBox + cached Windows box) first." >&2
    exit 1
  fi
}

build_base() {
  echo "=== Building base image ${BASE_IMAGE} ==="
  # Match the image user to the invoking host user so bind-mounted workspaces
  # are writable in plain devcontainers and docker exec sessions.
  docker build \
    --build-arg "WINE_UID=$(id -u)" \
    --build-arg "WINE_GID=$(id -g)" \
    -t "${BASE_IMAGE}" -f base/Dockerfile base/
}

build_msvc() {
  local tag="$1" packages="$2" vs_dir="$3" vc_zip="$4" x64_bat="$5" conan_msvc="$6" vs_major="$7" vs_version="$8" vswhere_json="$9"
  echo "=== Building ${tag} ==="
  docker build \
    --build-arg "PACKAGES_DIR=${packages}" \
    --build-arg "VS_DIR=${vs_dir}" \
    --build-arg "VC_ZIP=${vc_zip}" \
    --build-arg "X64_BAT=${x64_bat}" \
    --build-arg "CONAN_MSVC_VERSION=${conan_msvc}" \
    --build-arg "VS_MAJOR=${vs_major}" \
    --build-arg "VS_VERSION=${vs_version}" \
    --build-arg "VSWHERE_JSON=${vswhere_json}" \
    -t "${tag}" -f msvc-cpp/Dockerfile .
}

build_2022() {
  check_packages "vagrant/packages-vs2022" "VC2022.zip"
  build_msvc "stort0/docker-wine:full-2022" \
    "vagrant/packages-vs2022" "VS2022" "VC2022.zip" "x64-vs2022.bat" "194" "17" "17.14.47" "vswhere-vs2022.json"
}

build_2026() {
  check_packages "vagrant/packages-vs2026" "VC2026.zip"
  build_msvc "stort0/docker-wine:full-2026" \
    "vagrant/packages-vs2026" "VS2026" "VC2026.zip" "x64-vs2026.bat" "195" "18" "18.13.2" "vswhere-vs2026.json"
}

case "$TARGET" in
  all) build_base; build_2022; build_2026 ;;
  base) build_base ;;
  2022) build_base; build_2022 ;;
  2026) build_base; build_2026 ;;
  *)
    echo "Usage: $0 [all|base|2022|2026]" >&2
    exit 2
    ;;
esac

echo "Done."
