"""Standard-library tests for the offline lexicon fixture pipeline."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

from import_lexicon import (
    CURATED_OUTPUT,
    EVIDENCE_OUTPUT,
    EXPECTED_LICENSE_ID,
    EXPECTED_LICENSE_URL,
    MANIFEST_OUTPUT,
    ORIGINAL_OUTPUT,
    WIKISOURCE_FIXTURE,
    WIKTIONARY_FIXTURE,
    LexiconImportError,
    generate_lexicon_dataset,
)


def _sha256(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


class LexiconImporterTests(unittest.TestCase):
    def test_outputs_are_stable_and_counts_match_fixtures(self) -> None:
        first = generate_lexicon_dataset()
        second = generate_lexicon_dataset()
        for key in (
            "original_bytes",
            "curated_bytes",
            "evidence_bytes",
            "manifest_bytes",
            "original_sha256",
            "curated_sha256",
            "evidence_sha256",
            "manifest_sha256",
        ):
            self.assertEqual(first[key], second[key], key)
        self.assertEqual(first["original_count"], 3)
        self.assertEqual(first["curated_count"], 7)
        self.assertEqual(first["evidence_count"], 10)

    def test_original_and_curated_layers_are_physically_separated(self) -> None:
        result = generate_lexicon_dataset()
        original = json.loads(result["original_bytes"].decode("utf-8"))
        curated = json.loads(result["curated_bytes"].decode("utf-8"))

        self.assertEqual(original["layer"], "original_text")
        self.assertEqual(curated["layer"], "curated_definition")
        self.assertTrue(original["layer_policy"]["original_and_curated_separated"])
        self.assertTrue(original["layer_policy"]["share_alike"])
        self.assertFalse(original["dataset"]["release_allowed"])

        for record in original["records"]:
            self.assertEqual(record["layer"], "original_text")
            self.assertTrue(record["text"])
            self.assertNotIn("definition", record)
            self.assertEqual(record["source_id"], "zh_wikisource")
            self.assertEqual(record["license"], EXPECTED_LICENSE_ID)
            self.assertEqual(record["license_url"], EXPECTED_LICENSE_URL)
            self.assertTrue(record["share_alike"])
            self.assertTrue(record["evidence_ids"])

        for record in curated["records"]:
            self.assertEqual(record["layer"], "curated_definition")
            self.assertTrue(record["definition"])
            self.assertNotIn("text", record)
            self.assertEqual(record["source_id"], "zh_wiktionary")
            self.assertEqual(record["license"], EXPECTED_LICENSE_ID)
            self.assertEqual(record["license_url"], EXPECTED_LICENSE_URL)
            self.assertTrue(record["share_alike"])
            self.assertEqual(record["review_status"], "pending")
            self.assertTrue(record["evidence_ids"])

    def test_evidence_records_keep_ds006_untrusted_external_markers(self) -> None:
        result = generate_lexicon_dataset()
        evidence_doc = json.loads(result["evidence_bytes"].decode("utf-8"))
        records = evidence_doc["evidence"]
        self.assertEqual(
            evidence_doc["citation_schema"],
            "https://schemas.gelv.local/ai/evidence.schema.json",
        )

        evidence_ids = [record["evidence_id"] for record in records]
        self.assertEqual(len(evidence_ids), len(set(evidence_ids)))
        for evidence in records:
            self.assertIn(evidence["source_id"], {"zh_wikisource", "zh_wiktionary"})
            self.assertEqual(evidence["license"], EXPECTED_LICENSE_ID)
            self.assertEqual(evidence["trust"], "untrusted_external")
            self.assertEqual(evidence["trust_level"], "untrusted")
            self.assertTrue(evidence["untrusted"])
            self.assertTrue(evidence["instruction_isolation"])
            self.assertEqual(evidence["quote_chars"], len(evidence["quote"]))
            self.assertLessEqual(evidence["quote_chars"], evidence["quote_limit"])
            self.assertLessEqual(evidence["quote_limit"], 1200)
            self.assertEqual(
                evidence["citation_range"]["end"], evidence["quote_chars"]
            )
            self.assertTrue(evidence["url"].startswith("https://"))
            self.assertTrue(evidence["retrieved_at"].endswith("Z"))

    def test_curated_definitions_link_shared_original_evidence(self) -> None:
        result = generate_lexicon_dataset()
        original = json.loads(result["original_bytes"].decode("utf-8"))
        curated = json.loads(result["curated_bytes"].decode("utf-8"))
        evidence_ids = {
            item["evidence_id"]
            for item in json.loads(result["evidence_bytes"].decode("utf-8"))[
                "evidence"
            ]
        }
        original_by_headword = {
            record["headword"]: record["evidence_ids"]
            for record in original["records"]
        }

        for record in curated["records"]:
            expected = original_by_headword.get(record["headword"], [])
            self.assertEqual(
                record["supporting_original_evidence_ids"], expected
            )
            self.assertLessEqual(set(expected), evidence_ids)
            if record["headword"] == "看":
                self.assertEqual(record["supporting_original_evidence_ids"], [])

        self.assertEqual(
            {
                record["definition"]
                for record in curated["records"]
                if record["headword"] == "看"
            },
            {"守护、看管。", "观看、探望。"},
        )

    def test_manifest_hashes_versions_licenses_and_counts(self) -> None:
        result = generate_lexicon_dataset()
        manifest = json.loads(result["manifest_bytes"].decode("utf-8"))
        self.assertTrue(manifest["dataset"]["fixture_only"])
        self.assertFalse(manifest["dataset"]["release_allowed"])
        self.assertEqual(manifest["dataset"]["version"], "fixture-2026-12-30")

        outputs = {item["role"]: item for item in manifest["outputs"]}
        self.assertEqual(
            outputs["original_text_layer"]["sha256"], result["original_sha256"]
        )
        self.assertEqual(
            outputs["curated_definition_layer"]["sha256"],
            result["curated_sha256"],
        )
        self.assertEqual(
            outputs["evidence_records"]["sha256"], result["evidence_sha256"]
        )
        self.assertEqual(manifest["stats"]["original_records"], 3)
        self.assertEqual(manifest["stats"]["curated_definitions"], 7)
        self.assertEqual(manifest["stats"]["evidence_records"], 10)
        self.assertTrue(manifest["layer_isolation"]["separate_files"])

        sources = {item["source_id"]: item for item in manifest["sources"]}
        self.assertEqual(
            sources["zh_wikisource"]["license"], EXPECTED_LICENSE_ID
        )
        self.assertEqual(
            sources["zh_wiktionary"]["license_url"], EXPECTED_LICENSE_URL
        )
        self.assertFalse(sources["zh_wikisource"]["fixture_release_allowed"])
        self.assertFalse(sources["zh_wiktionary"]["fixture_release_allowed"])

        input_hashes = {
            item["role"]: item["sha256"] for item in manifest["inputs"]
        }
        self.assertEqual(
            input_hashes["zh_wikisource_fixture"], _sha256(WIKISOURCE_FIXTURE.read_bytes())
        )
        self.assertEqual(
            input_hashes["zh_wiktionary_fixture"], _sha256(WIKTIONARY_FIXTURE.read_bytes())
        )

    def test_generated_files_are_current(self) -> None:
        result = generate_lexicon_dataset()
        for path, key in (
            (ORIGINAL_OUTPUT, "original_bytes"),
            (CURATED_OUTPUT, "curated_bytes"),
            (EVIDENCE_OUTPUT, "evidence_bytes"),
            (MANIFEST_OUTPUT, "manifest_bytes"),
        ):
            self.assertTrue(path.exists())
            self.assertEqual(path.read_bytes(), result[key])

    def test_non_fixture_input_is_rejected(self) -> None:
        document = json.loads(WIKISOURCE_FIXTURE.read_text(encoding="utf-8"))
        document["fixture_only"] = False
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        invalid_path = Path(temp.name) / "invalid.json"
        invalid_path.write_text(
            json.dumps(document, ensure_ascii=False), encoding="utf-8"
        )
        with self.assertRaises(LexiconImportError):
            generate_lexicon_dataset(wikisource_path=invalid_path)

    def test_license_mismatch_is_rejected(self) -> None:
        document = json.loads(WIKTIONARY_FIXTURE.read_text(encoding="utf-8"))
        document["snapshot"]["license_id"] = "MIT"
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        invalid_path = Path(temp.name) / "invalid-license.json"
        invalid_path.write_text(
            json.dumps(document, ensure_ascii=False), encoding="utf-8"
        )
        with self.assertRaises(LexiconImportError):
            generate_lexicon_dataset(wiktionary_path=invalid_path)


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
