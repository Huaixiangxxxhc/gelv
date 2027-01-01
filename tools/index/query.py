"""Query a self-contained index produced by build_index.py."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

from index_common import (
    canonical_json_bytes,
    compact_text,
    normalize_label,
    record_meaning_text,
    record_word_text,
    sha256_file,
)


VALID_KINDS = ("poetry", "lexicon", "allusion")
PUBLIC_FIELDS = (
    "id",
    "kind",
    "record_type",
    "source_record_id",
    "work_id",
    "headword",
    "title",
    "author",
    "dynasty",
    "work",
    "chapter",
    "genre",
    "text",
    "definition",
    "allusion_fact",
    "aliases",
    "persons",
    "places",
    "pos",
    "reading",
    "rhyme_groups",
    "source_id",
    "version",
    "confidence",
    "license",
    "license_url",
    "review_status",
    "evidence_ids",
    "related_evidence_ids",
    "citations",
)


class QueryError(ValueError):
    """Raised for invalid query arguments or inconsistent index directories."""


def _load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise QueryError(f"无法读取索引文件 {path}: {exc}") from exc


def _load_index(index_dir: Path) -> tuple[dict[str, Any], dict[str, Any]]:
    manifest = _load_json(index_dir / "index_manifest.json")
    for output in manifest.get("outputs", []):
        file_path = index_dir / output["path"]
        if not file_path.exists():
            raise QueryError(f"索引缺少文件 {output['path']}")
        if sha256_file(file_path) != output["sha256"]:
            raise QueryError(f"索引文件校验和不匹配 {output['path']}")
    inverted = _load_json(index_dir / "inverted_index.json")
    return manifest, inverted


def _word_candidates(
    query: str,
    records: list[dict[str, Any]],
    postings: dict[str, list[str]],
) -> set[str]:
    normalized = compact_text(query)
    if not normalized:
        raise QueryError("--word 不得为空")
    if normalized in postings:
        return set(postings[normalized])
    return {
        record["id"]
        for record in records
        if normalized in compact_text(record_word_text(record))
    }


def _meaning_candidates(
    query: str,
    records: list[dict[str, Any]],
    postings: dict[str, list[str]],
) -> set[str]:
    normalized = compact_text(query)
    if not normalized:
        raise QueryError("--meaning 不得为空")
    if normalized in postings:
        return set(postings[normalized])
    return {
        record["id"]
        for record in records
        if normalized in compact_text(record_meaning_text(record))
    }


def query_index(
    index_dir: Path,
    *,
    kind: str,
    char: str | None = None,
    word: str | None = None,
    rhyme: str | None = None,
    meaning: str | None = None,
    source: str | None = None,
) -> dict[str, Any]:
    if kind not in VALID_KINDS:
        raise QueryError(f"--kind 必须是 {VALID_KINDS} 之一")

    manifest, inverted = _load_index(index_dir)
    records_doc = _load_json(index_dir / f"records_{kind}.json")
    if records_doc.get("package_version") != manifest.get("package_version"):
        raise QueryError("记录文件与清单的 package_version 不一致")
    if inverted.get("package_version") != manifest.get("package_version"):
        raise QueryError("倒排索引与清单的 package_version 不一致")

    records: list[dict[str, Any]] = records_doc.get("records", [])
    dimensions: dict[str, dict[str, list[str]]] = inverted.get("dimensions", {})
    all_ids = {record["id"] for record in records}
    constraints: list[set[str]] = []
    normalized_filters: dict[str, str] = {}

    if char is not None:
        normalized = compact_text(char)
        if len(normalized) != 1:
            raise QueryError("--char 必须是一个字符")
        normalized_filters["char"] = normalized
        constraints.append(set(dimensions.get("char", {}).get(normalized, [])))

    if word is not None:
        normalized_filters["word"] = compact_text(word)
        constraints.append(
            _word_candidates(word, records, dimensions.get("word", {}))
        )

    if rhyme is not None:
        normalized = compact_text(rhyme)
        if not normalized:
            raise QueryError("--rhyme 不得为空")
        normalized_filters["rhyme"] = normalized
        candidates: set[str] = set()
        for key, ids in dimensions.get("rhyme", {}).items():
            if normalized in key:
                candidates.update(ids)
        constraints.append(candidates)

    if meaning is not None:
        normalized_filters["meaning"] = compact_text(meaning)
        constraints.append(
            _meaning_candidates(meaning, records, dimensions.get("meaning", {}))
        )

    if source is not None:
        normalized = normalize_label(source)
        if not normalized:
            raise QueryError("--source 不得为空")
        normalized_filters["source"] = normalized
        constraints.append(set(dimensions.get("source", {}).get(normalized, [])))

    if constraints:
        matching_ids = set(all_ids)
        for constraint in constraints:
            matching_ids &= constraint
    else:
        matching_ids = all_ids

    results: list[dict[str, Any]] = []
    for record in sorted(records, key=lambda item: item["id"]):
        if record["id"] not in matching_ids:
            continue
        results.append({field: record.get(field) for field in PUBLIC_FIELDS})

    return {
        "schema_version": "1.0.0",
        "index": {
            "package_version": manifest["package_version"],
            "package_digest": manifest["package_digest"],
        },
        "query": {
            "kind": kind,
            "filters": normalized_filters,
            "semantics": "AND",
        },
        "total": len(results),
        "results": results,
    }


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="查询诗词/词典/典故索引。")
    parser.add_argument("--index", type=Path, required=True, help="索引目录")
    parser.add_argument("--kind", choices=VALID_KINDS, required=True)
    parser.add_argument("--char", help="按单字过滤")
    parser.add_argument("--word", help="按词或短语过滤")
    parser.add_argument("--rhyme", help="按韵部过滤")
    parser.add_argument("--meaning", help="按释义/典实文本过滤")
    parser.add_argument("--source", help="按 source_id 精确过滤")
    args = parser.parse_args(argv)

    try:
        response = query_index(
            args.index.resolve(),
            kind=args.kind,
            char=args.char,
            word=args.word,
            rhyme=args.rhyme,
            meaning=args.meaning,
            source=args.source,
        )
    except QueryError as exc:
        print(f"查询失败: {exc}", file=sys.stderr)
        return 2

    sys.stdout.buffer.write(canonical_json_bytes(response))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
