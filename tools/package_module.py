#!/usr/bin/env python3
"""Verify module integrity and build deterministic KernelSU flashable ZIP."""

from __future__ import annotations

import argparse
import hashlib
import os
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODULE_DIR = ROOT / "module"

TEXT_SUFFIXES = (".sh", ".prop", ".rule", ".sepolicy", ".sha256", ".md", ".html")


def verify_module_tree(module_dir: Path) -> None:
    if not module_dir.is_dir():
        raise FileNotFoundError(f"Module directory missing: {module_dir}")

    # 1. Enforce LF-only line endings on all scripts, policies, configs, and metadata.
    for path in sorted(module_dir.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(module_dir).as_posix()
        if path.suffix in TEXT_SUFFIXES or rel.startswith("config/"):
            raw = path.read_bytes()
            if b"\r" in raw:
                raise ValueError(f"CRLF (\\r) detected in {rel}; Android shell/config files must use LF")

    # 2. Verify module/checksum.sha256 entries match disk bytes.
    chk_path = module_dir / "checksum.sha256"
    if not chk_path.is_file():
        raise FileNotFoundError(f"Missing {chk_path}")
    for line in chk_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        expected, rel = line.split(None, 1)
        target = module_dir / rel
        if not target.is_file():
            raise FileNotFoundError(f"Missing checksum target: {rel}")
        actual = hashlib.sha256(target.read_bytes()).hexdigest()
        if actual != expected:
            raise ValueError(f"SHA256 mismatch for {rel}: expected={expected} actual={actual}")


def build_zip(module_dir: Path, out_zip: Path) -> None:
    out_zip.parent.mkdir(parents=True, exist_ok=True)
    fixed_time = (2026, 11, 21, 0, 0, 0)
    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for path in sorted(module_dir.rglob("*"), key=lambda p: p.relative_to(module_dir).as_posix()):
            if not path.is_file():
                continue
            arc = path.relative_to(module_dir).as_posix()
            zi = zipfile.ZipInfo(arc, date_time=fixed_time)
            zi.compress_type = zipfile.ZIP_DEFLATED
            is_exec = arc.endswith(".sh") or arc == "xos/DomesticXOsComm"
            zi.external_attr = (0o100755 if is_exec else 0o100644) << 16
            zf.writestr(zi, path.read_bytes())

    with zipfile.ZipFile(out_zip, "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            raise ValueError(f"ZIP CRC error at {bad}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Package KernelSU AirDrop module ZIP.")
    parser.add_argument("--verify-only", action="store_true", help="Only verify LF endings and checksum.sha256")
    parser.add_argument(
        "--out",
        type=Path,
        default=ROOT / "dist" / "HyperOS_AirDrop_songyuan_PT.zip",
        help="Output ZIP path",
    )
    args = parser.parse_args()

    verify_module_tree(MODULE_DIR)
    print(f"Verified module tree OK: {MODULE_DIR}")
    if args.verify_only:
        return 0

    build_zip(MODULE_DIR, args.out)
    sha = hashlib.sha256(args.out.read_bytes()).hexdigest()
    print(f"Packaged: {args.out} ({args.out.stat().st_size} bytes, sha256={sha})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
