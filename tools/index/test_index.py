"""Standard-library tests for deterministic index building and querying."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

from build_index import DEFAULT_POETRY, build_index, check_index, write_index
from query import QueryError, query_index


class IndexPipelineTests(unittest.TestCase):
    def _build_to_temp(self, **overrides):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        output_dir = Path(temp.name) / "index"
        result = build_index(**overrides)
        write_index(result, output_dir)
        return result, output_dir

    def test_index_build_is_byte_stable_and_has_manifest_metadata(self) -> None:
        first = build_index()
        second = build_index()
        self.assertEqual(first["files"], second["files"])
        self.assertEqual(first["package_version"], second["package_version"])
        self.assertTrue(first["package_digest"].startswith("sha256:"))
        self.assertTrue(first["package_version"].startswith("pkg-"))

        manifest = first["manifest"]
        self.assertEqual(manifest["stats"]["poetry_records"], 4)
        self.assertEqual(manifest["stats"]["lexicon_records"], 13)
        self.assertEqual(manifest["stats"]["lexicon_original_records"], 3)
        self.assertEqual(manifest["stats"]["lexicon_curated_definitions"], 7)
        self.assertEqual(manifest["stats"]["tongjiazi_records"], 3)
        self.assertEqual(manifest["stats"]["allusion_records"], 2)
        self.assertEqual(manifest["stats"]["total_records"], 19)

        self.assertEqual(len(manifest["inputs"]), 6)
        for item in manifest["inputs"]:
            self.assertEqual(len(item["sha256"]), 64)
            self.assertTrue(item["dataset_id"])
            self.assertTrue(item["dataset_version"])

        output_by_path = {item["path"]: item for item in manifest["outputs"]}
        for name in (
            "records_poetry.json",
            "records_lexicon.json",
            "records_allusion.json",
            "inverted_index.json",
        ):
            self.assertIn(name, output_by_path)
            self.assertEqual(
                output_by_path[name]["sha256"],
                hashlib.sha256(first["files"][name]).hexdigest(),
            )

    def test_all_records_have_required_provenance_fields(self) -> None:
        result, _ = self._build_to_temp()
        required = {
            "source_id",
            "version",
            "confidence",
            "license",
            "review_status",
            "evidence_ids",
        }
        for kind in ("poetry", "lexicon", "allusion"):
            document = json.loads(
                result["files"][f"records_{kind}.json"].decode("utf-8")
            )
            self.assertEqual(document["kind"], kind)
            for record in document["records"]:
                self.assertTrue(required.issubset(record))
                self.assertIsInstance(record["evidence_ids"], list)
                self.assertTrue(record["source_id"])
                self.assertTrue(record["version"])
                self.assertTrue(record["license"])
                self.assertIn(record["review_status"], {
                    "approved",
                    "pending",
                    "rejected",
                    "quarantined",
                })

    def test_char_word_meaning_source_filters(self) -> None:
        _, index_dir = self._build_to_temp()

        by_char = query_index(index_dir, kind="poetry", char="月")
        self.assertEqual(by_char["total"], 2)
        self.assertEqual({record["title"] for record in by_char["results"]}, {"静夜思"})
        self.assertEqual(
            len({record["work_id"] for record in by_char["results"]}), 1
        )

        by_word = query_index(index_dir, kind="poetry", word="明月")
        self.assertEqual(by_word["total"], 2)
        self.assertEqual(
            len({record["work_id"] for record in by_word["results"]}), 1
        )

        by_meaning = query_index(index_dir, kind="lexicon", meaning="太阳")
        self.assertEqual(by_meaning["total"], 1)
        self.assertEqual(by_meaning["results"][0]["headword"], "日")

        by_source = query_index(
            index_dir, kind="lexicon", source="zh_wiktionary"
        )
        self.assertEqual(by_source["total"], 7)
        for record in by_source["results"]:
            self.assertEqual(record["source_id"], "zh_wiktionary")

        tongjiazi = query_index(
            index_dir, kind="lexicon", source="tongjiazi_resources"
        )
        self.assertEqual(tongjiazi["total"], 3)
        self.assertTrue(
            all(
                record["record_type"] == "tongjiazi"
                for record in tongjiazi["results"]
            )
        )

        allusion_word = query_index(
            index_dir, kind="allusion", word="望梅止渴"
        )
        self.assertEqual(allusion_word["total"], 1)
        self.assertEqual(allusion_word["results"][0]["headword"], "望梅止渴")

        allusion_meaning = query_index(
            index_dir, kind="allusion", meaning="幻想"
        )
        self.assertEqual(allusion_meaning["total"], 1)
        self.assertEqual(
            allusion_meaning["results"][0]["headword"], "望梅止渴"
        )

    def test_multiple_filters_are_and_semantics(self) -> None:
        _, index_dir = self._build_to_temp()
        combined = query_index(
            index_dir,
            kind="lexicon",
            word="看",
            source="zh_wiktionary",
        )
        self.assertEqual(combined["total"], 2)
        self.assertTrue(
            all(record["headword"] == "看" for record in combined["results"])
        )

        conflict = query_index(
            index_dir,
            kind="lexicon",
            word="看",
            source="tongjiazi_resources",
        )
        self.assertEqual(conflict["total"], 0)
        self.assertEqual(conflict["results"], [])

    def test_no_result_queries_are_empty(self) -> None:
        _, index_dir = self._build_to_temp()
        response = query_index(
            index_dir, kind="poetry", word="不存在的词"
        )
        self.assertEqual(response["total"], 0)
        self.assertEqual(response["results"], [])

        rhyme_missing = query_index(
            index_dir, kind="poetry", rhyme="上平十四寒"
        )
        self.assertEqual(rhyme_missing["total"], 0)

    def test_rhyme_filter_with_annotated_poetry_input(self) -> None:
        document = json.loads(DEFAULT_POETRY.read_text(encoding="utf-8"))
        document["records"][0]["rhyme_groups"] = ["下平十一尤"]
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        annotated_path = Path(temp.name) / "annotated-poetry.json"
        annotated_path.write_text(
            json.dumps(document, ensure_ascii=False), encoding="utf-8"
        )

        result, index_dir = self._build_to_temp(poetry_path=annotated_path)
        self.assertEqual(
            result["manifest"]["rhyme_coverage"]["records_with_rhyme"], 1
        )
        response = query_index(
            index_dir, kind="poetry", rhyme="下平十一尤"
        )
        self.assertEqual(response["total"], 1)
        self.assertEqual(response["results"][0]["rhyme_groups"], ["下平十一尤"])

        self.assertEqual(
            query_index(
                index_dir, kind="poetry", rhyme="上平十四寒"
            )["total"],
            0,
        )

    def test_written_index_passes_check(self) -> None:
        result, index_dir = self._build_to_temp()
        self.assertEqual(check_index(result, index_dir), [])
        for name in result["files"]:
            self.assertTrue((index_dir / name).exists())

    def test_invalid_char_query_is_rejected(self) -> None:
        _, index_dir = self._build_to_temp()
        with self.assertRaises(QueryError):
            query_index(index_dir, kind="poetry", char="明月")
        with self.assertRaises(QueryError):
            query_index(index_dir, kind="unknown", word="看")


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
