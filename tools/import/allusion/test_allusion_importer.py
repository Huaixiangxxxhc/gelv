"""Standard-library tests for the gated allusion/tongjiazi pipeline."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

from gate import evaluate_registry
from import_allusion import (
    ALLUSION_INPUT,
    ALLUSION_OUTPUT,
    EVIDENCE_OUTPUT,
    GATE_OUTPUT,
    MANIFEST_OUTPUT,
    TONGJIAZI_INPUT,
    TONGJIAZI_OUTPUT,
    AllusionImportError,
    generate_dataset,
)


class AllusionImporterTests(unittest.TestCase):
    def test_source_gate_denies_forbidden_and_allows_candidates(self) -> None:
        report = evaluate_registry()
        candidates = {
            item["source_id"]: item for item in report["candidate_decisions"]
        }
        allusion = candidates["allusion_resource_database"]
        self.assertEqual(allusion["decision"], "allowed_with_conditions")
        self.assertTrue(allusion["allowed_for_fixture"])
        self.assertTrue(allusion["allowed_for_release"])
        self.assertFalse(allusion["reasons"])
        self.assertIn(
            "allusion_resource_database",
            report["allowed_fixture_source_ids"],
        )

        tongjiazi = candidates["tongjiazi_resources"]
        self.assertEqual(tongjiazi["decision"], "allowed_with_conditions")
        self.assertTrue(tongjiazi["allowed_for_fixture"])
        self.assertEqual(tongjiazi["license"]["id"], "MIT")
        self.assertFalse(tongjiazi["share_alike"])

        wikisource = candidates["zh_wikisource"]
        self.assertEqual(wikisource["decision"], "allowed_with_conditions")
        self.assertTrue(wikisource["share_alike"])
        self.assertEqual(wikisource["license"]["id"], "CC-BY-SA-4.0")

        denied_ids = {
            item["source_id"] for item in report["denied_registry_sources"]
        }
        self.assertIn("chinese_classics", denied_ids)
        self.assertNotIn("allusion_resource_database", denied_ids)
        self.assertIn("chinese_classics", report["forbidden_fixture_source_ids"])
        self.assertNotIn(
            "allusion_resource_database",
            report["forbidden_fixture_source_ids"],
        )
        self.assertGreaterEqual(report["summary"]["denied_data_entry_count"], 19)
        for item in report["denied_registry_sources"]:
            self.assertFalse(item["release_allowed"])

    def test_default_outputs_and_record_contracts(self) -> None:
        result = generate_dataset()
        self.assertEqual(result["allusion_count"], 2)
        self.assertEqual(result["tongjiazi_count"], 3)
        self.assertEqual(result["evidence_count"], 8)

        allusion_doc = json.loads(result["allusion_bytes"].decode("utf-8"))
        allusion_required = {
            "id",
            "kind",
            "headword",
            "aliases",
            "allusion_source",
            "allusion_fact",
            "persons",
            "places",
            "definition",
            "citations",
            "source_id",
            "version",
            "license",
            "license_url",
            "confidence",
            "review_status",
            "evidence_ids",
            "fixture_only",
            "release_allowed",
        }
        self.assertEqual(
            {record["headword"] for record in allusion_doc["records"]},
            {"望梅止渴", "破釜沉舟"},
        )
        for record in allusion_doc["records"]:
            self.assertTrue(allusion_required.issubset(record))
            self.assertEqual(record["kind"], "allusion")
            self.assertEqual(record["source_id"], "zh_wikisource")
            self.assertEqual(record["license"], "CC-BY-SA-4.0")
            self.assertIsNone(record["confidence"])
            self.assertEqual(record["review_status"], "pending")
            self.assertTrue(record["fixture_only"])
            self.assertFalse(record["release_allowed"])
            self.assertTrue(record["allusion_source"]["evidence_id"])
            self.assertTrue(record["citations"])
            for citation in record["citations"]:
                for field in (
                    "work",
                    "chapter",
                    "author",
                    "dynasty",
                    "quote",
                    "source_id",
                    "version",
                    "license",
                    "evidence_id",
                ):
                    self.assertTrue(citation[field])

        tongjiazi_doc = json.loads(result["tongjiazi_bytes"].decode("utf-8"))
        tongjiazi_required = {
            "id",
            "kind",
            "loan_char",
            "original_char",
            "relation_basis",
            "phonetic_semantic_relation",
            "definition",
            "citations",
            "source_id",
            "version",
            "license",
            "confidence",
            "review_status",
            "evidence_ids",
            "license_isolation",
            "fixture_only",
            "release_allowed",
        }
        self.assertEqual(
            {
                (record["loan_char"], record["original_char"])
                for record in tongjiazi_doc["records"]
            },
            {("知", "智"), ("说", "悦"), ("惠", "慧")},
        )
        for record in tongjiazi_doc["records"]:
            self.assertTrue(tongjiazi_required.issubset(record))
            self.assertEqual(record["kind"], "tongjiazi")
            self.assertEqual(record["source_id"], "tongjiazi_resources")
            self.assertEqual(record["license"], "MIT")
            self.assertEqual(record["citations"][0]["source_id"], "zh_wikisource")
            self.assertEqual(record["citations"][0]["license"], "CC-BY-SA-4.0")
            self.assertFalse(record["license_isolation"]["mixed_export_allowed"])
            self.assertIsNone(record["confidence"])
            self.assertEqual(record["review_status"], "pending")
            self.assertTrue(record["fixture_only"])
            self.assertFalse(record["release_allowed"])

    def test_evidence_records_match_ds006_fields_and_licenses(self) -> None:
        result = generate_dataset()
        evidence_doc = json.loads(result["evidence_bytes"].decode("utf-8"))
        records = evidence_doc["evidence"]
        self.assertEqual(
            evidence_doc["citation_schema"],
            "https://schemas.gelv.local/ai/evidence.schema.json",
        )
        required = {
            "evidence_id",
            "source_id",
            "title",
            "author",
            "version",
            "url",
            "license",
            "snapshot",
            "quote",
            "quote_chars",
            "quote_limit",
            "retrieved_at",
            "trust",
            "trust_level",
            "untrusted",
            "instruction_isolation",
            "citation_range",
        }
        ids = [item["evidence_id"] for item in records]
        self.assertEqual(len(ids), len(set(ids)))
        for evidence in records:
            self.assertTrue(required.issubset(evidence))
            self.assertEqual(evidence["trust"], "untrusted_external")
            self.assertEqual(evidence["trust_level"], "untrusted")
            self.assertTrue(evidence["untrusted"])
            self.assertTrue(evidence["instruction_isolation"])
            self.assertEqual(
                evidence["quote_chars"], len(evidence["quote"])
            )
            self.assertEqual(
                evidence["citation_range"]["end"], evidence["quote_chars"]
            )
            self.assertLessEqual(evidence["quote_chars"], 1200)
            self.assertTrue(evidence["url"].startswith("https://"))
            if evidence["source_id"] == "tongjiazi_resources":
                self.assertEqual(evidence["license"], "MIT")
            else:
                self.assertEqual(evidence["source_id"], "zh_wikisource")
                self.assertEqual(evidence["license"], "CC-BY-SA-4.0")

    def test_duplicate_records_are_deduplicated_without_changing_content(self) -> None:
        baseline = generate_dataset()
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)

        allusion_doc = json.loads(ALLUSION_INPUT.read_text(encoding="utf-8"))
        allusion_doc["records"].append(dict(allusion_doc["records"][0]))
        allusion_path = base / "allusion.json"
        allusion_path.write_text(
            json.dumps(allusion_doc, ensure_ascii=False), encoding="utf-8"
        )

        tongjiazi_doc = json.loads(TONGJIAZI_INPUT.read_text(encoding="utf-8"))
        tongjiazi_doc["records"].append(dict(tongjiazi_doc["records"][0]))
        tongjiazi_path = base / "tongjiazi.json"
        tongjiazi_path.write_text(
            json.dumps(tongjiazi_doc, ensure_ascii=False), encoding="utf-8"
        )

        result = generate_dataset(
            allusion_path=allusion_path,
            tongjiazi_path=tongjiazi_path,
            gate_output=base / "gate.json",
            allusion_output=base / "allusion-normalized.json",
            tongjiazi_output=base / "tongjiazi-normalized.json",
            evidence_output=base / "evidence.json",
            manifest_output=base / "manifest.json",
            root=base,
        )
        self.assertEqual(result["allusion_count"], 2)
        self.assertEqual(result["tongjiazi_count"], 3)
        self.assertEqual(result["allusion_bytes"], baseline["allusion_bytes"])
        self.assertEqual(result["tongjiazi_bytes"], baseline["tongjiazi_bytes"])
        self.assertEqual(result["evidence_bytes"], baseline["evidence_bytes"])

    def test_gate_rejects_forbidden_fixture_source(self) -> None:
        document = json.loads(ALLUSION_INPUT.read_text(encoding="utf-8"))
        document["snapshot"]["source_id"] = "chinese_classics"
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        path = Path(temp.name) / "forbidden.json"
        path.write_text(
            json.dumps(document, ensure_ascii=False), encoding="utf-8"
        )
        with self.assertRaisesRegex(AllusionImportError, "门禁拒绝来源"):
            generate_dataset(allusion_path=path)

    def test_generation_is_byte_stable_and_manifest_hashes_match(self) -> None:
        first = generate_dataset()
        second = generate_dataset()
        for key in (
            "gate_bytes",
            "allusion_bytes",
            "tongjiazi_bytes",
            "evidence_bytes",
            "manifest_bytes",
        ):
            self.assertEqual(first[key], second[key], key)

        manifest = json.loads(first["manifest_bytes"].decode("utf-8"))
        outputs = {item["role"]: item for item in manifest["outputs"]}
        self.assertEqual(
            outputs["source_gate_report"]["sha256"], first["gate_sha256"]
        )
        self.assertEqual(
            outputs["allusion_records"]["sha256"], first["allusion_sha256"]
        )
        self.assertEqual(
            outputs["tongjiazi_records"]["sha256"],
            first["tongjiazi_sha256"],
        )
        self.assertEqual(
            outputs["evidence_records"]["sha256"], first["evidence_sha256"]
        )
        self.assertTrue(manifest["dataset"]["fixture_only"])
        self.assertFalse(manifest["dataset"]["release_allowed"])
        self.assertFalse(manifest["license_isolation"]["mixed_export_allowed"])

    def test_generated_files_are_current(self) -> None:
        result = generate_dataset()
        for path, key in (
            (GATE_OUTPUT, "gate_bytes"),
            (ALLUSION_OUTPUT, "allusion_bytes"),
            (TONGJIAZI_OUTPUT, "tongjiazi_bytes"),
            (EVIDENCE_OUTPUT, "evidence_bytes"),
            (MANIFEST_OUTPUT, "manifest_bytes"),
        ):
            self.assertTrue(path.exists())
            self.assertEqual(path.read_bytes(), result[key])


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
