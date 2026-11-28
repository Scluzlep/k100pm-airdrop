import hashlib
import os
import subprocess
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
MODULE_DIR = REPO_ROOT / "module"
APP_DIR = REPO_ROOT / "app"


class RepoIntegrityTests(unittest.TestCase):
    def test_no_signing_secrets_committed(self) -> None:
        forbidden = []
        for path in REPO_ROOT.rglob("*"):
            if ".git" in path.parts:
                continue
            if path.is_file() and path.suffix.lower() in {".p12", ".keystore", ".jks"}:
                forbidden.append(path.relative_to(REPO_ROOT).as_posix())
        self.assertEqual(forbidden, [], f"Private signing files must not be tracked: {forbidden}")

    def test_module_checksums_and_lf_line_endings(self) -> None:
        text_suffixes = {".sh", ".prop", ".rule", ".sepolicy", ".sha256", ".md", ".html"}
        for path in MODULE_DIR.rglob("*"):
            if not path.is_file():
                continue
            rel = path.relative_to(MODULE_DIR).as_posix()
            if path.suffix in text_suffixes or rel.startswith("config/"):
                self.assertNotIn(b"\r", path.read_bytes(), f"CR byte found in {rel}")

        chk_lines = (MODULE_DIR / "checksum.sha256").read_text(encoding="utf-8").splitlines()
        self.assertGreaterEqual(len(chk_lines), 13)
        for line in chk_lines:
            if not line.strip():
                continue
            expected, rel = line.split(None, 1)
            target = MODULE_DIR / rel
            self.assertTrue(target.is_file(), f"Missing file in checksum.sha256: {rel}")
            actual = hashlib.sha256(target.read_bytes()).hexdigest()
            self.assertEqual(actual, expected, f"Checksum mismatch: {rel}")

    def test_default_boot_on_demand_configs(self) -> None:
        self.assertEqual((MODULE_DIR / "config" / "coldfw_enabled").read_text(encoding="utf-8").strip(), "1")
        self.assertEqual((MODULE_DIR / "config" / "on_demand").read_text(encoding="utf-8").strip(), "1")
        self.assertEqual((MODULE_DIR / "config" / "boot_mode").read_text(encoding="utf-8").strip(), "daily")
        self.assertEqual((MODULE_DIR / "config" / "force_insmod").read_text(encoding="utf-8").strip(), "0")

    def test_sepolicy_files_identical_and_contain_android17_rules(self) -> None:
        root_rule = (MODULE_DIR / "sepolicy.rule").read_text(encoding="utf-8")
        xos_rule = (MODULE_DIR / "xos" / "xos.sepolicy").read_text(encoding="utf-8")
        self.assertEqual(root_rule, xos_rule)
        for required in (
            "allow platform_app ksu fd use",
            "allow priv_app ksu fd use",
            "allow system_server proc_net file { read write getattr setattr open }",
        ):
            self.assertIn(required, root_rule)

    def test_ota_guard_and_ksud_fallback_present(self) -> None:
        pfd = (MODULE_DIR / "post-fs-data.sh").read_text(encoding="utf-8")
        svc = (MODULE_DIR / "service.sh").read_text(encoding="utf-8")
        ctl = (MODULE_DIR / "ctl.sh").read_text(encoding="utf-8")
        for needle in (
            "79e06b9a85ff3c22e47bcb2ba4e1c8d9a1428332d87cf13550aaec1f4bcd6320",
            "44b40e29a782df2c9b51b227065dc9fbf7f4eacd2f6e6d34f134af1b1daa21ac",
            "66f585cdba85f2dde5fc1bc485be5b98cfb20c476e5bc3b2d3a93d20be40a668",
            "b6304f5585840f93361114066baadd34708e18e7a611a5fbab27f4e29190ba7c",
            "abe3fb73302dd66b870d9bfa7921e4a92f5045ce708538d29509f94e2fef3cb7",
        ):
            self.assertIn(needle, pfd)
            self.assertIn(needle, svc)
        self.assertIn("/data/adb/ksu/bin/ksud", ctl)
        self.assertIn("/data/adb/ksud", ctl)
        self.assertIn("rollback_stock_wifi", ctl)

    def test_mdns_compat_app_metadata_present(self) -> None:
        self.assertEqual(
            (APP_DIR / "assets" / "xposed_init").read_text(encoding="utf-8").strip(),
            "org.songyuan.mdnscompat.MdnsCompatHook",
        )
        manifest = (APP_DIR / "AndroidManifest.xml").read_text(encoding="utf-8")
        arrays = (APP_DIR / "res" / "values" / "arrays.xml").read_text(encoding="utf-8")
        self.assertIn('android:name="xposedscope"', manifest)
        self.assertIn("com.miui.mishare.connectivity", arrays)

    @unittest.skipUnless(os.name == "posix", "POSIX sh -n check runs on Linux/CI")
    def test_shell_scripts_syntax_posix(self) -> None:
        scripts = sorted(str(p) for p in MODULE_DIR.glob("*.sh"))
        self.assertTrue(scripts)
        subprocess.run(["sh", "-n", *scripts], check=True)


if __name__ == "__main__":
    unittest.main()
