"""Standard-library tests for release building and validation gates."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

from build_release import (
    ALLOWED_PROVENANCE,
    DEFAULT_OUTPUT,
    build_release,
    check_release,
    write_release,
)
from build_real_candidate import (
    DEFAULT_OUT as REAL_CANDIDATE_OUTPUT,
    build_real_candidate,
    check_candidate,
    write_candidate,
)
from validate_release import validate_release


class ReleasePackageTests(unittest.TestCase):
    def _write_temp_release(self) -> tuple[dict, Path]:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        output = Path(temp.name) / "poetry-core"
        result = build_release()
        write_release(result, output)
        return result, output

    def test_build_is_byte_stable_and_manifest_is_contract_clean(self) -> None:
        first = build_release()
        second = build_release()
        self.assertEqual(first["files"], second["files"])
        self.assertEqual(first["package_checksum"], second["package_checksum"])

        manifest = first["manifest"]
        required = {
            "schema_version",
            "dataset_id",
            "name",
            "version",
            "release_channel",
            "created_at",
            "contract_version",
            "components",
            "checksum",
            "sources",
        }
        self.assertTrue(required.issubset(manifest))
        self.assertNotIn("release_status", manifest)
        self.assertNotIn("provenance", manifest)
        self.assertEqual(manifest["dataset_id"], "poetry-core")
        self.assertEqual(manifest["version"], "release-candidate-2026-12-30")
        self.assertEqual(manifest["release_channel"], "beta")
        self.assertEqual(len(manifest["components"]), 9)
        self.assertTrue(manifest["checksum"].startswith("sha256:"))
        self.assertFalse(any("provenance" in item for item in manifest["components"]))

        release_metadata = first["release_manifest"]
        signoff_exists = (Path(__file__).resolve().parents[2] / "data" / "release" / "SIGNOFF.json").exists()
        expected_status = "published" if signoff_exists else "candidate"
        self.assertEqual(release_metadata["release_status"], expected_status)
        self.assertEqual(release_metadata["signed_by_human"], signoff_exists)
        self.assertEqual(len(release_metadata["components"]), 9)
        for item in release_metadata["components"]:
            self.assertIn(item["provenance"], ALLOWED_PROVENANCE)
            self.assertEqual(item["release_status"], "candidate")
            component_path = item["path"]
            actual = "sha256:" + hashlib.sha256(
                first["files"][component_path]
            ).hexdigest()
            self.assertEqual(actual, item["checksum"])

    def test_candidate_passes_with_warnings_and_strict_fails(self) -> None:
        _, output = self._write_temp_release()
        candidate = validate_release(output, strict=False)
        self.assertTrue(candidate["ok"], candidate["errors"])
        self.assertEqual(candidate["errors"], [])
        strict = validate_release(output, strict=True)
        signoff_exists = (Path(__file__).resolve().parents[2] / "data" / "release" / "SIGNOFF.json").exists()
        if signoff_exists:
            self.assertTrue(strict["ok"], strict["errors"])
            self.assertEqual(strict["errors"], [])
            return
        self.assertTrue(
            any("pending_human_review" in warning for warning in candidate["warnings"])
        )
        self.assertTrue(
            any("未人工签字" in warning for warning in candidate["warnings"])
        )

        self.assertFalse(strict["ok"])
        self.assertTrue(
            any("未人工签字" in error for error in strict["errors"]), strict["errors"]
        )
        self.assertTrue(
            any("decision=pending_human_review" in error for error in strict["errors"])
        )
        self.assertTrue(
            any("release_status 仍为 candidate" in error for error in strict["errors"])
        )
        self.assertEqual(len(strict["errors"]), len(set(strict["errors"])))

    def test_committed_release_package_matches_rebuild(self) -> None:
        result = build_release()
        self.assertEqual(check_release(result, DEFAULT_OUTPUT), [])
        validation = validate_release(DEFAULT_OUTPUT, strict=False)
        self.assertTrue(validation["ok"], validation["errors"])

    def test_tampered_component_is_rejected_by_checksum(self) -> None:
        _, output = self._write_temp_release()
        component = output / "components" / "rhyme_ping_shui_106.json"
        component.write_bytes(component.read_bytes() + b" ")
        result = validate_release(output, strict=False)
        self.assertFalse(result["ok"])
        self.assertTrue(
            any("组件 checksum 不匹配" in error for error in result["errors"]),
            result["errors"],
        )

    def test_missing_required_manifest_field_is_rejected(self) -> None:
        _, output = self._write_temp_release()
        manifest_path = output / "manifest.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        del manifest["dataset_id"]
        manifest_path.write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
        result = validate_release(output, strict=False)
        self.assertFalse(result["ok"])
        self.assertTrue(
            any("缺少字段 dataset_id" in error for error in result["errors"]),
            result["errors"],
        )

    def test_unknown_source_is_rejected(self) -> None:
        _, output = self._write_temp_release()
        manifest_path = output / "manifest.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["components"][0]["source_ids"] = ["unknown_source"]
        manifest_path.write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
        result = validate_release(output, strict=False)
        self.assertFalse(result["ok"])
        self.assertTrue(
            any("未知来源: unknown_source" in error for error in result["errors"]),
            result["errors"],
        )

    def test_blocked_source_is_rejected(self) -> None:
        _, output = self._write_temp_release()
        manifest_path = output / "manifest.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["components"][0]["source_ids"] = ["shici_yunwei"]
        manifest_path.write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
        result = validate_release(output, strict=False)
        self.assertFalse(result["ok"])
        self.assertTrue(
            any(
                "禁止来源: shici_yunwei" in error
                for error in result["errors"]
            ),
            result["errors"],
        )

    def test_real_candidate_contains_only_approved_real_sources(self) -> None:
        result = build_real_candidate()
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        output = Path(temp.name) / "real-candidate"
        write_candidate(result, output)
        validation = validate_release(output, strict=False)
        self.assertTrue(validation["ok"], validation["errors"])
        if not (Path(__file__).resolve().parents[2] / "data" / "release" / "SIGNOFF.json").exists():
            self.assertIn(
                "未人工签字", " ".join(validation["warnings"])
            )
        else:
            self.assertTrue(validate_release(output, strict=True)["ok"])
        used_sources = {
            source_id
            for component in result["manifest"]["components"]
            for source_id in component["source_ids"]
        }
        self.assertEqual(
            used_sources,
            {
                "shici_puppylab",
                "chinese_poetry_analyzer",
                "allusion_resource_database",
                "yiyi_dictionary",
            },
        )
        self.assertNotIn("shici_yunwei", used_sources)
        self.assertNotIn("iris2hu_ancient_chinese_sense_annotation", used_sources)
        self.assertNotIn("chinese_classics", used_sources)
        for component in result["release_manifest"]["components"]:
            self.assertEqual(component["provenance"], "licensed_real_subset")

        self.assertEqual(check_candidate(result, REAL_CANDIDATE_OUTPUT), [])
        committed_validation = validate_release(
            REAL_CANDIDATE_OUTPUT, strict=False
        )
        self.assertTrue(committed_validation["ok"], committed_validation["errors"])


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
