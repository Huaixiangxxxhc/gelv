"""Deterministically build a self-contained poetry/lexicon/allusion index."""

from __future__ import annotations

import argparse
import json
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any

from index_common import (
    canonical_json_bytes,
    compact_text,
    extract_rhyme_groups,
    normalize_label,
    record_meaning_text,
    record_word_text,
    relative_posix,
    sha256_bytes,
    sha256_file,
    tokenize_text,
)


ROOT = Path(__file__).resolve().parents[2]
SCHEMA_VERSION = "1.0.0"

DEFAULT_POETRY = ROOT / "data" / "manifests" / "poetry" / "normalized-works.json"
DEFAULT_LEXICON_ORIGINAL = (
    ROOT / "data" / "fixtures" / "lexicon" / "lexicon_original_layer.json"
)
DEFAULT_LEXICON_CURATED = (
    ROOT / "data" / "fixtures" / "lexicon" / "lexicon_curated_layer.json"
)
DEFAULT_LEXICON_EVIDENCE = (
    ROOT / "data" / "fixtures" / "lexicon" / "lexicon_evidence.json"
)
DEFAULT_ALLUSION = (
    ROOT / "data" / "fixtures" / "allusion" / "allusion_normalized.json"
)
DEFAULT_TONGJIAZI = (
    ROOT / "data" / "fixtures" / "allusion" / "tongjiazi_normalized.json"
)

OUTPUT_FILES = (
    "records_poetry.json",
    "records_lexicon.json",
    "records_allusion.json",
    "inverted_index.json",
    "index_manifest.json",
)


class IndexBuildError(ValueError):
    """Raised when index inputs or outputs violate expectations."""


def _load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise IndexBuildError(f"无法读取 {path}: {exc}") from exc


def _dataset_info(document: dict[str, Any], fallback_id: str) -> tuple[str, str]:
    dataset = document.get("dataset")
    if not isinstance(dataset, dict):
        return fallback_id, "unknown"
    dataset_id = dataset.get("dataset_id") or dataset.get("id") or fallback_id
    dataset_version = (
        dataset.get("dataset_version") or dataset.get("version") or "unknown"
    )
    return str(dataset_id), str(dataset_version)


def _input_entry(
    *,
    role: str,
    path: Path,
    document: dict[str, Any],
    fallback_dataset_id: str,
    record_count: int,
) -> dict[str, Any]:
    dataset_id, dataset_version = _dataset_info(document, fallback_dataset_id)
    return {
        "role": role,
        "path": relative_posix(path, ROOT),
        "sha256": sha256_file(path),
        "dataset_id": dataset_id,
        "dataset_version": dataset_version,
        "record_count": record_count,
    }


def _base_record(
    *,
    record_id: str,
    kind: str,
    record_type: str,
    source_record_id: str,
    headword: str | None,
    title: str | None,
    author: str | None,
    dynasty: str | None,
    text: str | None,
    definition: str | None,
    meaning_text: str,
    work: str | None,
    chapter: str | None,
    genre: str | None,
    aliases: list[str] | None = None,
    pos: list[str] | None = None,
    reading: str | None = None,
    persons: list[str] | None = None,
    places: list[str] | None = None,
    rhyme_groups: list[str] | None = None,
    source_id: str,
    version: str,
    confidence: float | None,
    license_id: str,
    license_url: str | None,
    review_status: str,
    evidence_ids: list[str],
    work_id: str | None = None,
    related_evidence_ids: list[str] | None = None,
    citations: list[dict[str, Any]] | None = None,
    allusion_fact: str | None = None,
) -> dict[str, Any]:
    return {
        "id": record_id,
        "kind": kind,
        "record_type": record_type,
        "source_record_id": source_record_id,
        "work_id": work_id,
        "headword": headword,
        "title": title,
        "author": author,
        "dynasty": dynasty,
        "text": text,
        "definition": definition,
        "allusion_fact": allusion_fact,
        "meaning_text": meaning_text,
        "work": work,
        "chapter": chapter,
        "genre": genre,
        "aliases": sorted(aliases or []),
        "pos": sorted(pos or []),
        "reading": reading,
        "persons": sorted(persons or []),
        "places": sorted(places or []),
        "rhyme_groups": sorted(set(rhyme_groups or [])),
        "source_id": source_id,
        "version": version,
        "confidence": confidence,
        "license": license_id,
        "license_url": license_url,
        "review_status": review_status,
        "evidence_ids": list(evidence_ids),
        "related_evidence_ids": sorted(set(related_evidence_ids or [])),
        "citations": citations or [],
    }


