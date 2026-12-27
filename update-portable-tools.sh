#!/usr/bin/env bash
# Add or update portable Windows tools in the already-built MSVC images.
# Unlike build-docker-images.sh, this only adds a small layer on top of the
# existing image: it does not rebuild the Wine base or re-extract MSVC/SDK.
#
# Usage: ./update-portable-tools.sh [--tag TAG]... [tool ...]
#   tool: recipe name from portable-tools/<tool>.conf, or a path to a .conf
#   No tool names: all portable-tools/*.conf recipes
#   No --tag: both full-2022 and full-2026
#
# Examples:
#   ./update-portable-tools.sh
#   ./update-portable-tools.sh python
#   ./update-portable-tools.sh --tag full-2026 zig

set -euo pipefail
cd "$(dirname "$0")"

ROOT=$PWD
IMAGE_REPO="${IMAGE_REPO:-stort0/docker-wine}"
RECIPE_DIR="$ROOT/portable-tools"
CACHE_DIR="${PORTABLE_TOOLS_CACHE:-$RECIPE_DIR/.cache}"
DEFAULT_TAGS=(full-2022 full-2026)

die() {
    echo "update-portable-tools: $*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Usage: ./update-portable-tools.sh [--tag TAG]... [tool ...]

Adds or updates portable Windows tools in existing local MSVC images.

  --tag TAG   Image tag to update (default: full-2022 and full-2026)
  --list      List available tool recipes
  -h, --help  Show this help

With no tool names, every portable-tools/*.conf recipe is applied.
EOF
}

list_recipes() {
    local f
    shopt -s nullglob
    for f in "$RECIPE_DIR"/*.conf; do
        basename "$f" .conf
    done
    shopt -u nullglob
}

tags=()
requested=()
while (($#)); do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --list)
            list_recipes
            exit 0
            ;;
        --tag)
            (($# >= 2)) || die "--tag requires an argument"
            tags+=("$2")
            shift 2
            ;;
        --tag=*)
            tags+=("${1#*=}")
            shift
            ;;
        -*)
            die "unknown option: $1 (try --help)"
            ;;
        *)
            requested+=("$1")
            shift
            ;;
    esac
done

((${#tags[@]})) || tags=("${DEFAULT_TAGS[@]}")

for cmd in docker curl unzip tar sha256sum; do
    command -v "$cmd" >/dev/null 2>&1 || die "required command not found: $cmd"
done

resolve_recipe() {
    local arg="$1"
    if [ -f "$arg" ]; then
        printf '%s\n' "$arg"
    elif [ -f "$RECIPE_DIR/$arg.conf" ]; then
        printf '%s\n' "$RECIPE_DIR/$arg.conf"
    else
        local available
        available="$(list_recipes | tr '\n' ' ')"
        die "unknown tool '$arg' (available: ${available:-none})"
    fi
}

recipes=()
if ((${#requested[@]} == 0)); then
    shopt -s nullglob
    recipes=("$RECIPE_DIR"/*.conf)
    shopt -u nullglob
    ((${#recipes[@]})) || die "no recipes found in $RECIPE_DIR"
else
    for r in "${requested[@]}"; do
        recipes+=("$(resolve_recipe "$r")")
    done
fi

for tag in "${tags[@]}"; do
    image="$IMAGE_REPO:$tag"
    docker image inspect "$image" >/dev/null 2>&1 ||
        die "image $image not found; build it first with ./build-docker-images.sh"
done

load_recipe() {
    local file="$1"

    TOOL_NAME=""
    TOOL_VERSION=""
    TOOL_PLATFORM=""
    TOOL_URL=""
    TOOL_SHA256=""
    TOOL_ARCHIVE=""
    TOOL_FOLDER=""
    TOOL_BINARIES=()
    TOOL_PATH_DIRS=()
    TOOL_ALIASES=()
    TOOL_WINDOWS_SHIM=""
    TOOL_LINUX_WRAPPERS=""

    # shellcheck disable=SC1090
    source "$file"

    [ -n "${TOOL_NAME:-}" ] || die "$file: TOOL_NAME is required"
    [[ "$TOOL_NAME" =~ ^[A-Za-z0-9._-]+$ ]] || die "$file: invalid TOOL_NAME '$TOOL_NAME'"
    [ -n "${TOOL_URL:-}" ] || die "$file: TOOL_URL is required"
    [ -n "${TOOL_SHA256:-}" ] || die "$file: TOOL_SHA256 is required"

    TOOL_SHA256="${TOOL_SHA256,,}"
    [[ "$TOOL_SHA256" =~ ^[0-9a-f]{64}$ ]] ||
        die "$file: TOOL_SHA256 must be 64 hex characters"

    TOOL_VERSION="${TOOL_VERSION:-unknown}"
    TOOL_PLATFORM="${TOOL_PLATFORM:-windows}"
    case "$TOOL_PLATFORM" in
        windows|linux) ;;
        *) die "$file: invalid TOOL_PLATFORM '$TOOL_PLATFORM' (use windows or linux)" ;;
    esac

    TOOL_FOLDER="${TOOL_FOLDER:-$TOOL_NAME}"
    [[ "$TOOL_FOLDER" =~ ^[A-Za-z0-9._-]+$ ]] ||
        die "$file: invalid TOOL_FOLDER '$TOOL_FOLDER'"

    TOOL_WINDOWS_SHIM="${TOOL_WINDOWS_SHIM:-yes}"
    TOOL_LINUX_WRAPPERS="${TOOL_LINUX_WRAPPERS:-yes}"
    case "$TOOL_WINDOWS_SHIM" in
        yes|no) ;;
        *) die "$file: invalid TOOL_WINDOWS_SHIM '$TOOL_WINDOWS_SHIM' (use yes or no)" ;;
    esac
    case "$TOOL_LINUX_WRAPPERS" in
        yes|no) ;;
        *) die "$file: invalid TOOL_LINUX_WRAPPERS '$TOOL_LINUX_WRAPPERS' (use yes or no)" ;;
    esac

    if [ -z "${TOOL_ARCHIVE:-}" ]; then
        local url_path="${TOOL_URL%%[?#]*}"
        case "${url_path,,}" in
            *.zip) TOOL_ARCHIVE=zip ;;
            *.tar.xz|*.txz) TOOL_ARCHIVE=tar.xz ;;
            *.tar.gz|*.tgz) TOOL_ARCHIVE=tar.gz ;;
            *.tar) TOOL_ARCHIVE=tar ;;
            *) die "$file: cannot infer archive type from URL; set TOOL_ARCHIVE=zip|tar.xz|tar.gz|tar" ;;
        esac
    fi
    case "$TOOL_ARCHIVE" in
        zip|tar.xz|tar.gz|tar) ;;
        *) die "$file: invalid TOOL_ARCHIVE '$TOOL_ARCHIVE' (use zip, tar.xz, tar.gz or tar)" ;;
    esac

    local b d
    for b in "${TOOL_BINARIES[@]}"; do
        [[ "$b" =~ ^[A-Za-z0-9._+/-]+$ && "$b" != /* && "/$b/" != *"/../"* ]] ||
            die "$file: invalid TOOL_BINARIES entry '$b'"
    done
    ((${#TOOL_PATH_DIRS[@]})) || TOOL_PATH_DIRS=(.)
    for d in "${TOOL_PATH_DIRS[@]}"; do
        [[ "$d" == "." || "$d" =~ ^[A-Za-z0-9._/-]+$ ]] ||
            die "$file: invalid TOOL_PATH_DIRS entry '$d'"
        [[ "/$d/" != *"/../"* && "$d" != /* ]] ||
            die "$file: TOOL_PATH_DIRS entry must stay inside the tool '$d'"
    done
    local a alias_name alias_cmd
    for a in "${TOOL_ALIASES[@]}"; do
        [[ "$a" == *=* ]] || die "$file: invalid TOOL_ALIASES entry '$a' (use name=command)"
        alias_name="${a%%=*}"
        alias_cmd="${a#*=}"
        [[ "$alias_name" =~ ^[A-Za-z0-9._+-]+$ ]] ||
            die "$file: invalid TOOL_ALIASES name '$alias_name'"
        [[ "$alias_cmd" =~ ^[A-Za-z0-9._+\ -]+$ && "$alias_cmd" != " "* && "$alias_cmd" != *" " ]] ||
            die "$file: invalid TOOL_ALIASES command '$alias_cmd'"
    done

    TOOL_LABEL_KEY="org.docker-wine.portable.${TOOL_NAME//[^A-Za-z0-9_.-]/-}"
    TOOL_LABEL_VALUE="$(
        {
            printf '%s\n' "$TOOL_SHA256" "$TOOL_PLATFORM" "$TOOL_ARCHIVE" "$TOOL_FOLDER"
            printf '%s\n' "$TOOL_WINDOWS_SHIM" "$TOOL_LINUX_WRAPPERS"
            printf '%s\n' "${TOOL_BINARIES[@]}"
            printf '%s\n' "${TOOL_PATH_DIRS[@]}"
            printf '%s\n' "${TOOL_ALIASES[@]}"
            if [ "$TOOL_PLATFORM" = linux ] && [ "$TOOL_WINDOWS_SHIM" = yes ]; then
                cat "$ROOT/portable-tools/unix-shim/unix-shim.c" \
                    "$ROOT/portable-tools/unix-shim/unix-shim.asm"
            fi
            cat "$ROOT/portable-tools/install-portable-tool.sh"
        } | sha256sum | awk '{print $1}'
    )"
}

fetch_archive() {
    local safe_version="${TOOL_VERSION//[^A-Za-z0-9._+-]/_}"
    ARCHIVE="$CACHE_DIR/archives/${TOOL_NAME}-${safe_version}.${TOOL_ARCHIVE}"
    mkdir -p "$(dirname "$ARCHIVE")"

    if [ -f "$ARCHIVE" ] &&
        printf '%s  %s\n' "$TOOL_SHA256" "$ARCHIVE" | sha256sum -c --status - 2>/dev/null; then
        return
    fi

    local tmp="$ARCHIVE.part.$$"
    echo "Downloading $TOOL_NAME $TOOL_VERSION ..."
    if ! curl -fL --retry 3 --retry-delay 2 --connect-timeout 30 -o "$tmp" "$TOOL_URL"; then
        rm -f "$tmp"
        die "download failed: $TOOL_URL"
    fi

    local actual
    actual="$(sha256sum "$tmp" | awk '{print $1}')"
    if [ "$actual" != "$TOOL_SHA256" ]; then
        rm -f "$tmp"
        die "$TOOL_NAME: SHA-256 mismatch (expected $TOOL_SHA256, got $actual)"
    fi
    mv "$tmp" "$ARCHIVE"
}

ensure_unix_shim() {
    [ "$TOOL_PLATFORM" = linux ] && [ "$TOOL_WINDOWS_SHIM" = yes ] || return 0

    local src_hash
    src_hash="$(
        cat "$ROOT/portable-tools/unix-shim/unix-shim.c" \
            "$ROOT/portable-tools/unix-shim/unix-shim.asm" | sha256sum | awk '{print $1}'
    )"
    UNIX_SHIM="$CACHE_DIR/shims/unix-shim-${src_hash}.exe"
    [ -f "$UNIX_SHIM" ] && return 0

    echo "Building the Unix launcher shim ..."
    local workdir
    workdir="$(mktemp -d "${TMPDIR:-/tmp}/msvc-unix-shim.XXXXXX")"
    cp "$ROOT/portable-tools/unix-shim/unix-shim.c" \
        "$ROOT/portable-tools/unix-shim/unix-shim.asm" "$workdir/"
    chmod 777 "$workdir"
    chmod 644 "$workdir/unix-shim.c" "$workdir/unix-shim.asm"

    if ! docker run --rm --entrypoint bash -v "$workdir:/work" \
        "$IMAGE_REPO:${tags[0]}" -c '
        set -e
        cd /work
        ml64 /c /nologo /Foshim_asm.obj unix-shim.asm
        cl /nologo /O2 /W3 /c /Foshim_c.obj unix-shim.c
        cl /nologo shim_c.obj shim_asm.obj /Fe:unix-shim.exe /link /subsystem:console shell32.lib
    '; then
        rm -rf "$workdir"
        die "failed to build the Unix launcher shim"
    fi
    [ -f "$workdir/unix-shim.exe" ] || {
        rm -rf "$workdir"
        die "Unix launcher shim was not produced"
    }
    mkdir -p "$(dirname "$UNIX_SHIM")"
    mv "$workdir/unix-shim.exe" "$UNIX_SHIM.tmp.$$"
    rm -rf "$workdir"
    mv "$UNIX_SHIM.tmp.$$" "$UNIX_SHIM"
}

prepare_context() {
    CONTEXT="$CACHE_DIR/extracted/${TOOL_NAME}-${TOOL_SHA256}"
    if [ ! -d "$CONTEXT" ]; then
        local tmp="$CACHE_DIR/extracted/.tmp-${TOOL_NAME}-$$"
        rm -rf "$tmp"
        mkdir -p "$tmp/raw" "$tmp/content"
        case "$TOOL_ARCHIVE" in
            zip) unzip -q "$ARCHIVE" -d "$tmp/raw" ;;
            tar.xz) tar -xJf "$ARCHIVE" -C "$tmp/raw" ;;
            tar.gz) tar -xzf "$ARCHIVE" -C "$tmp/raw" ;;
            tar) tar -xf "$ARCHIVE" -C "$tmp/raw" ;;
        esac

        # Portable zips usually wrap everything in one top-level directory.
        local entries=()
        shopt -s nullglob dotglob
        entries=("$tmp/raw"/*)
        local src="$tmp/raw"
        if ((${#entries[@]} == 1)) && [ -d "${entries[0]}" ] && [ ! -L "${entries[0]}" ]; then
            src="${entries[0]}"
        fi
        local items=("$src"/*)
        if ((${#items[@]})); then
            mv "${items[@]}" "$tmp/content/"
        fi
        shopt -u nullglob dotglob

        rm -rf "$CONTEXT"
        mkdir -p "$(dirname "$CONTEXT")"
        mv "$tmp/content" "$CONTEXT"
        rm -rf "$tmp"
    fi

    cp "$ROOT/portable-tools/install-portable-tool.sh" \
        "$CONTEXT/.msvc-install-portable-tool.sh"
    if [ "$TOOL_PLATFORM" = linux ] && [ "$TOOL_WINDOWS_SHIM" = yes ]; then
        cp "$UNIX_SHIM" "$CONTEXT/.msvc-unix-shim.exe"
    else
        rm -f "$CONTEXT/.msvc-unix-shim.exe"
    fi
}

build_for_tag() {
    local tag="$1"
    local image="$IMAGE_REPO:$tag"
    local installed

    installed="$(
        docker image inspect --format "{{ index .Config.Labels \"${TOOL_LABEL_KEY}\" }}" \
            "$image" 2>/dev/null || true
    )"
    if [ "$installed" = "$TOOL_LABEL_VALUE" ]; then
        echo "  $image: $TOOL_NAME $TOOL_VERSION already up to date"
        return
    fi

    echo "  $image: adding/updating $TOOL_NAME $TOOL_VERSION ($TOOL_PLATFORM)"
    local dockerfile="$CACHE_DIR/dockerfiles/${TOOL_NAME}-${tag}.Dockerfile"
    mkdir -p "$(dirname "$dockerfile")"
    {
        printf 'FROM %s\n\n' "$image"
        printf 'USER root\n\n'
        printf 'LABEL %s="%s"\n' "$TOOL_LABEL_KEY" "$TOOL_LABEL_VALUE"
        local dest
        if [ "$TOOL_PLATFORM" = windows ]; then
            dest="/home/wine/.wine/drive_c/Tools/$TOOL_FOLDER"
            printf "RUN rm -rf '%s'\n" "$dest"
            printf "COPY --chown=wine:root . '%s/'\n" "$dest"
            printf 'RUN bash '
        else
            dest="/opt/portable-tools/$TOOL_NAME"
            printf "RUN rm -rf '%s'\n" "$dest"
            printf "COPY --chown=root:root . '%s/'\n" "$dest"
            printf 'RUN bash '
        fi
        printf "'%s/.msvc-install-portable-tool.sh' '%s' '%s' '%s' " \
            "$dest" "$TOOL_PLATFORM" "$dest" "$TOOL_FOLDER"
        local b d
        if [ "$TOOL_PLATFORM" = linux ] || [ "$TOOL_LINUX_WRAPPERS" = yes ]; then
            for b in "${TOOL_BINARIES[@]}"; do
                printf "'%s' " "$b"
            done
        fi
        printf -- '-- '
        for d in "${TOOL_PATH_DIRS[@]}"; do
            printf "'%s' " "$d"
        done
        if ((${#TOOL_ALIASES[@]})); then
            printf -- '-- '
            for b in "${TOOL_ALIASES[@]}"; do
                printf "'%s' " "$b"
            done
        fi
        printf '\n\nUSER wine\n'
    } >"$dockerfile"

    docker build -t "$image" -f "$dockerfile" "$CONTEXT"
}

for recipe in "${recipes[@]}"; do
    load_recipe "$recipe"
    echo "=== $TOOL_NAME $TOOL_VERSION ==="
    fetch_archive
    ensure_unix_shim
    prepare_context
    for tag in "${tags[@]}"; do
        build_for_tag "$tag"
    done
done

echo "Done."
