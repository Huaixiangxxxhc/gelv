#!/usr/bin/env python3
"""Export the full MIT-licensed yiyi-dictionary ancient_dict table to the
client lexicon schema used by the online data bundle.

Usage:
  python tools/import/real/export_yiyi_full.py \
      --zip upstream/yiyi-dictionary/database/yi_yi_db.zip \
      --out dist/online/lexicon_full.json
"""

from __future__ import annotations

import argparse
import json
import sqlite3
import tempfile
import zipfile
from pathlib import Path


def clean(value: object) -> str:
    if value is None:
        return ""
    return " ".join(str(value).split()).strip()


def parse_json(value: object, fallback: object) -> object:
    if value is None or value == "":
        return fallback
    if isinstance(value, (list, dict)):
        return value
    try:
        return json.loads(str(value))
    except (TypeError, ValueError):
        return fallback


def normalize_definitions(raw: object) -> tuple[str, list[str]]:
    data = parse_json(raw, None)
    if isinstance(data, list):
        parts: list[str] = []
        pos: list[str] = []
        for item in data:
            if isinstance(item, dict):
                definition = clean(item.get("definition"))
                item_pos = clean(item.get("pos"))
                if item_pos and item_pos not in pos:
                    pos.append(item_pos)
                if definition:
                    parts.append(
                        f"［{item_pos}］{definition}" if item_pos else definition
                    )
            elif isinstance(item, str):
                text = clean(item)
                if text:
                    parts.append(text)
        return "；".join(dict.fromkeys(parts)), pos
    text = clean(data)
    return text, []


def normalize_examples(raw: object) -> str:
    data = parse_json(raw, [])
    if not isinstance(data, list):
        return clean(data)
    examples: list[str] = []
    for item in data:
        if isinstance(item, dict):
            text = clean(item.get("text"))
            source = clean(item.get("source"))
        elif isinstance(item, (list, tuple)):
            text = clean(item[0]) if len(item) > 0 else ""
            source = clean(item[1]) if len(item) > 1 else ""
        else:
            text = clean(item)
            source = ""
        if text:
            examples.append(f"{source}：{text}" if source else text)
        if len(examples) >= 4:
            break
    return "；".join(dict.fromkeys(examples))


def export_rows(zip_path: Path, scope: str) -> list[dict[str, object]]:
    with tempfile.TemporaryDirectory(prefix="gelv-yiyi-full-") as tmp:
        with zipfile.ZipFile(zip_path) as archive:
            db_name = next(
                name for name in archive.namelist() if name.lower().endswith(".db")
            )
            archive.extract(db_name, tmp)
        db = sqlite3.connect(Path(tmp) / db_name)
        try:
            sql = (
                "SELECT id, word, pinyin, definition, examples, source, frequency "
                "FROM ancient_dict "
            )
            if scope == "core":
                sql += (
                    "WHERE source IN ('古汉语常用字字典', '古汉语词典') "
                )
            sql += "ORDER BY frequency DESC, id ASC"
            rows = db.execute(sql).fetchall()
        finally:
            db.close()

    records: list[dict[str, object]] = []
    for row_id, word, pinyin, definition_raw, examples_raw, source, frequency in rows:
        headword = clean(word)
        if not headword:
            continue
        definition, pos = normalize_definitions(definition_raw)
        example_text = normalize_examples(examples_raw)
        if not definition and not example_text:
            continue
        records.append(
            {
                "id": f"lexicon:yiyi:{row_id}",
                "headword": headword,
                "record_type": "lexicon_curated_definition",
                "aliases": [],
                "definition": definition,
                "text": example_text,
                "meaning_text": f"底本：{clean(source)}" if clean(source) else "",
                "reading": clean(pinyin) or None,
                "pos": pos,
                "title": None,
                "author": None,
                "work": None,
                "chapter": None,
                "dynasty": None,
                "review_status": "pending",
                "source_id": "yiyi_dictionary",
                "source_record_id": f"yiyi:{row_id}",
                "version": "8ab317bb185d839f77652b4226e52cc1edffab30",
                "license": "MIT",
                "license_url": "https://spdx.org/licenses/MIT.html",
                "evidence_ids": [f"yiyi:{row_id}"],
                "related_evidence_ids": [],
                "citations": [],
            }
        )
    return records


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--zip",
        default="upstream/yiyi-dictionary/database/yi_yi_db.zip",
    )
    parser.add_argument("--out", default="dist/online/lexicon_full.json")
    parser.add_argument(
        "--scope",
        choices=("core", "full"),
        default="core",
        help="core=古汉语常用字字典+古汉语词典（默认，约4075条）；full=含康熙字典全量（52783条）",
    )
    args = parser.parse_args()
    out_path = Path(args.out)
    records = export_rows(Path(args.zip), args.scope)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    payload = {"schema_version": "1.0.0", "records": records}
    out_path.write_text(
        json.dumps(payload, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(
        f"YIYI_FULL_OK path={out_path} records={len(records)} "
        f"bytes={out_path.stat().st_size}"
    )


if __name__ == "__main__":
    main()
