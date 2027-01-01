"""Standard-library tests for the offline Unihan importer."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

from pinyin_utils import PinyinError, parse_pinyin
from unihan_importer import (
    DEFAULT_UNICODE_VERSION,
    FIXTURE_MANIFEST_PATH,
    FIXTURE_NORMALIZED_PATH,
    PINGZE_NOTE,
    ROOT,
    SOURCE_ID,
    UNICODE_LICENSE_ID,
    UnihanImportError,
    extract_variant_codepoints,
    generate_unihan_dataset,
)


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class UnihanImporterTests(unittest.TestCase):
    def _write_temp_inputs(
        self,
        readings_text: str,
        variants_text: str = "# fixture variants\n",
    ) -> tuple[Path, Path, Path]:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)
        readings = base / "Unihan_Readings.txt"
        variants = base / "Unihan_Variants.txt"
        readings.write_text(readings_text, encoding="utf-8")
        variants.write_text(variants_text, encoding="utf-8")
        return base, readings, variants

    def test_parse_pinyin_diacritics_and_numeric_tones(self) -> None:
        cases = (
            ("kān", "kān", "kan1", 1, "阴平", "平"),
            ("kàn", "kàn", "kan4", 4, "去声", "仄"),
            ("bái", "bái", "bai2", 2, "阳平", "平"),
            ("mǎ", "mǎ", "ma3", 3, "上声", "仄"),
            ("shān", "shān", "shan1", 1, "阴平", "平"),
            ("lv4", "lǜ", "lü4", 4, "去声", "仄"),
            ("nǚ", "nǚ", "nü3", 3, "上声", "仄"),
            ("kan4", "kàn", "kan4", 4, "去声", "仄"),
            ("ma5", "ma", "ma5", 5, "轻声", "?"),
            ("de", "de", "de", None, "未定", "?"),
        )
        for raw, pinyin, numeric, number, tone_class, tone in cases:
            with self.subTest(raw=raw):
                parsed = parse_pinyin(raw)
                self.assertEqual(parsed.pinyin, pinyin)
                self.assertEqual(parsed.pinyin_numeric, numeric)
                self.assertEqual(parsed.tone_number, number)
                self.assertEqual(parsed.tone_class, tone_class)
                self.assertEqual(parsed.tone, tone)

        with self.assertRaises(PinyinError):
            parse_pinyin("kàn1")

    def test_khanyu_pinlu_adds_candidates_and_deduplicates(self) -> None:
        base, readings, variants = self._write_temp_inputs(
            "# test readings\n"
            "U+884C\tkMandarin\txíng\n"
            "U+884C\tkHanyuPinlu\txíng(80) háng(20)\n"
            "U+884C\tkDefinition\tnot-a-reading-field\n"
        )
        result = generate_unihan_dataset(
            readings_path=readings,
            variants_path=variants,
            unicode_version="15.1.0",
            fixture_mode=False,
            output_path=base / "normalized.json",
            manifest_path=base / "manifest.json",
            root=base,
        )
        records = json.loads(result["normalized_bytes"].decode("utf-8"))
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0]["char"], "行")
        readings_list = records[0]["readings"]
        self.assertEqual(
            [reading["pinyin_numeric"] for reading in readings_list],
            ["xing2", "hang2"],
        )
        self.assertEqual([reading["tone"] for reading in readings_list], ["平", "平"])

        manifest = json.loads(result["manifest_bytes"].decode("utf-8"))
        readings_input = manifest["inputs"][0]
        self.assertEqual(readings_input["data_rows"], 3)
        self.assertEqual(readings_input["used_rows"], 2)
        self.assertEqual(readings_input["ignored_rows"], 1)

    def test_variant_fields_are_mapped_deduplicated_and_self_excluded(self) -> None:
        self.assertEqual(
            extract_variant_codepoints("U+99AC<kMatthews U+9A6C U+99AC"),
            ["U+99AC", "U+9A6C", "U+99AC"],
        )
        base, readings, variants = self._write_temp_inputs(
            "U+9A6C\tkMandarin\tmǎ\n"
            "U+99AC\tkMandarin\tmǎ\n",
            "U+9A6C\tkTraditionalVariant\tU+99AC<kMatthews U+9A6C\n"
            "U+9A6C\tkSemanticVariant\tU+99AC\n"
            "U+99AC\tkSimplifiedVariant\tU+9A6C\n",
        )
        result = generate_unihan_dataset(
            readings_path=readings,
            variants_path=variants,
            unicode_version="15.1.0",
            fixture_mode=False,
            output_path=base / "normalized.json",
            manifest_path=base / "manifest.json",
            root=base,
        )
        records = json.loads(result["normalized_bytes"].decode("utf-8"))
        by_char = {record["char"]: record for record in records}
        self.assertEqual(by_char["马"]["variants"], ["馬"])
        self.assertEqual(by_char["馬"]["variants"], ["马"])

    def test_default_fixture_contract_fields(self) -> None:
        result = generate_unihan_dataset()
        records = json.loads(result["normalized_bytes"].decode("utf-8"))
        self.assertEqual(len(records), 9)
        self.assertEqual(result["reading_count"], 11)
        self.assertEqual(result["variant_count"], 3)

        allowed_record_fields = {
            "schema_version",
            "char",
            "unicode",
            "variants",
            "readings",
            "sources",
            "dataset_version",
        }
        allowed_reading_fields = {
            "pinyin",
            "pinyin_numeric",
            "tone",
            "tone_class",
            "rhyme_system",
            "rhyme_group",
            "meaning_tags",
            "pos",
            "source_id",
            "confidence",
            "review_status",
        }

        by_char = {record["char"]: record for record in records}
        self.assertEqual(set(by_char), {"一", "女", "山", "日", "白", "看", "露", "馬", "马"})
        self.assertEqual(
            [reading["pinyin_numeric"] for reading in by_char["看"]["readings"]],
            ["kan4", "kan1"],
        )
        self.assertEqual(by_char["看"]["variants"], ["㸔"])
        self.assertEqual(by_char["马"]["variants"], ["馬"])
        self.assertEqual(by_char["馬"]["variants"], ["马"])

        expected_tones = {
            "一": ("平", "阴平", "yi1"),
            "女": ("仄", "上声", "nü3"),
            "山": ("平", "阴平", "shan1"),
            "日": ("仄", "去声", "ri4"),
            "白": ("平", "阳平", "bai2"),
        }
        for character, (tone, tone_class, numeric) in expected_tones.items():
            reading = by_char[character]["readings"][0]
            self.assertEqual(reading["tone"], tone)
            self.assertEqual(reading["tone_class"], tone_class)
            self.assertEqual(reading["pinyin_numeric"], numeric)

        for record in records:
            self.assertLessEqual(set(record), allowed_record_fields)
            self.assertEqual(record["schema_version"], "1.0.0")
            self.assertEqual(len(record["char"]), 1)
            self.assertEqual(record["sources"][0]["source_id"], SOURCE_ID)
            self.assertEqual(
                record["sources"][0]["version"], DEFAULT_UNICODE_VERSION
            )
            self.assertEqual(record["sources"][0]["license"], UNICODE_LICENSE_ID)
            self.assertTrue(
                record["sources"][0]["snapshot"].startswith("sha256:")
            )
            self.assertEqual(
                record["dataset_version"]["id"], "chars-unihan-fixture"
            )

            for reading in record["readings"]:
                self.assertLessEqual(set(reading), allowed_reading_fields)
                self.assertEqual(reading["source_id"], SOURCE_ID)
                self.assertEqual(reading["review_status"], "pending")
                self.assertIn(PINGZE_NOTE, reading["meaning_tags"])
                self.assertNotIn("rhyme_group", reading)
                self.assertNotIn("rhyme_system", reading)
                self.assertIn(reading["tone"], {"平", "仄", "?"})
                self.assertIn(
                    reading["tone_class"],
                    {"阴平", "阳平", "上声", "去声", "轻声", "未定"},
                )

    def test_dataset_generation_is_byte_stable(self) -> None:
        first = generate_unihan_dataset()
        second = generate_unihan_dataset()
        self.assertEqual(first["normalized_bytes"], second["normalized_bytes"])
        self.assertEqual(first["manifest_bytes"], second["manifest_bytes"])
        self.assertEqual(first["normalized_sha256"], second["normalized_sha256"])
        self.assertEqual(first["manifest_sha256"], second["manifest_sha256"])

    def test_manifest_records_version_license_mapping_and_limitations(self) -> None:
        result = generate_unihan_dataset()
        manifest = json.loads(result["manifest_bytes"].decode("utf-8"))
        self.assertTrue(manifest["dataset"]["fixture_only"])
        self.assertEqual(
            manifest["dataset"]["publication_status"],
            "fixture_only_not_for_release",
        )
        self.assertEqual(
            manifest["source"]["unicode_version"], DEFAULT_UNICODE_VERSION
        )
        self.assertEqual(manifest["source"]["license"]["id"], UNICODE_LICENSE_ID)
        self.assertEqual(
            manifest["source"]["license"]["url"],
            "https://www.unicode.org/license.txt",
        )

        mapped_fields = {item["field"] for item in manifest["field_mapping"]}
        self.assertTrue(
            {
                "kMandarin",
                "kHanyuPinlu",
                "kTraditionalVariant",
                "kSimplifiedVariant",
                "kSemanticVariant",
            }.issubset(mapped_fields)
        )
        self.assertIn(PINGZE_NOTE, manifest["limitations"])
        self.assertEqual(
            manifest["tone_policy"]["rhyme_group"],
            "omitted_pending_rhyme_table",
        )

        output = manifest["outputs"][0]
        self.assertEqual(output["sha256"], result["normalized_sha256"])
        self.assertEqual(output["record_count"], 9)
        self.assertEqual(output["reading_count"], 11)
        self.assertEqual(output["variant_count"], 3)
        self.assertEqual(
            manifest["inputs"][0]["sha256"],
            _sha256(
                ROOT / "data" / "fixtures" / "chars" / "unihan_fixture_readings.txt"
            ),
        )

    def test_variant_only_character_is_skipped_and_counted(self) -> None:
        base, readings, variants = self._write_temp_inputs(
            "U+770B\tkMandarin\tkàn\n",
            "U+3E14\tkSemanticVariant\tU+770B\n"
            "U+770B\tkSemanticVariant\tU+3E14\n",
        )
        result = generate_unihan_dataset(
            readings_path=readings,
            variants_path=variants,
            unicode_version="15.1.0",
            fixture_mode=False,
            output_path=base / "normalized.json",
            manifest_path=base / "manifest.json",
            root=base,
        )
        records = json.loads(result["normalized_bytes"].decode("utf-8"))
        self.assertEqual([record["char"] for record in records], ["看"])
        manifest = json.loads(result["manifest_bytes"].decode("utf-8"))
        self.assertEqual(manifest["stats"]["variant_only_codepoints_skipped"], 1)

    def test_invalid_tab_format_is_rejected(self) -> None:
        base, readings, variants = self._write_temp_inputs(
            "U+770B kMandarin kàn\n"
        )
        with self.assertRaises(UnihanImportError):
            generate_unihan_dataset(
                readings_path=readings,
                variants_path=variants,
                unicode_version="15.1.0",
                fixture_mode=False,
                output_path=base / "normalized.json",
                manifest_path=base / "manifest.json",
                root=base,
            )

    def test_generated_fixture_files_are_current(self) -> None:
        result = generate_unihan_dataset()
        self.assertTrue(FIXTURE_NORMALIZED_PATH.exists())
        self.assertTrue(FIXTURE_MANIFEST_PATH.exists())
        self.assertEqual(
            FIXTURE_NORMALIZED_PATH.read_bytes(), result["normalized_bytes"]
        )
        self.assertEqual(
            FIXTURE_MANIFEST_PATH.read_bytes(), result["manifest_bytes"]
        )


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