def _build_poetry_records(document: dict[str, Any]) -> list[dict[str, Any]]:
    raw_records = document.get("records")
    if not isinstance(raw_records, list):
        raise IndexBuildError("诗词输入缺少 records 数组")
    output: list[dict[str, Any]] = []
    for raw in raw_records:
        source = raw.get("source")
        if not isinstance(source, dict):
            raise IndexBuildError(f"诗词记录 {raw.get('id')} 缺少 source")
        license_info = source.get("license")
        if not isinstance(license_info, dict):
            raise IndexBuildError(f"诗词记录 {raw.get('id')} 缺少 source.license")
        output.append(
            _base_record(
                record_id=f"poetry:{raw['id']}",
                kind="poetry",
                record_type="poetry_work",
                source_record_id=raw["id"],
                headword=raw.get("title"),
                title=raw.get("title"),
                author=raw.get("author"),
                dynasty=raw.get("dynasty"),
                text=raw.get("text"),
                definition=None,
                meaning_text="",
                work=None,
                chapter=None,
                genre=raw.get("genre"),
                rhyme_groups=extract_rhyme_groups(raw),
                source_id=source["source_id"],
                version=source["version"],
                confidence=raw.get("confidence"),
                license_id=license_info["id"],
                license_url=license_info.get("url"),
                review_status=raw.get("review_status", "pending"),
                evidence_ids=raw.get("evidence_ids", []),
                work_id=raw.get("work_id"),
            )
        )
    return sorted(output, key=lambda item: item["id"])


def _evidence_map(document: dict[str, Any]) -> dict[str, dict[str, Any]]:
    records = document.get("evidence")
    if not isinstance(records, list):
        raise IndexBuildError("词典证据输入缺少 evidence 数组")
    return {record["evidence_id"]: record for record in records}


def _first_evidence_author(
    evidence_ids: list[str], evidence_by_id: dict[str, dict[str, Any]]
) -> str | None:
    for evidence_id in evidence_ids:
        evidence = evidence_by_id.get(evidence_id)
        if evidence and isinstance(evidence.get("author"), str):
            return evidence["author"]
    return None


def _build_lexicon_records(
    original_document: dict[str, Any],
    curated_document: dict[str, Any],
    evidence_document: dict[str, Any],
    tongjiazi_document: dict[str, Any],
) -> list[dict[str, Any]]:
    evidence_by_id = _evidence_map(evidence_document)
    output: list[dict[str, Any]] = []

    for raw in original_document.get("records", []):
        evidence_ids = list(raw.get("evidence_ids", []))
        output.append(
            _base_record(
                record_id=f"lexicon:original:{raw['id']}",
                kind="lexicon",
                record_type="lexicon_original_text",
                source_record_id=raw["id"],
                headword=raw.get("headword"),
                title=f"{raw.get('work', '')}·{raw.get('section', '')}".strip("·"),
                author=_first_evidence_author(evidence_ids, evidence_by_id),
                dynasty=None,
                text=raw.get("text"),
                definition=None,
                meaning_text="",
                work=raw.get("work"),
                chapter=raw.get("section"),
                genre="lexicon",
                source_id=raw["source_id"],
                version=raw["source_version"],
                confidence=raw.get("confidence"),
                license_id=raw["license"],
                license_url=raw.get("license_url"),
                review_status=raw.get("review_status", "pending"),
                evidence_ids=evidence_ids,
            )
        )

    for raw in curated_document.get("records", []):
        evidence_ids = list(raw.get("evidence_ids", []))
        definition = raw.get("definition")
        pos = list(raw.get("pos", []))
        reading = raw.get("reading")
        meaning_parts = [definition, reading, " ".join(pos)]
        output.append(
            _base_record(
                record_id=f"lexicon:curated:{raw['id']}",
                kind="lexicon",
                record_type="lexicon_curated_definition",
                source_record_id=raw["id"],
                headword=raw.get("headword"),
                title=raw.get("headword"),
                author=_first_evidence_author(evidence_ids, evidence_by_id),
                dynasty=None,
                text=definition,
                definition=definition,
                meaning_text=" ".join(part for part in meaning_parts if part),
                work=None,
                chapter=None,
                genre="lexicon",
                pos=pos,
                reading=reading,
                source_id=raw["source_id"],
                version=raw["source_version"],
                confidence=raw.get("confidence"),
                license_id=raw["license"],
                license_url=raw.get("license_url"),
                review_status=raw.get("review_status", "pending"),
                evidence_ids=evidence_ids,
                related_evidence_ids=raw.get(
                    "supporting_original_evidence_ids", []
                ),
            )
        )

    for raw in tongjiazi_document.get("records", []):
        citations = raw.get("citations", [])
        first_citation = citations[0] if citations else {}
        loan_char = raw.get("loan_char")
        original_char = raw.get("original_char")
        relation = raw.get("phonetic_semantic_relation", "")
        basis = raw.get("relation_basis", "")
        output.append(
            _base_record(
                record_id=f"lexicon:tongjiazi:{raw['id']}",
                kind="lexicon",
                record_type="tongjiazi",
                source_record_id=raw["id"],
                headword=f"{loan_char}→{original_char}",
                title=f"通假：{loan_char}→{original_char}",
                author=None,
                dynasty=first_citation.get("dynasty"),
                text=raw.get("definition"),
                definition=raw.get("definition"),
                meaning_text=" ".join(
                    part for part in (raw.get("definition"), relation, basis) if part
                ),
                work=first_citation.get("work"),
                chapter=first_citation.get("chapter"),
                genre="tongjiazi",
                aliases=[loan_char or "", original_char or ""],
                source_id=raw["source_id"],
                version=raw["version"],
                confidence=raw.get("confidence"),
                license_id=raw["license"],
                license_url=raw.get("license_url"),
                review_status=raw.get("review_status", "pending"),
                evidence_ids=raw.get("evidence_ids", []),
                related_evidence_ids=raw.get("citation_evidence_ids", []),
                citations=citations,
            )
        )
    return sorted(output, key=lambda item: item["id"])


