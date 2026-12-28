# docker-wine

> Fork of [madduci/docker-msvc-cpp](https://github.com/madduci/docker-msvc-cpp)

Reproducible Linux-based Docker images for cross-compiling with the MSVC compiler, Conan, CMake, Ninja and WiX Toolset, usable as CI base images.

Two MSVC toolchains can be built from this single repository:

| Docker image | Toolchain | Windows packages |
|---|---|---|
| `stort0/docker-wine:base` | Base: WineHQ devel + .NET 4.8 | — |
| `stort0/docker-wine:full-2022` | VS 2022 17.14 / MSVC 14.44.35207 (`cl` 19.44.35230) / Windows SDK 10.0.26100.0 | `vagrant/packages-vs2022/` |
| `stort0/docker-wine:full-2026` | VS 2026 18.13.2 / MSVC 14.52.37025 (`cl` 19.52.37032) / Windows SDK 10.0.28000.0 | `vagrant/packages-vs2026/` |

The MSVC images are built from the same Wine base image (`stort0/docker-wine:base`).

A full MSVC installation is extracted from Windows because it is not freely redistributable.

## Requirements

### Hardware

* Dual-Core CPU with VT-x/AMD-v enabled (for regenerating zips via VirtualBox)
* 16 GB RAM
* Disk: ~100 GB to regenerate everything and build images (toolchain zips ~2.6 GB, Windows 11 Vagrant box ~13 GB plus temporary VM disk, Docker images ~25 GB of unique layers / ~37 GB summed across tags, plus build cache and temp space)
* Fast internet connection (only needed for regenerating zips or if base image is missing)

### Software

* Docker Engine 20+
* For the `./download-tools.sh` flow only:
  * VirtualBox 7.x
  * Vagrant 2.x
  * Vagrant box `gusztavvargadr/windows-11` (downloaded automatically if missing; override with `WINDOWS_BOX=...`)
  * Vagrant's built-in WinRM support
    * Ruby Erb is required (`extra/ruby-erb` on Arch)
* For `./update-portable-tools.sh` only (downloads/builds portable tools):
  * `curl`, `unzip`, `tar`, `sha256sum`, `awk`
  * `python3`

## Build

```bash
./build-docker-images.sh            # all (default)
./build-docker-images.sh base       # only stort0/docker-wine:base
./build-docker-images.sh 2022       # base + VS 2022 image
./build-docker-images.sh 2026       # base + VS 2026 image
```

> [!NOTE]
> `build-docker-images.sh` does **not** download the Windows toolchain archives.

To regenerate the toolchain archives from scratch:

```bash
./download-tools.sh                 # both (2022 then 2026)
./download-tools.sh 2022            # Windows 11 VM -> vagrant/packages-vs2022/*.zip
./download-tools.sh 2026            # Windows 11 VM -> vagrant/packages-vs2026/*.zip

# use a custom Vagrant box
WINDOWS_BOX=user/windows-11 ./download-tools.sh 2026
```

### Portable tools without rebuilding the toolchain

`update-portable-tools.sh` adds or updates portable tools as a small layer on top of the already-built MSVC images. It does not re-provision Vagrant, re-download the Visual Studio/SDK archives or rebuild the Wine base:

```bash
./update-portable-tools.sh                       # apply every portable-tools/*.conf to both images
./update-portable-tools.sh zig                   # only the Zig recipe
./update-portable-tools.sh --list                # show available recipes
./update-portable-tools.sh --tag full-2026 zig   # only one image tag
```

To add another app, create a `portable-tools/<name>.conf`. See [`portable-tools/README.md`](portable-tools/README.md).

## Usage

After building, the working directory is `/home/wine/.wine/drive_c/` and all tools are under `/home/wine/.wine/drive_c/Tools`, with environment setup in `/home/wine/.wine/drive_c/x64.bat`.

The entrypoint (`wine64-entrypoint`) loads the 64-bit Windows CMD, runs `x64.bat`, and executes the passed script. Pass the script path as an argument, or pass a command as separate arguments:

```bash
# run a build.bat from a mounted project (use tag full-2022 or full-2026)
docker run --rm -it \
  -v "$PWD":/home/wine/.wine/drive_c/project \
  stort0/docker-wine:full-2026 \
  "C:/project/build.bat"

# run an arbitrary command (separate arguments, not one quoted string)
docker run --rm stort0/docker-wine:full-2026 cmake --version
docker run --rm stort0/docker-wine:full-2026 conan --version
```

Interactive Windows CMD:

```bash
docker run --rm -it stort0/docker-wine:full-2026
# or in a running container
docker exec -it <container> cmd

C:>cl /?
C:>conan --version
C:>cmake --version
```

### Bash, `docker exec` and plain dev containers

The images also install Linux wrappers in `/usr/local/bin` for:
- `cmake`
- `ctest`
- `cpack`
- `ninja`
- `conan`
- `cl`
- `link`
- `lib`
- `nmake`
- `ml64`
- `rc`
- `dumpbin`
- `editbin`
- `git`
- `candle`
- `light`
- `insignia`

Each wrapper loads `C:\x64.bat` inside Wine and runs the corresponding Windows tool.
There is also `cmd`, which opens the Windows CMD.

```bash
docker run --rm -it stort0/docker-wine:full-2026 bash
# or in a running container
docker exec -it <container> bash

wine:~/.wine/drive_c$ cmake --version  # works, calls CMake through wine
wine:~/.wine/drive_c$ cmd              # opens the windows CMD
C:>
```

A minimal devcontainer works immediately, with no terminal profile or extra packages:

```json
{
  "$schema": "https://raw.githubusercontent.com/devcontainers/spec/refs/heads/main/schemas/devContainer.schema.json",
  "name": "Windows",
  "image": "stort0/docker-wine:full-2026"
}
```

Mounted host directories must be writable by the container user. With the default
build script (`wine` = host UID/GID) they already are. For an image built on a
different host/UID, either rebuild with `./build-docker-images.sh` or adjust
permissions (`chmod -R a+rwX ./project`).

> [!NOTE]
> In bash, wrapper names take precedence over Linux commands with the same name (notably `link` and `git`); these wrappers invoke the Windows toolchain. Use `/usr/bin/link` if you need the Linux coreutils command.

## Caveats

### Encoding

Small encoding issues remain under Wine 12: Windows CMD uses its own code page
(non-ASCII filenames display mangled), and Linux filenames containing raw
Windows-1252 bytes cannot be addressed by their UTF-8 spelling from CMD.

### NMake Makefiles

The *NMake Makefiles* CMake generator still fails under Wine 12 (`nmake`
reports `U1038: internal error : lexer` on CMake's UTF-8 BOM Makefile). Use
*Ninja* (the default) or the *Visual Studio* generators.

### WiX Toolset

WiX validation can fail with `light.exe : error LGHT0216 : An unexpected Win32
exception with error code 0x65B occurred: Function failed`. Pass `-sval` to WiX
`light` via CPack; the MSI then builds successfully:

```cmake
set(CPACK_WIX_LIGHT_EXTRA_FLAGS -sval)
```
