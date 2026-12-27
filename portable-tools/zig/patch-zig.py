#!/usr/bin/env python3
"""Patch Zig's PE import table to route three ntdll imports through zighk.dll."""
import struct
import sys

PATCHES = ["NtLockFile", "NtUnlockFile", "NtQueryAttributesFile"]
HOOK_DLL = "zighk.dll"

def align(v, a):
    return (v + a - 1) & ~(a - 1)

def patch(src, dst):
    data = bytearray(open(src, "rb").read())
    pe = struct.unpack_from("<I", data, 0x3c)[0]
    if data[pe:pe+4] != b"PE\0\0":
        raise SystemExit("not a PE file")
    nsec = struct.unpack_from("<H", data, pe + 6)[0]
    optsz = struct.unpack_from("<H", data, pe + 20)[0]
    opt = pe + 24
    if struct.unpack_from("<H", data, opt)[0] != 0x20b:
        raise SystemExit("expected PE32+")
    sec_align = struct.unpack_from("<I", data, opt + 32)[0]
    file_align = struct.unpack_from("<I", data, opt + 36)[0]
    size_headers = struct.unpack_from("<I", data, opt + 60)[0]
    sec_table = opt + optsz
    sections = []
    for i in range(nsec):
        off = sec_table + i * 40
        name = data[off:off+8].rstrip(b"\0").decode(errors="replace")
        vsize, va, rsize, roff = struct.unpack_from("<IIII", data, off + 8)
        chars = struct.unpack_from("<I", data, off + 36)[0]
        sections.append((name, vsize, va, rsize, roff, chars))
    def rva_to_off(rva):
        for _, vsize, va, rsize, roff, _ in sections:
            if va <= rva < va + max(vsize, rsize):
                return roff + (rva - va)
        raise SystemExit(f"RVA {rva:#x} outside sections")

    imp_dir_off = opt + 112 + 8
    imp_rva, _ = struct.unpack_from("<II", data, imp_dir_off)
    if not imp_rva:
        raise SystemExit("no import directory")
    off = rva_to_off(imp_rva)
    descs = []
    iat_entries = {}
    while True:
        vals = struct.unpack_from("<IIIII", data, off)
        if not vals[3]:
            break
        descs.append(bytes(data[off:off+20]))
        dll_name_off = rva_to_off(vals[3])
        dll = data[dll_name_off:data.index(b"\0", dll_name_off)].decode()
        if dll.lower() == "ntdll.dll":
            t = rva_to_off(vals[0] or vals[4])
            idx = 0
            while True:
                val = struct.unpack_from("<Q", data, t + idx * 8)[0]
                if not val:
                    break
                if not (val & (1 << 63)):
                    ho = rva_to_off(val)
                    fn = data[ho + 2:data.index(b"\0", ho + 2)].decode()
                    if fn in PATCHES:
                        iat_entries[fn] = vals[4] + idx * 8
                idx += 1
        off += 20
    if set(iat_entries) != set(PATCHES):
        raise SystemExit(f"missing ntdll imports: {sorted(set(PATCHES) - set(iat_entries))}")

    # Locate each import thunk (`jmp qword ptr [rip+disp]`) targeting its IAT slot.
    thunks = {}
    for fn, iat_rva in iat_entries.items():
        found = None
        for _, vsize, va, rsize, roff, chars in sections:
            if not (chars & 0x20000000):
                continue
            pos = roff
            end = roff + rsize - 6
            while True:
                pos = data.find(b"\xff\x25", pos, end + 6)
                if pos < 0:
                    break
                rel = struct.unpack_from("<i", data, pos + 2)[0]
                next_rva = (pos - roff + va) + 6
                if next_rva + rel == iat_rva:
                    found = pos - roff + va
                    break
                pos += 1
            if found is not None:
                break
        if found is None:
            raise SystemExit(f"thunk for {fn} not found")
        thunks[fn] = found

    last = sections[-1]
    new_va = align(last[2] + max(last[1], last[3]), sec_align)
    content = bytearray()
    # We need to fix up RVAs after laying out; build with helper that returns offset.
    def reserve(n):
        off = len(content)
        content.extend(b"\0" * n)
        return new_va + off

    descs_rva = reserve((len(descs) + 2) * 20)
    ilt_rva = reserve((len(PATCHES) + 1) * 8)
    iat_rva = reserve((len(PATCHES) + 1) * 8)
    func_rvas = []
    for fn in PATCHES:
        rva = reserve(len(fn) + 3)
        struct.pack_into("<H", content, rva - new_va, 0)
        content[rva - new_va + 2:rva - new_va + 2 + len(fn)] = fn.encode()
        func_rvas.append(rva)
    dll_rva = reserve(len(HOOK_DLL) + 1)
    content[dll_rva - new_va:dll_rva - new_va + len(HOOK_DLL)] = HOOK_DLL.encode()

    # Copied existing descriptors + new one + null terminator.
    for i, desc in enumerate(descs):
        content[i*20:(i+1)*20] = desc
    new_desc_off = len(descs) * 20
    struct.pack_into("<IIIII", content, new_desc_off, ilt_rva, 0, 0, dll_rva, iat_rva)

    for i, (fn, frva) in enumerate(zip(PATCHES, func_rvas)):
        struct.pack_into("<Q", content, ilt_rva - new_va + i * 8, frva)
        struct.pack_into("<Q", content, iat_rva - new_va + i * 8, frva)

    new_raw = align(len(data), file_align)
    if new_raw > len(data):
        data.extend(b"\0" * (new_raw - len(data)))
    new_roff = len(data)
    data.extend(content)
    new_rsize = align(len(content), file_align)
    data.extend(b"\0" * (new_rsize - len(content)))

    sh_off = sec_table + nsec * 40
    if sh_off + 40 > size_headers:
        raise SystemExit("no room for section header")
    data[sh_off:sh_off+8] = b".zighk\0\0"
    struct.pack_into("<IIIIIIHHI", data, sh_off + 8,
                     len(content), new_va, new_rsize, new_roff,
                     0, 0, 0, 0, 0xC0000040)  # read | write (IAT)
    struct.pack_into("<H", data, pe + 6, nsec + 1)
    struct.pack_into("<I", data, opt + 56, align(new_va + len(content), sec_align))
    struct.pack_into("<II", data, imp_dir_off, descs_rva, (len(descs) + 1) * 20)

    # Redirect each import thunk to its new IAT slot.
    for i, fn in enumerate(PATCHES):
        trva = thunks[fn]
        toff = rva_to_off(trva)
        assert data[toff:toff+2] == b"\xff\x25"
        slot = iat_rva + i * 8
        struct.pack_into("<i", data, toff + 2, slot - (trva + 6))

    open(dst, "wb").write(data)
    print(f"patched {dst}: " + ", ".join(f"{fn}@{thunks[fn]:#x}" for fn in PATCHES))

if __name__ == "__main__":
    patch(sys.argv[1], sys.argv[2])