def _build_allusion_records(document: dict[str, Any]) -> list[dict[str, Any]]:
    output: list[dict[str, Any]] = []
    for raw in document.get("records", []):
        source = raw.get("allusion_source", {})
        output.append(
            _base_record(
                record_id=f"allusion:{raw['id']}",
                kind="allusion",
                record_type="allusion",
                source_record_id=raw["id"],
                headword=raw.get("headword"),
                title=raw.get("headword"),
                author=source.get("author"),
                dynasty=source.get("dynasty"),
                text=source.get("text"),
                definition=raw.get("definition"),
                meaning_text="",
                work=source.get("work"),
                chapter=source.get("chapter"),
                genre="allusion",
                aliases=raw.get("aliases", []),
                persons=raw.get("persons", []),
                places=raw.get("places", []),
                rhyme_groups=extract_rhyme_groups(raw),
                source_id=raw["source_id"],
                version=raw["version"],
                confidence=raw.get("confidence"),
                license_id=raw["license"],
                license_url=raw.get("license_url"),
                review_status=raw.get("review_status", "pending"),
                evidence_ids=raw.get("evidence_ids", []),
                citations=raw.get("citations", []),
                allusion_fact=raw.get("allusion_fact"),
            )
        )
    return sorted(output, key=lambda item: item["id"])


def _build_inverted_index(
    records_by_kind: dict[str, list[dict[str, Any]]],
    package_version: str,
) -> dict[str, Any]:
    postings: dict[str, dict[str, set[str]]] = {
        "char": defaultdict(set),
        "word": defaultdict(set),
        "rhyme": defaultdict(set),
        "meaning": defaultdict(set),
        "source": defaultdict(set),
    }
    for records in records_by_kind.values():
        for record in records:
            record_id = record["id"]
            word_text = record_word_text(record)
            compact_word_text = compact_text(word_text)
            for character in set(compact_word_text):
                postings["char"][character].add(record_id)
            for token in tokenize_text(word_text):
                postings["word"][token].add(record_id)
            for group in record.get("rhyme_groups", []):
                normalized = compact_text(group)
                if normalized:
                    postings["rhyme"][normalized].add(record_id)
            for token in tokenize_text(record_meaning_text(record)):
                postings["meaning"][token].add(record_id)
            source_id = normalize_label(record.get("source_id"))
            if source_id:
                postings["source"][source_id].add(record_id)

    serialized = {
        dimension: {
            key: sorted(ids) for key, ids in sorted(values.items())
        }
        for dimension, values in postings.items()
    }
    return {
        "schema_version": SCHEMA_VERSION,
        "package_version": package_version,
        "dimensions": serialized,
        "postings": {
            dimension: {
                "terms": len(values),
                "pairs": sum(len(ids) for ids in values.values()),
            }
            for dimension, values in serialized.items()
        },
    }


