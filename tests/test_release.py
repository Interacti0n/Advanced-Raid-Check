"""Offline tests for release validation, ZIP contents and safe uploads."""
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from package_release import ROOT, manifest, package
from publish_release import publish


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "source"
        self.root.mkdir()
        self.output = Path(self.temp.name) / "output"
        self.write("ARC.toc", "## Version: 2.3.4\nCore\\ARC_Core.lua\nUI\\ARC_PlayerCheck.lua\nARC.lua\n")
        self.write("Core/ARC_Core.lua", 'ARC.VERSION = "2.3.4"\n')
        self.write("UI/ARC_PlayerCheck.lua", "-- detail\n")
        self.write("ARC.lua", "-- events\n")
        self.write("README.md", "Current version: **2.3.4**\n")
        self.write("changelog.txt", "v2.3.4 CHANGES\n  - Current change\n  - Another change\n    with a continuation\n\nv2.3.3 CHANGES\n  - Old change\n")
        self.write("LICENSE", "MIT\n")

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def build(self, tag="v2.3.4"):
        return package(self.root, self.output, tag)

    def set_fixture_version(self, version):
        for name in ("ARC.toc", "Core/ARC_Core.lua", "README.md", "changelog.txt"):
            source = (self.root / name).read_text(encoding="utf-8")
            self.write(name, source.replace("2.3.4", version))

    def test_candidate_package_requires_exact_version_and_keeps_older_notes_out(self):
        self.set_fixture_version("2.3.4-rc.1")
        with self.assertRaises(ValueError):
            self.build()
        archive = self.build("v2.3.4-rc.1")
        self.assertEqual(archive.name, "ARC-2.3.4-rc.1.zip")
        notes = (self.output / "release-notes.md").read_text(encoding="utf-8")
        self.assertIn("Current change", notes)
        self.assertNotIn("Old change", notes)

    def test_candidate_suffix_requires_a_positive_integer_without_leading_zeroes(self):
        for suffix in ("-rc.0", "-rc.01", "-rc.1/other", "-rc.", "-rc.1-more"):
            with self.subTest(suffix=suffix), self.assertRaisesRegex(ValueError, "ARC.toc requires"):
                self.write("ARC.toc", f"## Version: 2.3.4{suffix}\nCore\\ARC_Core.lua\nUI\\ARC_PlayerCheck.lua\nARC.lua\n")
                manifest(self.root)

    def test_candidate_assets_are_never_attached_to_a_stable_release(self):
        self.set_fixture_version("2.3.4-rc.1")
        tag = "v2.3.4-rc.1"
        self.build(tag)
        data = {"tag_name": tag, "prerelease": False, "assets": []}
        with patch.dict(os.environ, {"GH_REPO": "owner/repo"}), patch("publish_release.gh") as api:
            api.return_value = json.dumps(data)
            with self.assertRaisesRegex(ValueError, "pre-release"):
                publish(tag, self.output)
            self.assertEqual(api.call_count, 1)
            api.return_value = json.dumps(dict(data, prerelease=True, body="Notes"))
            publish(tag, self.output)
            self.assertEqual(sum(call.args[:2] == ("release", "upload") for call in api.call_args_list), 2)

    def test_install_zip_has_only_manifest_modules_toc_changelog_license(self):
        for name in ("docs/example.md", "tests/test.lua", ".git/config", "secret.lua", "old.zip"):
            self.write(name, "must not ship")
        archive = self.build()
        with zipfile.ZipFile(archive) as opened:
            self.assertEqual(set(opened.namelist()), {
                "ARC/ARC.toc", "ARC/Core/ARC_Core.lua", "ARC/UI/ARC_PlayerCheck.lua",
                "ARC/ARC.lua", "ARC/changelog.txt", "ARC/LICENSE",
            })
            self.assertIsNone(opened.testzip())
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        self.assertEqual(archive.with_suffix(".zip.sha256").read_text(), f"{digest}  ARC-2.3.4.zip\n")
        notes = (self.output / "release-notes.md").read_text(encoding="utf-8")
        self.assertIn("\n- Current change\n- Another change\n  with a continuation\n", notes)
        self.assertNotIn("Old change", notes)
        self.assertIn("restart WoW", notes)

    def test_tag_mismatch_or_injection_fails_without_a_package(self):
        for tag in ("v2.3.5", "2.3.4", "v2.3.4;echo bad", "../2.3.4"):
            with self.assertRaises(ValueError):
                self.build(tag)
        self.assertFalse(self.output.exists())

    def test_core_readme_and_changelog_versions_are_checked(self):
        for file in ("Core/ARC_Core.lua", "README.md", "changelog.txt"):
            original = (self.root / file).read_text()
            self.write(file, original.replace("2.3.4", "2.3.5"))
            with self.assertRaises(ValueError):
                self.build()
            self.write(file, original)

    def test_missing_and_duplicate_or_traversing_modules_fail(self):
        original = (self.root / "ARC.toc").read_text()
        for extra in ("Core\\ARC_Missing.lua", "Core\\ARC_Core.lua", "..\\evil.lua",
                      "Core\\..\\ARC.lua", "Core\\\\ARC_Extra.lua", "Core/ARC_Extra.lua",
                      "docs\\ARC_Secret.lua", "\\Core\\ARC_Extra.lua", "C:\\Core\\ARC_Extra.lua",
                      "Core\\ARC_CORE.lua", "UI\\ARC_PlayerCheck.lua"):
            self.write("ARC.toc", original.replace("ARC.lua\n", extra + "\nARC.lua\n"))
            with self.assertRaises(ValueError):
                self.build()

    def test_same_sources_have_deterministic_bytes_and_normalized_newlines(self):
        first = self.build().read_bytes()
        self.assertEqual(first, self.build().read_bytes())
        for path in self.root.rglob("*"):
            if not path.is_file():
                continue
            path.write_bytes(path.read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
        self.assertEqual(first, self.build().read_bytes())

    def test_current_repo_package_is_minimal(self):
        version, names, _ = manifest(ROOT)
        archive = package(ROOT, self.output, "v" + version)
        self.assertEqual(len(names), 17)  # 14 runtime Lua modules + TOC + changelog + license
        self.assertIn("UI/ARC_SessionChat.lua", names)
        self.assertIn("Core/ARC_Report.lua", names)
        self.assertIn("UI/ARC_SharedReport.lua", names)
        with zipfile.ZipFile(archive) as opened:
            self.assertNotIn("ARC/README.md", opened.namelist())
            self.assertFalse(any("/docs/" in name or "/tests/" in name for name in opened.namelist()))
            self.assertIn("Permission is hereby granted", opened.read("ARC/Core/ARC_Gear.lua").decode("utf-8"))

    def test_locale_directory_is_packaged_only_when_listed_in_toc(self):
        toc = (self.root / "ARC.toc").read_text()
        self.write("ARC.toc", toc.replace("UI\\ARC_PlayerCheck.lua", "Locales\\ARC_Locales_SK.lua\nUI\\ARC_PlayerCheck.lua"))
        self.write("Locales/ARC_Locales_SK.lua", "-- shipped translation\n")
        self.write("Locales/ARC_Unused.lua", "-- unlisted, do not ship\n")
        self.write("ARC_Core.lua", "-- obsolete root file, do not ship\n")
        with zipfile.ZipFile(self.build()) as opened:
            self.assertIn("ARC/Locales/ARC_Locales_SK.lua", opened.namelist())
            self.assertNotIn("ARC/Locales/ARC_Unused.lua", opened.namelist())
            self.assertNotIn("ARC/ARC_Core.lua", opened.namelist())

    def test_symlinked_directory_is_rejected_before_reading_modules(self):
        real_is_symlink = Path.is_symlink
        core_dir = self.root / "Core"
        with patch.object(Path, "is_symlink", lambda path: path == core_dir or real_is_symlink(path)):
            with self.assertRaisesRegex(ValueError, "Unsafe package source"):
                self.build()

    def test_mop_toc_requires_backslashes_but_zip_paths_use_forward_slashes(self):
        original = (self.root / "ARC.toc").read_text()
        with zipfile.ZipFile(self.build()) as opened:
            self.assertEqual(opened.read("ARC/ARC.toc").decode("utf-8"), original)
            self.assertTrue(all("\\" not in name for name in opened.namelist()))
            self.assertIn("ARC/Core/ARC_Core.lua", opened.namelist())
        self.write("ARC.toc", original.replace("\\", "/"))
        with self.assertRaisesRegex(ValueError, "MoP TOC paths must use backslashes"):
            self.build()

    def run_publish(self, release):
        with patch.dict(os.environ, {"GH_REPO": "owner/repo"}), patch("publish_release.gh", return_value=json.dumps(release)) as api:
            publish("v2.3.4", self.output)
            return api.call_args_list

    def test_uploads_both_assets_and_fills_blank_notes(self):
        self.build()
        calls = self.run_publish({"tag_name": "v2.3.4", "draft": False, "assets": [], "body": ""})
        self.assertEqual(sum(call.args[:2] == ("release", "upload") for call in calls), 2)
        self.assertEqual(calls[-1].args[:2], ("release", "edit"))
        self.assertFalse(any("--clobber" in call.args for call in calls))

    def test_rerun_preserves_identical_assets_and_custom_notes(self):
        archive = self.build()
        assets = [{"name": path.name, "digest": "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()}
                  for path in (archive, archive.with_suffix(".zip.sha256"))]
        calls = self.run_publish({"tag_name": "v2.3.4", "assets": assets, "body": "My release notes"})
        self.assertEqual(len(calls), 1)

    def test_draft_wrong_tag_and_conflicting_assets_stop_before_any_write(self):
        self.build()
        for data in ({"tag_name": "v2.3.4", "draft": True}, {"tag_name": "v1.0.0"},
                     {"tag_name": "v2.3.4", "assets": [{"name": "ARC-2.3.4.zip", "digest": "sha256:other"}]}):
            with patch.dict(os.environ, {"GH_REPO": "owner/repo"}), patch("publish_release.gh", return_value=json.dumps(data)) as api:
                with self.assertRaises(ValueError):
                    publish("v2.3.4", self.output)
                self.assertEqual(api.call_count, 1)


if __name__ == "__main__":
    unittest.main()
