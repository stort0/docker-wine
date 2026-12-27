# Portable tools

`update-portable-tools.sh` applies these recipes on top of already-built
images without rebuilding the Wine base or the MSVC toolchain.

If you rebuild the core images, run `update-portable-tools.sh` again to re-apply
the tools.

## Recipe format

Each `*.conf` is sourced by `update-portable-tools.sh` as a trusted shell
fragment. The supported variables are:

| Variable | Meaning |
|---|---|
| `TOOL_NAME` | Required unique id; used in labels, cache filenames and, for Linux tools, `/opt/portable-tools/<name>` |
| `TOOL_VERSION` | Informational version used in archive cache filenames (default `unknown`) |
| `TOOL_PLATFORM` | `windows` (default) or `linux` |
| `TOOL_URL` | Required archive download URL |
| `TOOL_SHA256` | Required 64-hex SHA-256 of the archive |
| `TOOL_ARCHIVE` | Optional: `zip`, `tar.xz`, `tar.gz` or `tar`; inferred from `TOOL_URL` when omitted |
| `TOOL_FOLDER` | Folder under `C:\Tools\` (default `TOOL_NAME`) |
| `TOOL_BINARIES` | Commands exposed in `/usr/local/bin` (Windows executable names, or paths relative to the Linux tool root) |
| `TOOL_PATH_DIRS` | Windows only: directories relative to the tool root added to `PATH` in `C:\x64.extra.bat` (`"."` means the tool root) |
| `TOOL_ALIASES` | Optional Windows-only commands created inside the tool folder, as `"name=command"` (spaces are allowed `"pip=python -m pip"`) |
| `TOOL_WINDOWS_SHIM` | Linux only: `yes` (default) installs the Windows `.exe` launcher in `C:\Tools\<TOOL_FOLDER>`; `no` skips it |
| `TOOL_LINUX_WRAPPERS` | Windows only: `yes` (default) adds `/usr/local/bin` wrappers; `no` exposes the tool only to Windows CMake/CMD |

Supported archives are `.zip`, `.tar.xz`, `.tar.gz` and `.tar`; a single
top-level directory in the archive is stripped automatically.