def build_index(
    *,
    poetry_path: Path = DEFAULT_POETRY,
    lexicon_original_path: Path = DEFAULT_LEXICON_ORIGINAL,
    lexicon_curated_path: Path = DEFAULT_LEXICON_CURATED,
    lexicon_evidence_path: Path = DEFAULT_LEXICON_EVIDENCE,
    allusion_path: Path = DEFAULT_ALLUSION,
    tongjiazi_path: Path = DEFAULT_TONGJIAZI,
) -> dict[str, Any]:
    sources = {
        "poetry": _load_json(poetry_path),
        "lexicon_original": _load_json(lexicon_original_path),
        "lexicon_curated": _load_json(lexicon_curated_path),
        "lexicon_evidence": _load_json(lexicon_evidence_path),
        "allusion": _load_json(allusion_path),
        "tongjiazi": _load_json(tongjiazi_path),
    }
    for role, document in sources.items():
        if not isinstance(document, dict):
            raise IndexBuildError(f"{role}: 顶层必须是对象")

    inputs = [
        _input_entry(
            role="poetry",
            path=poetry_path,
            document=sources["poetry"],
            fallback_dataset_id="poetry",
            record_count=len(sources["poetry"].get("records", [])),
        ),
        _input_entry(
            role="lexicon_original",
            path=lexicon_original_path,
            document=sources["lexicon_original"],
            fallback_dataset_id="lexicon",
            record_count=len(sources["lexicon_original"].get("records", [])),
        ),
        _input_entry(
            role="lexicon_curated",
            path=lexicon_curated_path,
            document=sources["lexicon_curated"],
            fallback_dataset_id="lexicon",
            record_count=len(sources["lexicon_curated"].get("records", [])),
        ),
        _input_entry(
            role="lexicon_evidence",
            path=lexicon_evidence_path,
            document=sources["lexicon_evidence"],
            fallback_dataset_id="lexicon",
            record_count=len(sources["lexicon_evidence"].get("evidence", [])),
        ),
        _input_entry(
            role="allusion",
            path=allusion_path,
            document=sources["allusion"],
            fallback_dataset_id="allusion",
            record_count=len(sources["allusion"].get("records", [])),
        ),
        _input_entry(
            role="tongjiazi",
            path=tongjiazi_path,
            document=sources["tongjiazi"],
            fallback_dataset_id="tongjiazi",
            record_count=len(sources["tongjiazi"].get("records", [])),
        ),
    ]
    digest_material = canonical_json_bytes(
        [
            {
                "role": item["role"],
                "sha256": item["sha256"],
                "dataset_id": item["dataset_id"],
                "dataset_version": item["dataset_version"],
            }
            for item in inputs
        ]
    )
    package_digest = "sha256:" + sha256_bytes(digest_material)
    package_version = "pkg-" + package_digest.removeprefix("sha256:")[:16]

    records_by_kind = {
        "poetry": _build_poetry_records(sources["poetry"]),
        "lexicon": _build_lexicon_records(
            sources["lexicon_original"],
            sources["lexicon_curated"],
            sources["lexicon_evidence"],
            sources["tongjiazi"],
        ),
        "allusion": _build_allusion_records(sources["allusion"]),
    }
    all_ids = [
        record["id"]
        for records in records_by_kind.values()
        for record in records
    ]
    if len(all_ids) != len(set(all_ids)):
        raise IndexBuildError("索引记录 ID 发生重复")

    inverted = _build_inverted_index(records_by_kind, package_version)
    file_bytes: dict[str, bytes] = {}
    for kind in ("poetry", "lexicon", "allusion"):
        document = {
            "schema_version": SCHEMA_VERSION,
            "package_version": package_version,
            "kind": kind,
            "record_count": len(records_by_kind[kind]),
            "records": records_by_kind[kind],
        }
        file_bytes[f"records_{kind}.json"] = canonical_json_bytes(document)
    file_bytes["inverted_index.json"] = canonical_json_bytes(inverted)

    outputs = []
    for filename in (
        "records_poetry.json",
        "records_lexicon.json",
        "records_allusion.json",
        "inverted_index.json",
    ):
        content = file_bytes[filename]
        record_count = (
            len(records_by_kind[filename.removeprefix("records_").removesuffix(".json")])
            if filename.startswith("records_")
            else None
        )
        outputs.append(
            {
                "path": filename,
                "sha256": sha256_bytes(content),
                "bytes": len(content),
                "record_count": record_count,
            }
        )

    rhyme_records = sum(
        1
        for records in records_by_kind.values()
        for record in records
        if record["rhyme_groups"]
    )
    manifest = {
        "schema_version": SCHEMA_VERSION,
        "index_id": "gelv-poetry-lexicon-allusion-index",
        "package_version": package_version,
        "package_digest": package_digest,
        "inputs": inputs,
        "outputs": outputs,
        "stats": {
            "poetry_records": len(records_by_kind["poetry"]),
            "lexicon_records": len(records_by_kind["lexicon"]),
            "lexicon_original_records": sum(
                1
                for record in records_by_kind["lexicon"]
                if record["record_type"] == "lexicon_original_text"
            ),
            "lexicon_curated_definitions": sum(
                1
                for record in records_by_kind["lexicon"]
                if record["record_type"] == "lexicon_curated_definition"
            ),
            "tongjiazi_records": sum(
                1
                for record in records_by_kind["lexicon"]
                if record["record_type"] == "tongjiazi"
            ),
            "allusion_records": len(records_by_kind["allusion"]),
            "total_records": len(all_ids),
        },
        "inverted_index": inverted["postings"],
        "rhyme_coverage": {
            "records_with_rhyme": rhyme_records,
            "note": "仅索引源记录已有的 rhyme_group/rhyme/lines[].rhyme 字段；无韵部时不推断。",
        },
        "query_semantics": {
            "multiple_filters": "AND",
            "char": "规范化后的单字符精确匹配",
            "word": "倒排词项优先，长词回退为原文子串匹配",
            "rhyme": "韵部字段子串匹配",
            "meaning": "释义/典实文本词项优先，长词回退为子串匹配",
            "source": "source_id 精确匹配",
        },
    }
    file_bytes["index_manifest.json"] = canonical_json_bytes(manifest)
    return {
        "files": file_bytes,
        "manifest": manifest,
        "package_version": package_version,
        "package_digest": package_digest,
    }


