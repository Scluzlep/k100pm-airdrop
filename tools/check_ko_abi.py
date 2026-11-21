#!/usr/bin/env python3
"""Compare .modinfo, __versions KMI CRCs, struct module layout, and KCFI type IDs between .ko modules."""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import struct
import subprocess
import sys
from pathlib import Path

DEFAULT_NDK_BIN = Path(r"E:\android-ndk-r29\toolchains\llvm\prebuilt\windows-x86_64\bin")


def parse_ko(path: Path) -> dict:
    data = path.read_bytes()
    if data[:4] != b"\x7fELF" or data[4] != 2:
        raise ValueError(f"{path} is not a 64-bit ELF file")

    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    shstr_hdr = e_shoff + e_shstrndx * e_shentsize
    shstr_off, shstr_sz = struct.unpack_from("<QQ", data, shstr_hdr + 24)
    shstr = data[shstr_off : shstr_off + shstr_sz]

    modinfo: list[str] = []
    versions: dict[str, int] = {}
    this_module_size = 0

    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        sh_name, _, _, _, sh_offset, sh_size = struct.unpack_from("<IIQQQQ", data, off)
        end = shstr.find(b"\x00", sh_name)
        name = shstr[sh_name:end].decode("utf-8", "replace")
        sec = data[sh_offset : sh_offset + sh_size]

        if name == ".modinfo":
            modinfo = [
                entry.decode("utf-8", "replace")
                for entry in sec.split(b"\x00")
                if entry and not entry.startswith(b"parm=")
            ]
        elif name == "__versions":
            for pos in range(0, len(sec), 64):
                crc = struct.unpack_from("<Q", sec, pos)[0]
                sym = sec[pos + 8 : pos + 64].split(b"\x00", 1)[0].decode("utf-8", "replace")
                if sym:
                    versions[sym] = crc
        elif name == ".gnu.linkonce.this_module":
            this_module_size = sh_size

    return {
        "path": str(path),
        "size": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "modinfo": modinfo,
        "versions": versions,
        "this_module_size": this_module_size,
    }


def resolve_ndk_bin(explicit: Path | None) -> Path | None:
    cand = explicit or DEFAULT_NDK_BIN
    if cand and (cand / ("llvm-readelf.exe" if os.name == "nt" else "llvm-readelf")).exists():
        return cand
    return None


def inspect_relocs_and_kcfi(ko_path: Path, ndk_bin: Path) -> tuple[dict[str, int], dict[str, int], dict[str, str]]:
    exe_suffix = ".exe" if os.name == "nt" else ""
    readelf = ndk_bin / f"llvm-readelf{exe_suffix}"
    nm = ndk_bin / f"llvm-nm{exe_suffix}"

    rel_out = subprocess.check_output([str(readelf), "-Wr", str(ko_path)], text=True)
    relocs: dict[str, int] = {}
    if ".rela.gnu.linkonce.this_module" in rel_out:
        sec = rel_out.split(".rela.gnu.linkonce.this_module", 1)[1].split("\n\n", 1)[0]
        relocs = {
            name: int(offset, 16)
            for offset, name in re.findall(r"^([0-9a-f]+).*?\b(init_module|cleanup_module)\b", sec, re.M)
        }

    nm_out = subprocess.check_output([str(nm), "--format=posix", str(ko_path)], text=True)
    kcfi_ids: dict[str, int] = {}
    sym_types: dict[str, str] = {}
    for line in nm_out.splitlines():
        parts = line.split()
        if not parts:
            continue
        if parts[0].startswith("__kcfi_typeid_") and len(parts) >= 3:
            kcfi_ids[parts[0].removeprefix("__kcfi_typeid_")] = int(parts[2], 16)
        elif len(parts) >= 2:
            sym_types[parts[0]] = parts[1]
    return relocs, kcfi_ids, sym_types


def main() -> int:
    parser = argparse.ArgumentParser(description="Inspect and compare KMI CRCs, struct module layout, and KCFI IDs.")
    parser.add_argument("stock_ko", type=Path, help="Path to stock qca_cld3_peach_v2.ko")
    parser.add_argument("target_ko", type=Path, help="Path to target/type9 .ko")
    parser.add_argument("--ndk-bin", type=Path, default=None, help="Optional LLVM/NDK bin directory for KCFI/reloc checks")
    args = parser.parse_args()

    stock = parse_ko(args.stock_ko)
    target = parse_ko(args.target_ko)

    for label, info in (("STOCK", stock), ("TARGET", target)):
        print(f"=== {label}: {info['path']} ===")
        print(f"  size={info['size']} sha256={info['sha256']} this_module=0x{info['this_module_size']:x}")
        for m in info["modinfo"]:
            if m.startswith(("name=", "vermagic=", "depends=", "license=", "scmversion=")):
                print(f"  {m}")

    s_ver = stock["versions"]
    t_ver = target["versions"]
    common = sorted(set(s_ver) & set(t_ver))
    mismatches = [(sym, s_ver[sym], t_ver[sym]) for sym in common if s_ver[sym] != t_ver[sym]]
    only_target = sorted(set(t_ver) - set(s_ver))

    print("\n=== KMI __versions comparison ===")
    print(f"  stock_syms={len(s_ver)} target_syms={len(t_ver)} common={len(common)}")
    print(f"  crc_mismatches={len(mismatches)} only_in_target={len(only_target)}")
    for sym, c1, c2 in mismatches:
        print(f"  MISMATCH {sym}: stock=0x{c1:08x} target=0x{c2:08x}")
    if only_target:
        print("  only_in_target:", ", ".join(only_target))

    layout_fail = stock["this_module_size"] != target["this_module_size"]
    external_kcfi_fail = False

    ndk_bin = resolve_ndk_bin(args.ndk_bin)
    if ndk_bin:
        s_rel, s_kcfi, _ = inspect_relocs_and_kcfi(args.stock_ko, ndk_bin)
        t_rel, t_kcfi, t_types = inspect_relocs_and_kcfi(args.target_ko, ndk_bin)
        if s_rel != t_rel:
            layout_fail = True
        shared_kcfi = sorted(s_kcfi.keys() & t_kcfi.keys())
        kcfi_diff = [(n, s_kcfi[n], t_kcfi[n], t_types.get(n, "?")) for n in shared_kcfi if s_kcfi[n] != t_kcfi[n]]
        print("\n=== struct module & KCFI comparison ===")
        print(f"  stock_relocs={ {k: hex(v) for k, v in s_rel.items()} } target_relocs={ {k: hex(v) for k, v in t_rel.items()} } match={s_rel == t_rel}")
        print(f"  shared_kcfi={len(shared_kcfi)} mismatches={len(kcfi_diff)}")
        for name, c1, c2, sym_t in kcfi_diff:
            scope = "INTERNAL" if sym_t in ("T", "t", "W", "w") else "EXTERNAL"
            if scope == "EXTERNAL":
                external_kcfi_fail = True
            print(f"  KCFI_DIFF [{scope} sym={sym_t}] {name}: stock=0x{c1:08x} target=0x{c2:08x}")

    return 1 if (mismatches or layout_fail or external_kcfi_fail) else 0


if __name__ == "__main__":
    sys.exit(main())
