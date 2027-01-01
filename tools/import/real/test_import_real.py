"""Standard-library tests for DS-017 real-source audit and importers."""

from __future__ import annotations

import hashlib
import json
import unittest
from pathlib import Path

from import_real import (
    DEFAULT_UPSTREAM_ROOT,
    OUTPUT_ROOT,
    build_real_dataset,
    check_dataset,
)
from real_sources import DEFAULT_REGISTRY, DEFAULT_REVIEW, build_audited_files


@unittest.skipUnless(DEFAULT_UPSTREAM_ROOT.is_dir(), "本地真实上游 clone 不存在")
class RealImporterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.files = build_real_dataset(DEFAULT_UPSTREAM_ROOT)
        cls.manifest = json.loads(
            cls.files["import_manifest.json"].decode("utf-8")
        )

    def _json(self, relative: str):
        return json.loads(self.files[relative].decode("utf-8"))

    def test_audited_registry_and_review_are_current(self) -> None:
        expected = build_audited_files()
        self.assertEqual(
            DEFAULT_REGISTRY.read_bytes(),
            expected[str(DEFAULT_REGISTRY.resolve())],
        )
        self.assertEqual(
            DEFAULT_REVIEW.read_bytes(),
            expected[str(DEFAULT_REVIEW.resolve())],
        )
        review = json.loads(DEFAULT_REVIEW.read_text(encoding="utf-8"))
        self.assertEqual(review["summary"]["registry_entries"], 35)
        self.assertEqual(review["summary"]["approved_for_release"], 6)
        self.assertEqual(review["summary"]["pending_human_review"], 8)
        self.assertEqual(review["summary"]["blocked"], 21)
        self.assertEqual(review["summary"]["signed_by_human"], 0)
        decisions = {
            item["source_id"]: item["decision"] for item in review["entries"]
        }
        for source_id in (
            "shici_puppylab",
            "chinese_poetry_analyzer",
            "allusion_resource_database",
            "yiyi_dictionary",
        ):
            self.assertEqual(decisions[source_id], "approved_for_release")
        for source_id in (
            "shici_yunwei",
            "iris2hu_ancient_chinese_sense_annotation",
            "chinese_classics",
            "discocc",
        ):
            self.assertEqual(decisions[source_id], "blocked")
        self.assertTrue(all(item["signed_by_human"] is False for item in review["entries"]))

    def test_output_volume_is_under_50mb_and_hashes_match(self) -> None:
        self.assertLess(self.manifest["total_output_bytes"], 50 * 1024 * 1024)
        self.assertTrue(self.manifest["fixture_only"])
        self.assertFalse(self.manifest["whole_fixture_root_release_allowed"])
        for output in self.manifest["outputs"]:
            content = self.files[output["path"]]
            self.assertEqual(
                hashlib.sha256(content).hexdigest(), output["sha256"]
            )

    def test_poetry_sample_fields(self) -> None:
        document = self._json("poetry/poetry_normalized.json")
        records = document["records"]
        self.assertEqual(len(records), 33)
        self.assertEqual(len({record["dynasty"] for record in records}), 11)
        required = {"id", "title", "author", "dynasty", "form", "text", "source"}
        for record in records:
            self.assertTrue(required.issubset(record))
            self.assertTrue(record["text"])
            self.assertEqual(record["source"]["source_id"], "shici_puppylab")
            self.assertEqual(record["source"]["license"], "Apache-2.0")
            self.assertTrue(record["source"]["source_path"].endswith(".txt"))

    def test_spectrum_has_806_tunes_and_2241_variants(self) -> None:
        document = self._json("spectrum/spectrum_normalized.json")
        self.assertEqual(len(document["tunes"]), 806)
        variant_count = sum(
            len(tune["variants"]) for tune in document["tunes"]
        )
        self.assertEqual(variant_count, 2241)
        for tune in document["tunes"]:
            self.assertEqual(tune["variants"][0]["is_standard"], True)
            for variant in tune["variants"]:
                self.assertEqual(
                    variant["char_count"],
                    sum(len(line["pattern"]) for line in variant["lines"]),
                )
                for line in variant["lines"]:
                    self.assertEqual(
                        len(line["pattern"]), len(line["slots"])
                    )
                    self.assertLessEqual(set(line["pattern"]), set("平仄中"))

    def test_rhyme_is_isolated_with_expected_group_counts(self) -> None:
        document = self._json("rhyme/rhyme_normalized.json")
        self.assertTrue(document["dataset"]["license_risk"])
        self.assertFalse(document["dataset"]["release_allowed"])
        counts = {
            system["id"]: system["group_count"]
            for system in document["systems"]
        }
        self.assertEqual(
            counts,
            {"pingshui": 106, "cilin": 33, "guangyun": 206, "xinyun": 28},
        )

    def test_allusion_full_1494_records_and_cleans_html(self) -> None:
        document = self._json("allusion/allusion_normalized.json")
        records = document["records"]
        self.assertEqual(len(records), 1494)
        self.assertTrue(document["dataset"]["release_allowed"])
        for record in records[:50]:
            self.assertTrue(record["headword"])
            self.assertTrue(record["source_content"])
            self.assertNotIn("<u>", record["source_content"])
            self.assertEqual(
                record["source_locator"]["path"],
                "Allusion_Knowledge_Base/core_structure_09.jsonl",
            )
            self.assertEqual(record["license"], "MIT")

    def test_yiyi_ancient_dict_sample_and_schema(self) -> None:
        document = self._json("lexicon/lexicon_normalized.json")
        self.assertEqual(document["dataset"]["table"], "ancient_dict")
        self.assertEqual(document["dataset"]["total_rows"], 52783)
        self.assertEqual(len(document["records"]), 500)
        self.assertIn("definition TEXT NOT NULL", document["dataset"]["table_schema"])
        for record in document["records"][:50]:
            self.assertEqual(record["source_id"], "yiyi_dictionary")
            self.assertEqual(record["license"], "MIT")
            self.assertIsInstance(record["definitions"], list)
            self.assertIsInstance(record["examples"], list)
            self.assertEqual(record["source_locator"]["table"], "ancient_dict")

    def test_acsa_extracts_polysemous_words_and_is_isolated(self) -> None:
        document = self._json("sense/sense_normalized.json")
        self.assertTrue(document["dataset"]["license_risk"])
        self.assertFalse(document["dataset"]["release_allowed"])
        self.assertEqual(len(document["records"]), 20)
        files = {
            record["source_locator"]["file"] for record in document["records"]
        }
        self.assertEqual(len(files), 2)
        for record in document["records"]:
            self.assertTrue(record["senses"])
            self.assertLessEqual(len(record["senses"]), 20)
            for sense in record["senses"]:
                self.assertLessEqual(len(sense["examples"]), 3)
                self.assertTrue(sense["definition"])

    def test_classics_sample_is_isolated_and_keeps_claims(self) -> None:
        document = self._json("classics/classics_normalized.json")
        self.assertTrue(document["dataset"]["license_risk"])
        self.assertFalse(document["dataset"]["release_allowed"])
        records = document["records"]
        self.assertEqual(len(records), 40)
        self.assertEqual(
            sum(1 for item in records if item["category"] == "chengyu"), 20
        )
        self.assertEqual(
            sum(1 for item in records if item["category"] == "shangxi"), 20
        )
        for record in records:
            self.assertEqual(record["license"], "NOASSERTION")
            self.assertTrue(record["claimed_source"])
            self.assertTrue(record["claimed_license"])
            self.assertFalse(record["release_allowed"])

    def test_rebuild_is_byte_stable_and_current_files_match(self) -> None:
        second = build_real_dataset(DEFAULT_UPSTREAM_ROOT)
        self.assertEqual(self.files, second)
        self.assertEqual(check_dataset(self.files), [])


if __name__ == "__main__":
    unittest.main()
