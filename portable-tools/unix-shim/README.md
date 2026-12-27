# Unix launcher shim

Small Windows console executable (`unix-shim.exe`) used to expose a native
Linux portable tool to Windows CMake and CMD under Wine.

## How it is used

For a `TOOL_PLATFORM=linux` recipe with `TOOL_WINDOWS_SHIM=yes`,
`update-portable-tools.sh` builds the shim once with the image's MSVC
compiler, caches it in `portable-tools/.cache/shims/`, and
`../install-portable-tool.sh` places a copy at
`C:\Tools\<TOOL_FOLDER>\<binary>.exe` and adds that folder to
`C:\x64.extra.bat`.

At runtime the shim derives the target executable from its own module name,
for example `C:\Tools\Zig\zig.exe` -> `/usr/local/bin/zig`. It forwards:

- command-line arguments as UTF-8,
- a filtered Unix environment (plus `WINE_HOST_*` mappings and `HOME`/`PATH`
  fallbacks),
- stdin/stdout/stderr, including Wine pipe handles via pump threads, and
- the Linux process exit status.
