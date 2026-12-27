#!/usr/bin/env python3
"""Patch the portable Windows Zig standard library for use under Wine 12.

Wine 12's NtLockFile rejects a non-NULL IoStatusBlock, its NtUnlockFile rejects
a non-zero Key argument, and its NtQueryAttributesFile resolves RootDirectory-
relative paths relative to the process working directory instead of the root
handle. These changes make Zig programs built with this toolchain avoid all
three issues:

* NtLockFile/NtUnlockFile declarations take nullable pointers and the callers
  pass null.
* dirAccessWindows uses NtCreateFile instead of NtQueryAttributesFile.
* LibCInstallation.findNative honors the ZIG_LIBC paths file, so helper tools
  such as translate-c use the same MSVC/SDK paths as the Zig driver.
"""
from pathlib import Path
import re
import sys


def replace_once(text, old, new, what):
    if old not in text:
        raise SystemExit(f"patch-lib: missing expected text for {what}")
    if text.count(old) != 1:
        raise SystemExit(f"patch-lib: ambiguous text for {what}")
    return text.replace(old, new)


def patch_ntdll(path):
    s = path.read_text()
    s = replace_once(
        s,
        """pub extern "ntdll" fn NtLockFile(
    FileHandle: HANDLE,
    Event: ?HANDLE,
    ApcRoutine: ?*align(2) const IO_APC_ROUTINE,
    ApcContext: ?*anyopaque,
    IoStatusBlock: *IO_STATUS_BLOCK,
""",
        """pub extern "ntdll" fn NtLockFile(
    FileHandle: HANDLE,
    Event: ?HANDLE,
    ApcRoutine: ?*align(2) const IO_APC_ROUTINE,
    ApcContext: ?*anyopaque,
    IoStatusBlock: ?*IO_STATUS_BLOCK,
""",
        "NtLockFile declaration",
    )
    s = replace_once(
        s,
        """pub extern "ntdll" fn NtUnlockFile(
    FileHandle: HANDLE,
    IoStatusBlock: *IO_STATUS_BLOCK,
    ByteOffset: *const LARGE_INTEGER,
    Length: *const LARGE_INTEGER,
    Key: ULONG,
) callconv(.winapi) NTSTATUS;
""",
        """pub extern "ntdll" fn NtUnlockFile(
    FileHandle: HANDLE,
    IoStatusBlock: *IO_STATUS_BLOCK,
    ByteOffset: *const LARGE_INTEGER,
    Length: *const LARGE_INTEGER,
    Key: ?*const ULONG,
) callconv(.winapi) NTSTATUS;
""",
        "NtUnlockFile declaration",
    )
    path.write_text(s)


