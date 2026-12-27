#!/usr/bin/env python3
"""Patch Wine's cmd.exe to remove extra blank lines from interactive prompts.

Wine 12's wmain() prints an unconditional CRLF before the first prompt and
another CRLF after every interactive command. On a real terminal this shows as
a blank line after every command's output:

    C:\\>echo a
    a

    C:\\>

The patches below turn the conditional "print newline when echo_mode is set"
branches into unconditional jumps over the newline writes, leaving the prompt
and command output on consecutive lines like native cmd.exe.

Usage: patch-wine-cmd.py [PATH_TO_CMD_EXE]
"""
from pathlib import Path
import re
import sys

DEFAULT_PATH = "/opt/wine-devel/lib/wine/x86_64-windows/cmd.exe"

# mov echo_mode,%edx; test %edx,%edx; je <loop>; lea "\r\n"; call WCMD_output_asis; jmp
AFTER_COMMAND = re.compile(
    rb"\x8b\x15.{4}\x85\xd2\x74.\x48\x8d\x0d.{4}\xe8.{4}\xeb",
    re.DOTALL,
)

# mov echo_mode,%ecx; test %ecx,%ecx; je <loop>; lea "\r\n"; call WCMD_output_asis; jmp
INITIAL_PROMPT = re.compile(
    rb"\x8b\x0d.{4}\x85\xc9\x0f\x84.{4}\x48\x8d\x0d.{4}\xe8.{4}\xe9",
    re.DOTALL,
)


def find_unique(data, pattern, what):
    matches = list(pattern.finditer(data))
    if len(matches) != 1:
        raise SystemExit(
            f"patch-wine-cmd: expected one match for {what}, found {len(matches)}"
        )
    return matches[0]


def main():
    path = Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_PATH)
    data = bytearray(path.read_bytes())

    after = find_unique(data, AFTER_COMMAND, "post-command newline")
    # 74 (je rel8) -> eb (jmp rel8), keeping the same target (the main loop).
    je_off = after.start() + 8
    if data[je_off] != 0x74:
        raise SystemExit("patch-wine-cmd: unexpected post-command branch opcode")
    data[je_off] = 0xEB

    initial = find_unique(data, INITIAL_PROMPT, "initial prompt newline")
    # Both the /k and non-/k paths branch to the `lea "\r\n"; call ...; jmp loop`
    # block. Replace the block's first instruction with a direct jump to the loop.
    block_off = initial.start() + 14
    if data[block_off:block_off + 3] != b"\x48\x8d\x0d":
        raise SystemExit("patch-wine-cmd: unexpected initial-newline block")
    trailing_jmp = initial.start() + 26
    if data[trailing_jmp] != 0xE9:
        raise SystemExit("patch-wine-cmd: missing trailing jump")
    old_rel = int.from_bytes(data[trailing_jmp + 1:trailing_jmp + 5], "little", signed=True)
    target = trailing_jmp + 5 + old_rel
    new_rel = target - (block_off + 5)
    data[block_off:block_off + 5] = b"\xe9" + new_rel.to_bytes(4, "little", signed=True)

    tmp = path.with_name(path.name + ".tmp")
    tmp.write_bytes(data)
    tmp.chmod(path.stat().st_mode)
    tmp.replace(path)
    print(f"Patched {path}")


if __name__ == "__main__":
    main()
