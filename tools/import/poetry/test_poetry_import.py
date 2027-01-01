"""Standard-library tests for the registry, adapters, and stable output."""

from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

from build_fixture_dataset import (
    MANIFEST_PATH,
    NORMALIZED_PATH,
    ROOT,
    generate_dataset,
)
from poetry_common import FixtureError, sha256_bytes
from validate_registry import validate_registry_data


class PoetryImportTests(unittest.TestCase):
    def test_registry_is_valid_and_complete(self) -> None:
        document = json.loads(
            (ROOT / "data" / "sources" / "registry.json").read_text(encoding="utf-8")
        )
        self.assertEqual(validate_registry_data(document), [])

    def test_dataset_generation_is_byte_stable(self) -> None:
        first = generate_dataset(ROOT)
        second = generate_dataset(ROOT)
        self.assertEqual(first["normalized_bytes"], second["normalized_bytes"])
        self.assertEqual(first["manifest_bytes"], second["manifest_bytes"])
        self.assertEqual(first["normalized_sha256"], second["normalized_sha256"])
        self.assertEqual(first["record_count"], 4)
        self.assertEqual(first["unique_work_count"], 2)

    def test_normalized_record_contract(self) -> None:
        result = generate_dataset(ROOT)
        document = json.loads(result["normalized_bytes"].decode("utf-8"))
        self.assertIs(document["dataset"]["fixture_only"], True)
        self.assertIs(document["dataset"]["release_allowed"], False)

        for record in document["records"]:
            self.assertTrue(record["id"].startswith("poem_"))
            self.assertTrue(record["work_id"].startswith("work_"))
            for field in (
                "title",
                "author",
                "dynasty",
                "genre",
                "text",
                "lines",
                "source",
            ):
                self.assertIn(field, record)
            self.assertTrue(record["text"])
            self.assertTrue(record["lines"])
            source = record["source"]
            self.assertTrue(source["source_id"])
            self.assertTrue(source["version"])
            self.assertIs(source["fixture_only"], True)
            self.assertTrue(source["license"]["id"])
            self.assertEqual(source["license"]["status"], "clear")
            self.assertTrue(source["license"]["url"].startswith("https://"))

    def test_cross_source_records_share_work_id(self) -> None:
        result = generate_dataset(ROOT)
        document = json.loads(result["normalized_bytes"].decode("utf-8"))
        by_title: dict[str, dict[str, object]] = {}
        for record in document["records"]:
            entry = by_title.setdefault(record["title"], {"ids": set(), "sources": set()})
            entry["ids"].add(record["work_id"])
            entry["sources"].add(record["source"]["source_id"])

        self.assertEqual(set(by_title), {"静夜思", "鹿柴"})
        for entry in by_title.values():
            self.assertEqual(len(entry["ids"]), 1)
            self.assertEqual(
                entry["sources"], {"shici_puppylab", "chinese_poetry"}
            )

    def test_manifest_hash_matches_output(self) -> None:
        result = generate_dataset(ROOT)
        manifest = json.loads(result["manifest_bytes"].decode("utf-8"))
        output = manifest["outputs"][0]
        self.assertEqual(output["sha256"], sha256_bytes(result["normalized_bytes"]))
        self.assertEqual(output["bytes"], len(result["normalized_bytes"]))

    def test_generated_files_are_current(self) -> None:
        result = generate_dataset(ROOT)
        self.assertTrue(NORMALIZED_PATH.exists())
        self.assertTrue(MANIFEST_PATH.exists())
        self.assertEqual(NORMALIZED_PATH.read_bytes(), result["normalized_bytes"])
        self.assertEqual(MANIFEST_PATH.read_bytes(), result["manifest_bytes"])

    def test_non_fixture_input_is_rejected(self) -> None:
        document = json.loads(
            (ROOT / "data" / "sources" / "registry.json").read_text(encoding="utf-8")
        )
        registry_entry = next(
            entry for entry in document["sources"] if entry["source_id"] == "shici_puppylab"
        )
        from poetry_common import make_record

        with self.assertRaises(FixtureError):
            make_record(
                title="测试",
                author="测试",
                dynasty="唐",
                genre="诗",
                original_text="测试",
                source_id="shici_puppylab",
                source_version="test",
                source_item_id="test",
                source_file="test.json",
                registry_entry=registry_entry,
                fixture_only=False,
            )


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
