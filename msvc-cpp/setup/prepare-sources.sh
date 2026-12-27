#!/usr/bin/env bash
# Extract the VS/SDK/tool archives copied into the sources stage.
set -euo pipefail

vs_dir="${1:?VS_DIR is required}"
vc_zip="${2:?VC_ZIP is required}"

extract_zip() {
    local dest="$1" archive="$2" rc=0
    unzip -d "$dest" -q "$archive" || rc=$?
    # unzip exits with 1 for warnings (e.g. Windows archives containing
    # backslash path separators) even when extraction succeeded.
    if ((rc > 1)); then
        echo "prepare-sources: unzip failed for ${archive} (exit ${rc})" >&2
        return "$rc"
    fi
}

echo "Extracting Visual C++ compiler"
mkdir -p "Tools/${vs_dir}"
extract_zip "Tools/${vs_dir}/" "$vc_zip"

echo "Extracting Windows SDK"
mkdir -p Tools/SDK
extract_zip Tools/SDK/ SDK.zip

echo "Removing arm libraries from SDK"
find ./Tools/SDK -type d -name 'arm*' -exec rm -rf "{}" \; || echo "Done"

echo "Removing old SDK versions"
find ./Tools/SDK -type d -name '10.0.1[4-6]???.0' -exec rm -rf "{}" \; || echo "Done"

echo "Extracting CMake"
extract_zip Tools/ CMake.zip

echo "Extracting Conan"
extract_zip Tools/ Conan.zip

echo "Extracting Ninja"
extract_zip Tools/Ninja Ninja.zip

echo "Extracting Wix Toolset"
extract_zip Tools/Wix WIX.zip

echo "Extracting Git"
extract_zip Tools/Git Git.zip
