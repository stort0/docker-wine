#!/usr/bin/env bash
set -euo pipefail

TAG="${1:-full-2026}"
docker run --rm -it -v "$(pwd):/home/wine/.wine/drive_c/project" \
  "stort0/docker-wine:${TAG}" "C:/project/build.bat"
