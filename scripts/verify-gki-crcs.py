#!/usr/bin/env python3
"""Check exported vmlinux CRCs from the PLC110 kernel source root."""
import re
import sys
from pathlib import Path


def main(symvers):
    frozen = Path("android/abi_gki_aarch64.stg").read_text()
    gki = dict(re.findall(
        r'elf_symbol \{\s+id: \w+\s+name: "([^"]+)"\s+is_defined: true'
        r'\s+symbol_type: \w+\s+crc: (0x[0-9a-fA-F]+)', frozen))
    mtk = set(Path("android/abi_gki_aarch64_mtk").read_text().split())
    actual = {}
    for line in symvers.read_text().splitlines():
        crc, symbol, module, *_ = line.split()
        if module == "vmlinux":
            actual[symbol] = crc

    shared = gki.keys() & actual.keys()
    if not shared & mtk:
        sys.exit("No comparable MTK symbol versions found")
    errors = {key for key in shared if int(actual[key], 16) != int(gki[key], 16)}
    for key in sorted(errors):
        print(f"{key}: expected {gki[key]}, got {actual[key]}", file=sys.stderr)
    print(f"GKI CRC mismatches {len(errors)}/{len(shared)}, "
          f"MTK subset {len(errors & mtk)}/{len(shared & mtk)}")
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))