def write_index(result: dict[str, Any], output_dir: Path) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    for filename, content in result["files"].items():
        (output_dir / filename).write_bytes(content)


def check_index(result: dict[str, Any], output_dir: Path) -> list[str]:
    problems: list[str] = []
    for filename, expected in result["files"].items():
        path = output_dir / filename
        if not path.exists():
            problems.append(f"缺少索引文件: {path}")
        elif path.read_bytes() != expected:
            problems.append(f"索引文件与重建结果不一致: {path}")
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(
        description="从诗词、词典、典故与通假字确定性构建检索索引。"
    )
    parser.add_argument("--out", type=Path, required=True, help="索引输出目录")
    parser.add_argument("--poetry", type=Path, default=DEFAULT_POETRY)
    parser.add_argument("--lexicon-original", type=Path, default=DEFAULT_LEXICON_ORIGINAL)
    parser.add_argument("--lexicon-curated", type=Path, default=DEFAULT_LEXICON_CURATED)
    parser.add_argument("--lexicon-evidence", type=Path, default=DEFAULT_LEXICON_EVIDENCE)
    parser.add_argument("--allusion", type=Path, default=DEFAULT_ALLUSION)
    parser.add_argument("--tongjiazi", type=Path, default=DEFAULT_TONGJIAZI)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写文件，检查 --out 下现有索引是否与确定性重建一致。",
    )
    args = parser.parse_args(argv)

    try:
        result = build_index(
            poetry_path=args.poetry.resolve(),
            lexicon_original_path=args.lexicon_original.resolve(),
            lexicon_curated_path=args.lexicon_curated.resolve(),
            lexicon_evidence_path=args.lexicon_evidence.resolve(),
            allusion_path=args.allusion.resolve(),
            tongjiazi_path=args.tongjiazi.resolve(),
        )
    except IndexBuildError as exc:
        print(f"失败: {exc}", file=sys.stderr)
        return 1

    output_dir = args.out.resolve()
    if args.check:
        problems = check_index(result, output_dir)
        if problems:
            for problem in problems:
                print(problem, file=sys.stderr)
            return 1
    else:
        write_index(result, output_dir)

    stats = result["manifest"]["stats"]
    print(
        f"索引{'检查通过' if args.check else '生成完成'}: "
        f"package_version={result['package_version']} "
        f"poetry={stats['poetry_records']} "
        f"lexicon={stats['lexicon_records']} "
        f"allusion={stats['allusion_records']} "
        f"total={stats['total_records']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
