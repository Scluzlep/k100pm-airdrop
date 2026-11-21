#!/usr/bin/env python3
"""Build SongyuanMdnsCompat APK (unsigned for CI/SigHelper or local debug-signed)."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def find_sdk() -> Path:
    candidates = [
        os.environ.get("ANDROID_HOME"),
        os.environ.get("ANDROID_SDK_ROOT"),
        r"D:\Androidsdk" if os.name == "nt" else None,
        "/usr/local/lib/android/sdk",
    ]
    for raw in candidates:
        if raw and Path(raw).is_dir():
            return Path(raw)
    raise RuntimeError("Android SDK not found. Set ANDROID_HOME or ANDROID_SDK_ROOT.")


def _ver_key(name: str) -> tuple[int, ...]:
    nums = [int(x) for x in re.findall(r"\d+", name)]
    return tuple(nums) if nums else (0,)


def pick_android_jar(sdk: Path) -> Path:
    platforms = sorted(
        (p for p in (sdk / "platforms").glob("android-*") if (p / "android.jar").is_file()),
        key=lambda p: _ver_key(p.name),
    )
    if not platforms:
        raise RuntimeError(f"No android.jar found under {sdk / 'platforms'}")
    return platforms[-1] / "android.jar"


def pick_build_tools(sdk: Path) -> Path:
    dirs = sorted(
        (p for p in (sdk / "build-tools").iterdir() if p.is_dir()),
        key=lambda p: _ver_key(p.name),
    )
    if not dirs:
        raise RuntimeError(f"No build-tools found under {sdk / 'build-tools'}")
    return dirs[-1]


def tool_path(directory: Path | None, base: str) -> str:
    suffixes = (".exe", ".bat", "") if os.name == "nt" else ("",)
    if directory is not None:
        for ext in suffixes:
            cand = directory / f"{base}{ext}"
            if cand.is_file():
                return str(cand)
    found = shutil.which(base)
    if found:
        return found
    raise RuntimeError(f"Required tool not found: {base}")


def java_bin_dir() -> Path | None:
    jh = os.environ.get("JAVA_HOME")
    if jh and (Path(jh) / "bin").is_dir():
        return Path(jh) / "bin"
    if os.name == "nt":
        win_jdk = Path(r"C:\Program Files\Java\jdk-21.0.6\bin")
        if win_jdk.is_dir():
            return win_jdk
    return None


def run(cmd: list[str | Path]) -> None:
    subprocess.run([str(c) for c in cmd], check=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Compile SongyuanMdnsCompat APK.")
    parser.add_argument("--unsigned-only", action="store_true", help="Emit zipaligned unsigned APK only (for CI signing)")
    parser.add_argument("--out", type=Path, default=None, help="Output APK path")
    args = parser.parse_args()

    sdk = find_sdk()
    android_jar = pick_android_jar(sdk)
    build_tools = pick_build_tools(sdk)
    jbin = java_bin_dir()

    aapt2 = tool_path(build_tools, "aapt2")
    d8 = tool_path(build_tools, "d8")
    zipalign = tool_path(build_tools, "zipalign")
    apksigner = tool_path(build_tools, "apksigner")
    javac = tool_path(jbin, "javac")
    keytool = tool_path(jbin, "keytool")

    build_dir = ROOT / "build"
    if build_dir.exists():
        shutil.rmtree(build_dir)
    (build_dir / "stub_classes").mkdir(parents=True)
    (build_dir / "classes").mkdir(parents=True)
    (build_dir / "dex").mkdir(parents=True)

    res_zip = build_dir / "res.zip"
    unaligned = build_dir / "unaligned.apk"
    aligned = build_dir / "aligned.apk"

    run([aapt2, "compile", "--dir", ROOT / "res", "-o", res_zip])
    run([
        aapt2, "link",
        "-o", unaligned,
        "-I", android_jar,
        "--manifest", ROOT / "AndroidManifest.xml",
        "-A", ROOT / "assets",
        "-R", res_zip,
        "--auto-add-overlay",
    ])

    stub_files = sorted((ROOT / "stubs").rglob("*.java"))
    run([javac, "-source", "11", "-target", "11", "-d", build_dir / "stub_classes", *stub_files])

    src_files = sorted((ROOT / "src").rglob("*.java"))
    cp = f"{android_jar}{os.pathsep}{build_dir / 'stub_classes'}"
    run([javac, "-source", "11", "-target", "11", "-classpath", cp, "-d", build_dir / "classes", *src_files])

    class_files = sorted((build_dir / "classes").rglob("*.class"))
    run([d8, "--min-api", "28", "--lib", android_jar, "--output", build_dir / "dex", *class_files])

    with zipfile.ZipFile(unaligned, "a", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.write(build_dir / "dex" / "classes.dex", "classes.dex")

    run([zipalign, "-p", "-f", "4", unaligned, aligned])

    out_apk = args.out or (build_dir / ("SongyuanMdnsCompat-unsigned.apk" if args.unsigned_only else "SongyuanMdnsCompat-debug.apk"))
    out_apk.parent.mkdir(parents=True, exist_ok=True)

    if args.unsigned_only:
        shutil.copy2(aligned, out_apk)
        print(f"Built unsigned APK: {out_apk} ({out_apk.stat().st_size} bytes)")
        return 0

    keystore = build_dir / "debug.keystore"
    if not keystore.exists():
        run([
            keytool, "-genkeypair",
            "-keystore", keystore,
            "-storepass", "android",
            "-alias", "androiddebugkey",
            "-keypass", "android",
            "-keyalg", "RSA",
            "-keysize", "2048",
            "-validity", "10000",
            "-dname", "CN=Songyuan MdnsCompat,O=Local,C=CN",
        ])

    run([
        apksigner, "sign",
        "--ks", keystore,
        "--ks-pass", "pass:android",
        "--key-pass", "pass:android",
        "--out", out_apk,
        aligned,
    ])
    run([apksigner, "verify", "--verbose", out_apk])
    print(f"Built debug-signed APK: {out_apk} ({out_apk.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