def patch_threaded(path):
    s = path.read_text()

    # NtLockFile takes a nullable IoStatusBlock: pass null under Wine.
    pat = re.compile(r"(NtLockFile\(\s*[^,]+,\s*null,\s*null,\s*null,\s*)&(?:w\.)?io_status_block")
    s, n = pat.subn(r"\1null", s)
    if n != 5:
        raise SystemExit(f"patch-lib: expected 5 NtLockFile calls, patched {n}")

    # NtUnlockFile's Key is now a nullable pointer: pass null.
    pat = re.compile(
        r"(NtUnlockFile\(\s*[^,]+,\s*&[^,]+,\s*&windows_lock_range_off,\s*&windows_lock_range_len,\s*)0(\s*,?\s*\))"
    )
    s, n = pat.subn(r"\1null\2", s)
    if n != 4:
        raise SystemExit(f"patch-lib: expected 4 NtUnlockFile calls, patched {n}")

    # Remove io_status_block variables that are now unused in fileLock and
    # fileTryLock (but keep the one in fileDowngradeLock, used by its unlock).
    for flag in (".FALSE,", ".TRUE,"):
        old = f"""        var io_status_block: windows.IO_STATUS_BLOCK = undefined;
        const syscall: Syscall = try .start();
        while (true) switch (windows.ntdll.NtLockFile(
            file.handle,
            null,
            null,
            null,
            null,
            &windows_lock_range_off,
            &windows_lock_range_len,
            null,
            {flag}
            .fromBool(exclusive),
        )) {{"""
        new = f"""        const syscall: Syscall = try .start();
        while (true) switch (windows.ntdll.NtLockFile(
            file.handle,
            null,
            null,
            null,
            null,
            &windows_lock_range_off,
            &windows_lock_range_len,
            null,
            {flag}
            .fromBool(exclusive),
        )) {{"""
        if old not in s:
            raise SystemExit(f"patch-lib: missing lock block for {flag}")
        if s.count(old) != 1:
            raise SystemExit(f"patch-lib: ambiguous lock block for {flag}")
        s = s.replace(old, new)

    # dirAccessWindows: use NtCreateFile, because Wine's NtQueryAttributesFile
    # mishandles paths relative to a RootDirectory handle.
    start = s.index("fn dirAccessWindows(")
    end = s.index("const dirCreateFile = switch (native_os)")
    new_fn = """fn dirAccessWindows(
    userdata: ?*anyopaque,
    dir: Dir,
    sub_path: []const u8,
    options: Dir.AccessOptions,
) Dir.AccessError!void {
    const t: *Threaded = @ptrCast(@alignCast(userdata));
    _ = t;

    _ = options; // TODO

    if (std.mem.eql(u8, sub_path, ".") or std.mem.eql(u8, sub_path, "..")) return;
    const sub_path_w = try sliceToPrefixedFileW(dir.handle, sub_path, .{});
    const attr: windows.OBJECT.ATTRIBUTES = .{
        .RootDirectory = if (Dir.path.isAbsoluteWindowsWtf16(sub_path_w.span())) null else dir.handle,
        .ObjectName = @constCast(&sub_path_w.string()),
    };
    var handle: windows.HANDLE = undefined;
    var io_status_block: windows.IO_STATUS_BLOCK = undefined;
    const syscall: Syscall = try .start();
    while (true) switch (windows.ntdll.NtCreateFile(
        &handle,
        .{
            .STANDARD = .{ .SYNCHRONIZE = true },
            .SPECIFIC = .{ .FILE = .{ .READ_ATTRIBUTES = true } },
        },
        &attr,
        &io_status_block,
        null,
        .{ .NORMAL = true },
        .VALID_FLAGS,
        .OPEN,
        .{ .IO = .SYNCHRONOUS_NONALERT },
        null,
        0,
    )) {
        .SUCCESS => {
            syscall.finish();
            windows.CloseHandle(handle);
            return;
        },
        .CANCELLED => {
            try syscall.checkCancel();
            continue;
        },
        .OBJECT_NAME_NOT_FOUND => return syscall.fail(error.FileNotFound),
        .OBJECT_PATH_NOT_FOUND => return syscall.fail(error.FileNotFound),
        .OBJECT_NAME_INVALID => |err| return syscall.ntstatusBug(err),
        .INVALID_PARAMETER => |err| return syscall.ntstatusBug(err),
        .ACCESS_DENIED => return syscall.fail(error.AccessDenied),
        .OBJECT_PATH_SYNTAX_BAD => |err| return syscall.ntstatusBug(err),
        else => |rc| return syscall.unexpectedNtstatus(rc),
    };
}

"""
    s = s[:start] + new_fn + s[end:]
    if "NtQueryAttributesFile" in s:
        raise SystemExit("patch-lib: unexpected NtQueryAttributesFile reference remains")
    path.write_text(s)


def patch_libc_installation(path):
    s = path.read_text()
    s = replace_once(
        s,
        """pub fn findNative(gpa: Allocator, io: Io, args: FindNativeOptions) FindError!LibCInstallation {
    var self: LibCInstallation = .{};
""",
        """pub fn findNative(gpa: Allocator, io: Io, args: FindNativeOptions) FindError!LibCInstallation {
    if (std.zig.EnvVar.ZIG_LIBC.get(args.environ_map)) |libc_file| {
        return parse(gpa, io, libc_file, args.target) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            else => error.LibCStdLibHeaderNotFound,
        };
    }

    var self: LibCInstallation = .{};
""",
        "LibCInstallation.findNative",
    )
    path.write_text(s)


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} ZIG_LIB_DIR")
    lib = Path(sys.argv[1])
    patch_ntdll(lib / "std/os/windows/ntdll.zig")
    patch_threaded(lib / "std/Io/Threaded.zig")
    patch_libc_installation(lib / "std/zig/LibCInstallation.zig")


if __name__ == "__main__":
    main()
