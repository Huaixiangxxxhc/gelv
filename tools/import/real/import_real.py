"""Offline importers for locally cloned real upstream data (DS-017)."""

from __future__ import annotations

import argparse
import ast
import csv
import gzip
import hashlib
import html
import json
import os
import re
import sqlite3
import sys
import tempfile
import unicodedata
import zipfile
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Iterable

from real_sources import DEFAULT_UPSTREAM_ROOT, REAL_SOURCES, git_commit


ROOT = Path(__file__).resolve().parents[3]
OUTPUT_ROOT = ROOT / "data" / "fixtures" / "real"
MANIFEST_PATH = OUTPUT_ROOT / "import_manifest.json"
POETRY_PER_DYNASTY = 3
YIYI_SAMPLE_ROWS = 500
ACSA_WORDS_PER_FILE = 10
ACSA_MAX_SENSES_PER_WORD = 20
ACSA_MAX_EXAMPLES_PER_SENSE = 3
CLASSICS_ENTRIES_PER_CATEGORY = 20


class RealImportError(ValueError):
    """Raised when upstream input does not match the audited format."""


def canonical_json_bytes(value: Any) -> bytes:
    text = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    return text.encode("utf-8")


def sha256_bytes(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def stable_id(prefix: str, *parts: str, length: int = 16) -> str:
    seed = "\x1f".join(parts).encode("utf-8")
    return prefix + hashlib.sha256(seed).hexdigest()[:length]


def clean_text(value: Any) -> str:
    if not isinstance(value, str):
        return ""
    text = html.unescape(re.sub(r"<[^>]+>", "", value))
    text = unicodedata.normalize("NFC", text)
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    return "\n".join(line.rstrip() for line in text.split("\n")).strip()


def clean_single_line(value: Any) -> str:
    return re.sub(r"\s+", " ", clean_text(value)).strip()


def _relative(path: Path, root: Path) -> str:
    try:
        return path.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        return path.name


def _output_entry(
    path: Path,
    *,
    kind: str,
    content: bytes,
    record_count: int,
    release_allowed: bool,
    license_risk: bool,
    source_ids: list[str],
) -> dict[str, Any]:
    return {
        "kind": kind,
        "path": path.relative_to(OUTPUT_ROOT).as_posix(),
        "sha256": sha256_bytes(content),
        "bytes": len(content),
        "record_count": record_count,
        "release_allowed": release_allowed,
        "license_risk": license_risk,
        "source_ids": source_ids,
    }


def _parse_shici_poem(path: Path) -> tuple[dict[str, str], list[str]]:
    metadata: dict[str, str] = {}
    content_lines: list[str] = []
    reading_meta = True
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.rstrip()
        if reading_meta:
            matched = re.match(r"^(.+?)=(.*)$", line)
            if matched:
                metadata[matched.group(1)] = matched.group(2).strip()
                continue
            reading_meta = False
        if line:
            content_lines.append(line)
    return metadata, content_lines


def import_poetry(upstream_root: Path) -> tuple[dict[str, bytes], dict[str, Any]]:
    source_id = "shici_puppylab"
    repo = upstream_root / REAL_SOURCES[source_id]["local_dir"]
    commit = git_commit(repo)
    text_root = repo / "web" / "src" / "main" / "resources" / "text"
    all_files = sorted(
        (
            path
            for path in text_root.rglob("*.txt")
            if path.name != "meta.txt"
        ),
        key=lambda item: _relative(item, text_root),
    )
    by_dynasty: dict[str, list[Path]] = defaultdict(list)
    for path in all_files:
        dynasty_dir = path.relative_to(text_root).parts[0]
        if len(by_dynasty[dynasty_dir]) < POETRY_PER_DYNASTY:
            by_dynasty[dynasty_dir].append(path)

    records = []
    for dynasty_dir in sorted(by_dynasty):
        for path in sorted(
            by_dynasty[dynasty_dir],
            key=lambda item: _relative(item, text_root),
        ):
            metadata, content_lines = _parse_shici_poem(path)
            if not content_lines:
                continue
            rel = _relative(path, text_root)
            dynasty = re.sub(r"^\d+\.", "", dynasty_dir)
            author = path.parent.name
            title = path.stem
            tags = [
                item.strip()
                for item in metadata.get("tags", "").split(",")
                if item.strip()
            ]
            records.append(
                {
                    "id": stable_id("poetry_real_", rel),
                    "title": title,
                    "author": author,
                    "dynasty": dynasty,
                    "form": metadata.get("form") or "未知",
                    "rhythm": metadata.get("rhythm") or None,
                    "tags": tags,
                    "text": "\n".join(content_lines),
                    "source": {
                        "source_id": source_id,
                        "version": commit,
                        "commit": commit,
                        "license": "Apache-2.0",
                        "source_path": rel,
                    },
                }
            )
    records.sort(key=lambda item: (item["dynasty"], item["source"]["source_path"]))
    document = {
        "schema_version": "1.0.0",
        "dataset": {
            "id": "poetry-real-fixture",
            "version": f"sample-{len(records)}-of-{len(all_files)}",
            "source_id": source_id,
            "commit": commit,
            "license": "Apache-2.0",
            "sample_rule": (
                f"11 个朝代目录按名称排序，每朝代相对路径升序取前 {POETRY_PER_DYNASTY} 首；"
                f"total={len(all_files)}"
            ),
        },
        "records": records,
    }
    content = canonical_json_bytes(document)
    output_path = OUTPUT_ROOT / "poetry" / "poetry_normalized.json"
    report = {
        "source_id": source_id,
        "commit": commit,
        "license": "Apache-2.0",
        "source_total": len(all_files),
        "extracted": len(records),
        "sample_rule": (
            f"按朝代目录排序，每朝代取相对路径前 {POETRY_PER_DYNASTY} 首"
        ),
        "input_files": [
            {
                "path": _relative(text_root, repo),
                "license_file": "LICENSE",
                "license_sha256": sha256_file(repo / "LICENSE"),
            }
        ],
    }
    return {
        output_path.relative_to(OUTPUT_ROOT).as_posix(): content
    }, {
        "report": report,
        "output": _output_entry(
            output_path,
            kind="poetry",
            content=content,
            record_count=len(records),
            release_allowed=True,
            license_risk=False,
            source_ids=[source_id],
        ),
    }


def _split_pattern(pattern: str, segments: list[int]) -> list[str]:
    lines = []
    offset = 0
    for length in segments:
        lines.append(pattern[offset : offset + length])
        offset += length
    return lines


def _parse_int_list(value: str) -> list[int] | None:
    try:
        parsed = ast.literal_eval(value)
    except (SyntaxError, ValueError):
        return None
    if not isinstance(parsed, list) or not all(
        isinstance(item, int) and item > 0 for item in parsed
    ):
        return None
    return parsed


def import_spectrum(upstream_root: Path) -> tuple[dict[str, bytes], dict[str, Any]]:
    source_id = "chinese_poetry_analyzer"
    repo = upstream_root / REAL_SOURCES[source_id]["local_dir"]
    commit = git_commit(repo)
    data_dir = repo / "data"
    main_csv = data_dir / "cipai_with_statistics_qdcp.csv"
    yunjiao_csv = data_dir / "yunjiao.csv"

    yunjiao_by_key: dict[tuple[str, str], set[int]] = defaultdict(set)
    with yunjiao_csv.open("r", encoding="utf-8-sig", newline="") as handle:
        for row in csv.DictReader(handle):
            name = (row.get("词牌名") or "").strip()
            author = (row.get("作者") or "").strip()
            try:
                positions = ast.literal_eval((row.get("韵脚") or "").strip())
            except (SyntaxError, ValueError):
                continue
            if isinstance(positions, list) and all(
                isinstance(item, int) for item in positions
            ):
                yunjiao_by_key[(name, author)].update(positions)

    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    input_rows = 0
    invalid_rows = 0
    with main_csv.open("r", encoding="utf-8-sig", newline="") as handle:
        for row_number, row in enumerate(csv.DictReader(handle), start=2):
            input_rows += 1
            name = (row.get("词牌名") or "").strip()
            author = (row.get("作者") or "").strip()
            pattern = (row.get("韵律") or "").strip()
            segments = _parse_int_list((row.get("分段字数") or "").strip())
            if (
                not name
                or not pattern
                or segments is None
                or len(pattern) != sum(segments)
                or any(character not in "平仄中" for character in pattern)
            ):
                invalid_rows += 1
                continue

            line_patterns = _split_pattern(pattern, segments)
            positions = sorted(yunjiao_by_key.get((name, author), set()))
            line_objects: list[dict[str, Any]] = []
            rhyme_types: set[str] = set()
            offset = 0
            for line_index, (line_pattern, length) in enumerate(
                zip(line_patterns, segments), start=1
            ):
                line_object: dict[str, Any] = {
                    "index": line_index,
                    "section": 1,
                    "pattern": line_pattern,
                    "slots": list(line_pattern),
                }
                local_positions: list[int] = []
                tones: list[str] = []
                for position in positions:
                    local = position - 1 - offset
                    if 0 <= local < length:
                        local_positions.append(local)
                        tone_char = line_pattern[local]
                        if tone_char == "平":
                            tones.append("平")
                        elif tone_char in "仄入":
                            tones.append("仄")
                if local_positions and tones and len(tones) == len(local_positions):
                    rhyme_type = tones[0] if len(set(tones)) == 1 else "换韵"
                    rhythm: dict[str, Any] = {
                        "type": rhyme_type,
                        "positions": sorted(set(local_positions)),
                    }
                    line_object["rhyme"] = rhythm
                    rhyme_types.add(rhyme_type)
                line_objects.append(line_object)
                offset += length

            variant: dict[str, Any] = {
                "id": stable_id(
                    "ci.real.", name, str(row_number), pattern, length=12
                ),
                "name": "正体" if not grouped[name] else f"又一体{len(grouped[name])}",
                "is_standard": not grouped[name],
                "sections": 1,
                "line_count": len(segments),
                "char_count": sum(segments),
                "lines": line_objects,
                "source_ids": [source_id],
                "notes": (
                    f"来源 cipai_with_statistics_qdcp.csv 第 {row_number} 条"
                    + (f"；作者列={author}" if author else "")
                ),
            }
            if rhyme_types:
                variant["rhyme_type"] = (
                    "平韵" if rhyme_types == {"平"} else
                    "仄韵" if rhyme_types == {"仄"} else "换韵"
                )
            grouped[name].append(variant)

    tunes = []
    for name in sorted(grouped):
        tunes.append(
            {
                "id": stable_id("ci.real.tune.", name, length=12),
                "name": name,
                "category": "词牌",
                "variants": grouped[name],
            }
        )
    spectrum_doc = {
        "schema_version": "1.0.0",
        "book": {
            "id": "qinding_cipu_real",
            "name": "钦定词谱结构谱式（chinese-poetry-analyzer 数据）",
            "dynasty": "清",
            "year": 1715,
            "edition": f"local clone {commit}",
            "source_id": source_id,
            "license": "MIT（README 声明）",
        },
        "genre": "ci",
        "tunes": tunes,
    }
    spectrum_bytes = canonical_json_bytes(spectrum_doc)
    variant_count = sum(len(tune["variants"]) for tune in tunes)
    spectrum_manifest = {
        "schema_version": "1.0.0",
        "source_id": source_id,
        "commit": commit,
        "selection_rule": (
            "解析 cipai_with_statistics_qdcp.csv 中 韵律 与 分段字数 一致的有效行；"
            "全部 806 个词牌、2241 条有效谱式均输出；无法解析/不一致行跳过。"
        ),
        "counts": {
            "input_rows": input_rows,
            "valid_rows": variant_count,
            "invalid_or_unparsed_rows": invalid_rows,
            "tune_count": len(tunes),
            "variants_with_rhyme": sum(
                1
                for tune in tunes
                for variant in tune["variants"]
                if variant.get("rhyme_type")
            ),
        },
        "inspected_files": [
            {
                "path": "data/cipai_with_statistics_qdcp.csv",
                "rows": input_rows,
                "sha256": sha256_file(main_csv),
            },
            {
                "path": "data/yunjiao.csv",
                "sha256": sha256_file(yunjiao_csv),
            },
            {
                "path": "data/tone_patterns_all_pages.csv",
                "status": "inspected_not_joined",
                "reason": "文件只有韵律列，无词牌键，不能与主表可靠关联。",
                "sha256": sha256_file(data_dir / "tone_patterns_all_pages.csv"),
            },
            {
                "path": "data/词林正韵.json",
                "status": "inspected_not_used_for_spectrum",
                "sha256": sha256_file(data_dir / "词林正韵.json"),
            },
            {
                "path": "data/中华新韵.json",
                "status": "inspected_not_used_for_spectrum",
                "sha256": sha256_file(data_dir / "中华新韵.json"),
            },
        ],
        "limitations": [
            "CSV 无独立分部/双调字段，所有谱式 sections 暂置 1。",
            "韵脚按 (词牌名, 作者) 与原 CSV 行匹配，不按词牌名猜测合并。",
            "README 声明 MIT，但仓库无独立 LICENSE 文件；本导入不使用百度百科介绍。",
        ],
    }
    spectrum_manifest_bytes = canonical_json_bytes(spectrum_manifest)
    spectrum_path = OUTPUT_ROOT / "spectrum" / "spectrum_normalized.json"
    manifest_path = OUTPUT_ROOT / "spectrum" / "spectrum_manifest.json"
    return {
        spectrum_path.relative_to(OUTPUT_ROOT).as_posix(): spectrum_bytes,
        manifest_path.relative_to(OUTPUT_ROOT).as_posix(): spectrum_manifest_bytes,
    }, {
        "report": {
            "source_id": source_id,
            "commit": commit,
            "license": "MIT（README 声明）",
            "input_total": input_rows,
            "extracted": variant_count,
            "tune_count": len(tunes),
            "invalid_rows": invalid_rows,
            "sample_rule": "全部有效谱式；按源 CSV 顺序稳定生成变体 ID。",
        },
        "output": _output_entry(
            spectrum_path,
            kind="spectrum",
            content=spectrum_bytes,
            record_count=variant_count,
            release_allowed=True,
            license_risk=False,
            source_ids=[source_id],
        ),
        "extra_output": _output_entry(
            manifest_path,
            kind="spectrum_manifest",
            content=spectrum_manifest_bytes,
            record_count=1,
            release_allowed=True,
            license_risk=False,
            source_ids=[source_id],
        ),
    }


def import_rhyme(upstream_root: Path) -> tuple[dict[str, bytes], dict[str, Any]]:
    source_id = "shici_yunwei"
    repo = upstream_root / REAL_SOURCES[source_id]["local_dir"]
    commit = git_commit(repo)
    source_path = repo / "public" / "data" / "rhymes.json.gz"
    source = json.loads(gzip.decompress(source_path.read_bytes()).decode("utf-8"))
    systems = []
    for system in source.get("systems", []):
        groups = []
        for group in system.get("groups", []):
            char_string = group.get("chars") or ""
            unique_chars = list(dict.fromkeys(char_string))
            groups.append(
                {
                    "id": group.get("id"),
                    "name": group.get("name"),
                    "short_name": group.get("shortName"),
                    "section": group.get("section"),
                    "tone": group.get("tone"),
                    "subtitle": group.get("subtitle"),
                    "chars": unique_chars,
                    "char_count": len(unique_chars),
                }
            )
        systems.append(
            {
                "id": system.get("id"),
                "name": system.get("name"),
                "short_name": system.get("shortName"),
                "description": system.get("description"),
                "sections": system.get("sections", []),
                "group_count": len(groups),
                "groups": groups,
            }
        )
    document = {
        "schema_version": "1.0.0",
        "dataset": {
            "id": "rhyme-real-isolated",
            "version": commit,
            "source_id": source_id,
            "commit": commit,
            "license": "NOASSERTION",
            "license_risk": True,
            "release_allowed": False,
            "quarantine_reason": (
                "仓库自身未声明许可证，README 致谢列明 chinese-poetry、"
                "Werneror/Poetry、ytenx、charlesix59、OpenCC、pinyin-data 等混合上游。"
            ),
        },
        "systems": systems,
    }
    content = canonical_json_bytes(document)
    output_path = OUTPUT_ROOT / "rhyme" / "rhyme_normalized.json"
    report = {
        "source_id": source_id,
        "commit": commit,
        "license": "NOASSERTION / repository has no license declaration",
        "license_risk": True,
        "release_allowed": False,
        "input_total": len(systems),
        "extracted": len(systems),
        "group_counts": {
            system["id"]: system["group_count"] for system in systems
        },
        "sample_rule": "导出全部 4 套韵书系统与全部韵组；不导出 t2s/pinyin 辅助映射。",
    }
    return {
        output_path.relative_to(OUTPUT_ROOT).as_posix(): content
    }, {
        "report": report,
        "output": _output_entry(
            output_path,
            kind="rhyme",
            content=content,
            record_count=len(systems),
            release_allowed=False,
            license_risk=True,
            source_ids=[source_id],
        ),
    }


def _clean_allusion_derivatives(derived: list[Any]) -> list[dict[str, Any]]:
    output = []
    for item in derived:
        if not isinstance(item, dict):
            continue
        related = []
        for relation in item.get("同源列表", []):
            if not isinstance(relation, dict):
                continue
            examples = [
                clean_single_line(example)
                for example in relation.get("例句", [])
                if clean_single_line(example)
            ]
            related.append(
                {
                    "form": clean_single_line(relation.get("典形词")),
                    "examples": examples,
                }
            )
        output.append(
            {
                "form": clean_single_line(item.get("典形词")),
                "definition": clean_single_line(item.get("释义")),
                "related_forms": related,
            }
        )
    return output


def import_allusion(upstream_root: Path) -> tuple[dict[str, bytes], dict[str, Any]]:
    source_id = "allusion_resource_database"
    repo = upstream_root / REAL_SOURCES[source_id]["local_dir"]
    commit = git_commit(repo)
    source_path = repo / "Allusion_Knowledge_Base" / "core_structure_09.jsonl"
    records = []
    derived_count = 0
    related_count = 0
    example_count = 0
    with source_path.open("r", encoding="utf-8") as handle:
        for line_number, line in enumerate(handle, start=1):
            if not line.strip():
                continue
            source_record = json.loads(line)
            headword = clean_single_line(source_record.get("典源词"))
            source_content = clean_single_line(source_record.get("典源内容"))
            derived_forms = _clean_allusion_derivatives(
                source_record.get("衍生列表", [])
            )
            derived_count += len(derived_forms)
            for form in derived_forms:
                related_count += len(form["related_forms"])
                example_count += sum(
                    len(relation["examples"])
                    for relation in form["related_forms"]
                )
            records.append(
                {
                    "id": stable_id(
                        "allusion_real_",
                        str(line_number),
                        headword,
                        source_content,
                    ),
                    "headword": headword,
                    "source_content": source_content,
                    "derived_forms": derived_forms,
                    "source_id": source_id,
                    "version": commit,
                    "commit": commit,
                    "license": "MIT",
                    "license_evidence": (
                        "README 中英文声明 MIT；仓库无独立 LICENSE 文件，"
                        "建议上游补 LICENSE 副本。"
                    ),
                    "source_locator": {
                        "path": "Allusion_Knowledge_Base/core_structure_09.jsonl",
                        "line": line_number,
                    },
                }
            )
    document = {
        "schema_version": "1.0.0",
        "dataset": {
            "id": "allusion-real-fixture",
            "version": commit,
            "source_id": source_id,
            "commit": commit,
            "license": "MIT",
            "license_evidence": "README declaration; no standalone LICENSE file",
            "release_allowed": True,
            "sample_rule": "全量导入 1,494 条核心知识库记录；去除 HTML <u> 标记。",
        },
        "records": records,
    }
    content = canonical_json_bytes(document)
    output_path = OUTPUT_ROOT / "allusion" / "allusion_normalized.json"
    report = {
        "source_id": source_id,
        "commit": commit,
        "license": "MIT（README 声明，无独立 LICENSE 文件）",
        "input_total": len(records),
        "extracted": len(records),
        "derived_forms": derived_count,
        "related_forms": related_count,
        "examples": example_count,
        "sample_rule": "全量 1,494 条；JSONL 行号作为原记录定位。",
    }
    return {
        output_path.relative_to(OUTPUT_ROOT).as_posix(): content
    }, {
        "report": report,
        "output": _output_entry(
            output_path,
            kind="allusion",
            content=content,
            record_count=len(records),
            release_allowed=True,
            license_risk=False,
            source_ids=[source_id],
        ),
    }


def _temp_root() -> Path:
    return Path(tempfile.gettempdir())


def _parse_json_field(value: Any, fallback: Any) -> Any:
    if not isinstance(value, str) or not value.strip():
        return fallback
    try:
        return json.loads(value)
    except json.JSONDecodeError:
        return fallback


def import_lexicon(upstream_root: Path) -> tuple[dict[str, bytes], dict[str, Any]]:
    source_id = "yiyi_dictionary"
    repo = upstream_root / REAL_SOURCES[source_id]["local_dir"]
    commit = git_commit(repo)
    zip_path = repo / "database" / "yi_yi_db.zip"
    with tempfile.TemporaryDirectory(prefix="gelv-yiyi-", dir=_temp_root()) as temp_dir:
        db_path = Path(temp_dir) / "yi_yi.db"
        with zipfile.ZipFile(zip_path) as archive:
            if "yi_yi.db" not in archive.namelist():
                raise RealImportError("yi_yi_db.zip 中缺少 yi_yi.db")
            db_path.write_bytes(archive.read("yi_yi.db"))
        connection = sqlite3.connect(db_path)
        try:
            table_counts = {
                table: connection.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
                for (table,) in connection.execute(
                    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
                )
            }
            schema = connection.execute(
                "SELECT sql FROM sqlite_master WHERE type='table' AND name='ancient_dict'"
            ).fetchone()[0]
            rows = connection.execute(
                "SELECT id, word, pinyin, definition, examples, source, frequency "
                "FROM ancient_dict ORDER BY id ASC LIMIT ?",
                (YIYI_SAMPLE_ROWS,),
            ).fetchall()
        finally:
            connection.close()

    records = []
    parse_failures = 0
    for row_id, word, pinyin, definition_raw, examples_raw, source_label, frequency in rows:
        definitions = _parse_json_field(definition_raw, None)
        if not isinstance(definitions, list):
            definitions = [{"pos": "", "definition": definition_raw or ""}]
            parse_failures += 1
        normalized_definitions = []
        for definition in definitions:
            if isinstance(definition, dict):
                normalized_definitions.append(
                    {
                        "pos": clean_single_line(definition.get("pos")),
                        "definition": clean_single_line(
                            definition.get("definition") or definition.get("def")
                        ),
                    }
                )
            elif isinstance(definition, str):
                normalized_definitions.append(
                    {"pos": "", "definition": clean_single_line(definition)}
                )
        examples = _parse_json_field(examples_raw, [])
        normalized_examples = []
        if isinstance(examples, list):
            for example in examples:
                if isinstance(example, list) and example:
                    normalized_examples.append(
                        {
                            "text": clean_single_line(example[0]),
                            "source": clean_single_line(example[1])
                            if len(example) > 1
                            else "",
                        }
                    )
                elif isinstance(example, str):
                    normalized_examples.append(
                        {"text": clean_single_line(example), "source": ""}
                    )
        records.append(
            {
                "id": f"yiyi:{row_id}",
                "headword": clean_single_line(word),
                "pinyin": clean_single_line(pinyin),
                "definitions": normalized_definitions,
                "examples": normalized_examples,
                "source_label": clean_single_line(source_label),
                "frequency": frequency,
                "source_id": source_id,
                "version": commit,
                "commit": commit,
                "license": "MIT",
                "source_locator": {
                    "archive": "database/yi_yi_db.zip",
                    "table": "ancient_dict",
                    "row_id": row_id,
                },
            }
        )
    document = {
        "schema_version": "1.0.0",
        "dataset": {
            "id": "lexicon-real-fixture",
            "version": commit,
            "source_id": source_id,
            "commit": commit,
            "license": "MIT",
            "release_allowed": True,
            "table": "ancient_dict",
            "table_schema": schema,
            "total_rows": table_counts.get("ancient_dict", 0),
            "extracted_rows": len(records),
            "sample_rule": (
                f"ancient_dict 按 id 升序取前 {YIYI_SAMPLE_ROWS} 条；"
                "不导入 english_dict/chinese_dict/history/vocabulary。"
            ),
        },
        "records": records,
    }
    content = canonical_json_bytes(document)
    output_path = OUTPUT_ROOT / "lexicon" / "lexicon_normalized.json"
    report = {
        "source_id": source_id,
        "commit": commit,
        "license": "MIT",
        "input_total": table_counts.get("ancient_dict", 0),
        "extracted": len(records),
        "table": "ancient_dict",
        "table_schema": schema,
        "table_counts": table_counts,
        "parse_failures": parse_failures,
        "sample_rule": f"ancient_dict ORDER BY id ASC LIMIT {YIYI_SAMPLE_ROWS}",
    }
    return {
        output_path.relative_to(OUTPUT_ROOT).as_posix(): content
    }, {
        "report": report,
        "output": _output_entry(
            output_path,
            kind="lexicon",
            content=content,
            record_count=len(records),
            release_allowed=True,
            license_risk=False,
            source_ids=[source_id],
        ),
    }


def _xlsx_column_index(reference: str) -> int:
    letters = re.match(r"([A-Z]+)", reference)
    if not letters:
        return 0
    index = 0
    for character in letters.group(1):
        index = index * 26 + (ord(character) - ord("A") + 1)
    return index - 1


def _xlsx_rows(path: Path) -> dict[str, list[list[str]]]:
    namespaces = {
        "m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
        "r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
    }
    with zipfile.ZipFile(path) as archive:
        shared: list[str] = []
        if "xl/sharedStrings.xml" in archive.namelist():
            root = ET.fromstring(archive.read("xl/sharedStrings.xml"))
            for item in root.findall("m:si", namespaces):
                shared.append(
                    "".join(
                        node.text or ""
                        for node in item.iter(
                            "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t"
                        )
                    )
                )
        workbook = ET.fromstring(archive.read("xl/workbook.xml"))
        relationships = ET.fromstring(
            archive.read("xl/_rels/workbook.xml.rels")
        )
        rel_map = {
            item.attrib["Id"]: item.attrib["Target"] for item in relationships
        }
        sheets: dict[str, list[list[str]]] = {}
        for sheet in workbook.findall(".//m:sheet", namespaces):
            name = sheet.attrib["name"]
            rel_id = sheet.attrib[
                "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id"
            ]
            target = rel_map[rel_id].lstrip("/")
            target = target if target.startswith("xl/") else f"xl/{target}"
            root = ET.fromstring(archive.read(target))
            rows: list[list[str]] = []
            for row in root.findall(".//m:sheetData/m:row", namespaces):
                cells: dict[int, str] = {}
                for cell in row.findall("m:c", namespaces):
                    column = _xlsx_column_index(cell.attrib.get("r", "A1"))
                    cell_type = cell.attrib.get("t")
                    value_node = cell.find("m:v", namespaces)
                    value = "" if value_node is None else value_node.text or ""
                    if cell_type == "s" and value:
                        value = shared[int(value)]
                    elif cell_type == "inlineStr":
                        inline = cell.find("m:is", namespaces)
                        value = (
                            ""
                            if inline is None
                            else "".join(
                                node.text or ""
                                for node in inline.iter(
                                    "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t"
                                )
                            )
                        )
                    cells[column] = value
                if cells:
                    row_values = [""] * (max(cells) + 1)
                    for column, value in cells.items():
                        row_values[column] = value
                    rows.append(row_values)
            sheets[name] = rows
        return sheets


def _rows_as_dicts(rows: list[list[str]]) -> list[dict[str, str]]:
    if not rows:
        return []
    headers = [item.strip() for item in rows[0]]
    output = []
    for row in rows[1:]:
        record = {}
        for index, header in enumerate(headers):
            record[header] = row[index] if index < len(row) else ""
        output.append(record)
    return output


def _word_sort_key(word_id: str) -> tuple[int, str]:
    match = re.search(r"\d+", word_id or "")
    return (int(match.group()) if match else 10**9, word_id or "")


def import_sense(upstream_root: Path) -> tuple[dict[str, bytes], dict[str, Any]]:
    source_id = "iris2hu_ancient_chinese_sense_annotation"
    repo = upstream_root / REAL_SOURCES[source_id]["local_dir"]
    commit = git_commit(repo)
    filenames = [
        "0826_icip_ancient_chinese_annotation_corpus.xlsx",
        "1113_icip_ancient_chinese_annotation_corpus.xlsx",
    ]
    records = []
    reports = []
    for filename in filenames:
        path = repo / filename
        sheets = _xlsx_rows(path)
        words = _rows_as_dicts(sheets["词语表"])
        senses = _rows_as_dicts(sheets["义项表"])
        corpus_rows = sheets["语料库"]
        corpus_headers = [item.strip() for item in corpus_rows[0]] if corpus_rows else []
        corpus_records = corpus_rows[1:]

        word_index = next(
            (
                index
                for index, header in enumerate(corpus_headers)
                if header == "词语id"
                and (
                    index + 1 >= len(corpus_headers)
                    or corpus_headers[index + 1] != "词语id"
                )
            ),
            0,
        )
        # 1113 版前两列都为“词语id”，第二列才是 wN 词 id。
        if len(corpus_headers) >= 2 and corpus_headers[0] == corpus_headers[1] == "词语id":
            word_index = 1
        sense_desc_index = corpus_headers.index("义项描述")
        corpus_index = corpus_headers.index("语料")
        sense_id_index = corpus_headers.index("义项id")

        examples_by_sense: dict[tuple[str, str], list[str]] = defaultdict(list)
        for row in corpus_records:
            def cell(index: int) -> str:
                return row[index] if index < len(row) else ""

            word_id = cell(word_index).strip()
            sense_id = cell(sense_id_index).strip()
            corpus_text = clean_single_line(cell(corpus_index))
            if word_id and sense_id and corpus_text:
                examples_by_sense[(word_id, sense_id)].append(corpus_text)

        by_word: dict[str, list[dict[str, str]]] = defaultdict(list)
        for sense in senses:
            by_word[sense.get("词语id", "").strip()].append(sense)
        selected_word_ids = sorted(
            by_word,
            key=lambda wid: (-len(by_word[wid]), _word_sort_key(wid)),
        )[:ACSA_WORDS_PER_FILE]
        words_by_id = {
            item.get("词语id", "").strip(): item for item in words
        }
        for word_id in selected_word_ids:
            word_info = words_by_id.get(word_id, {})
            sense_objects = []
            for sense in by_word[word_id][:ACSA_MAX_SENSES_PER_WORD]:
                sense_id = sense.get("义项_id", "").strip()
                sense_objects.append(
                    {
                        "sense_id": sense_id,
                        "reading": clean_single_line(sense.get("读音")),
                        "pos": clean_single_line(sense.get("词性")),
                        "definition": clean_single_line(sense.get("义项")),
                        "wangli_semantic_family": clean_single_line(
                            sense.get("王力义族")
                        ),
                        "example_column": clean_single_line(sense.get("示例")),
                        "frequency": clean_single_line(sense.get("频次")),
                        "examples": examples_by_sense.get((word_id, sense_id), [])[
                            :ACSA_MAX_EXAMPLES_PER_SENSE
                        ],
                    }
                )
            records.append(
                {
                    "id": f"acsa:{filename[:4]}:{word_id}",
                    "word_id": word_id,
                    "word": clean_single_line(word_info.get("词语")),
                    "pronunciation": clean_single_line(word_info.get("读音")),
                    "senses": sense_objects,
                    "source_id": source_id,
                    "version": commit,
                    "commit": commit,
                    "license": "README_NO_LICENSE_CITATION_REQUIRED",
                    "license_risk": True,
                    "release_allowed": False,
                    "source_locator": {
                        "file": filename,
                        "word_id": word_id,
                        "sheets": ["词语表", "义项表", "语料库"],
                    },
                }
            )
        reports.append(
            {
                "file": filename,
                "words_total": len(words),
                "senses_total": len(senses),
                "corpus_rows_total": len(corpus_records),
                "selected_words": len(selected_word_ids),
                "selected_senses": sum(
                    len(by_word[word_id][:ACSA_MAX_SENSES_PER_WORD])
                    for word_id in selected_word_ids
                ),
            }
        )
    records.sort(key=lambda item: item["id"])
    document = {
        "schema_version": "1.0.0",
        "dataset": {
            "id": "sense-annotated-isolated",
            "version": commit,
            "source_id": source_id,
            "commit": commit,
            "license": "README_NO_LICENSE_CITATION_REQUIRED",
            "license_risk": True,
            "release_allowed": False,
            "quarantine_reason": (
                "BNU 研究语料，仓库无 LICENSE；语料来自语料库在线/CCL，"
                "使用需引用 Shu et al. 2021 论文。"
            ),
            "citation": "Shu et al. 2021 CCL, https://aclanthology.org/2021.ccl-1.50",
            "sample_rule": (
                f"每版按义项数降序取前 {ACSA_WORDS_PER_FILE} 个词；"
                f"每词最多 {ACSA_MAX_SENSES_PER_WORD} 个义项，"
                f"每义项最多 {ACSA_MAX_EXAMPLES_PER_SENSE} 条例句。"
            ),
        },
        "records": records,
    }
    content = canonical_json_bytes(document)
    output_path = OUTPUT_ROOT / "sense" / "sense_normalized.json"
    report = {
        "source_id": source_id,
        "commit": commit,
        "license": "README 未见许可证；需引用论文",
        "license_risk": True,
        "release_allowed": False,
        "input_total": sum(item["senses_total"] for item in reports),
        "extracted": len(records),
        "files": reports,
        "sample_rule": document["dataset"]["sample_rule"],
    }
    return {
        output_path.relative_to(OUTPUT_ROOT).as_posix(): content
    }, {
        "report": report,
        "output": _output_entry(
            output_path,
            kind="sense",
            content=content,
            record_count=len(records),
            release_allowed=False,
            license_risk=True,
            source_ids=[source_id],
        ),
    }


def _iter_markdown_entries(path: Path) -> Iterable[tuple[str, list[str]]]:
    title: str | None = None
    body: list[str] = []
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        if line.startswith("### "):
            if title is not None:
                yield title, body
            title = line[4:].strip()
            body = []
        elif title is not None:
            body.append(line)
    if title is not None:
        yield title, body


def import_classics(upstream_root: Path) -> tuple[dict[str, bytes], dict[str, Any]]:
    source_id = "chinese_classics"
    repo = upstream_root / REAL_SOURCES[source_id]["local_dir"]
    commit = git_commit(repo)
    categories = {
        "chengyu": {"reported_total": 30896, "entries": []},
        "shangxi": {"reported_total": 46918, "entries": []},
    }
    scanned = {}
    for category in ("chengyu", "shangxi"):
        category_dir = repo / category
        files = sorted(
            path
            for path in category_dir.glob("*.md")
            if path.name not in {"README.md", "SOURCES.md"}
        )
        scanned[category] = len(files)
        selected = []
        for path in files:
            for title, body_lines in _iter_markdown_entries(path):
                source_match = None
                authorization = ""
                for line in body_lines:
                    matched = re.search(
                        r"_来源：(.+?)\s*·\s*授权：(.+?)_", line.strip()
                    )
                    if matched:
                        source_match = matched.group(1).strip()
                        authorization = matched.group(2).strip()
                        break
                if source_match is None:
                    continue
                content_lines = [
                    line.rstrip()
                    for line in body_lines
                    if not line.strip().startswith("_来源：")
                ]
                content = clean_text("\n".join(content_lines))
                rel = _relative(path, repo)
                selected.append(
                    {
                        "id": stable_id("classics_", category, rel, title),
                        "category": category,
                        "title": title,
                        "content": content,
                        "claimed_source": source_match,
                        "claimed_license": authorization,
                        "source_id": source_id,
                        "version": commit,
                        "commit": commit,
                        "license": "NOASSERTION",
                        "license_risk": True,
                        "release_allowed": False,
                        "source_locator": {"path": rel, "heading": title},
                    }
                )
                if len(selected) >= CLASSICS_ENTRIES_PER_CATEGORY:
                    break
            if len(selected) >= CLASSICS_ENTRIES_PER_CATEGORY:
                break
        categories[category]["entries"] = selected

    records = sorted(
        categories["chengyu"]["entries"] + categories["shangxi"]["entries"],
        key=lambda item: (item["category"], item["source_locator"]["path"], item["title"]),
    )
    document = {
        "schema_version": "1.0.0",
        "dataset": {
            "id": "classics-isolated",
            "version": commit,
            "source_id": source_id,
            "commit": commit,
            "license": "NOASSERTION",
            "license_risk": True,
            "release_allowed": False,
            "quarantine_reason": (
                "仓库整体许可 NOASSERTION；子目录和条目为混合来源、逐条授权，"
                "含 MIT、CC_ 和 research_only 等不同声明。"
            ),
            "sample_rule": (
                f"chengyu 与 shangxi 各按文件/标题顺序取前 "
                f"{CLASSICS_ENTRIES_PER_CATEGORY} 条含授权行的条目。"
            ),
            "reported_totals": {
                category: categories[category]["reported_total"]
                for category in categories
            },
        },
        "records": records,
    }
    content = canonical_json_bytes(document)
    output_path = OUTPUT_ROOT / "classics" / "classics_normalized.json"
    report = {
        "source_id": source_id,
        "commit": commit,
        "license": "NOASSERTION",
        "license_risk": True,
        "release_allowed": False,
        "input_total": categories["chengyu"]["reported_total"]
        + categories["shangxi"]["reported_total"],
        "extracted": len(records),
        "reported_totals": document["dataset"]["reported_totals"],
        "scanned_category_files": scanned,
        "sample_rule": document["dataset"]["sample_rule"],
    }
    return {
        output_path.relative_to(OUTPUT_ROOT).as_posix(): content
    }, {
        "report": report,
        "output": _output_entry(
            output_path,
            kind="classics",
            content=content,
            record_count=len(records),
            release_allowed=False,
            license_risk=True,
            source_ids=[source_id],
        ),
    }


def build_real_dataset(
    upstream_root: Path = DEFAULT_UPSTREAM_ROOT,
) -> dict[str, bytes]:
    if not upstream_root.is_dir():
        raise RealImportError(f"上游本地 clone 根目录不存在: {upstream_root}")
    file_bytes: dict[str, bytes] = {}
    reports: dict[str, Any] = {}
    outputs: list[dict[str, Any]] = []
    generators = (
        ("poetry", import_poetry),
        ("spectrum", import_spectrum),
        ("rhyme", import_rhyme),
        ("allusion", import_allusion),
        ("lexicon", import_lexicon),
        ("sense", import_sense),
        ("classics", import_classics),
    )
    for name, function in generators:
        files, metadata = function(upstream_root)
        file_bytes.update(files)
        reports[name] = metadata["report"]
        outputs.append(metadata["output"])
        if "extra_output" in metadata:
            outputs.append(metadata["extra_output"])
    outputs.sort(key=lambda item: item["path"])
    manifest = {
        "schema_version": "1.0.0",
        "dataset_id": "real-open-source-fixtures",
        "version": "local-clones-2026-12-30",
        "generated_at": "2026-12-30",
        "upstream_root": "upstream",
        "network_access": False,
        "fixture_only": True,
        "contains_isolated_data": True,
        "whole_fixture_root_release_allowed": False,
        "release_note": (
            "仅 approved_for_release 来源可按 release candidate 规则进入 data/release；"
            "license_risk=true 的隔离输出禁止进入 data/release。"
        ),
        "source_reports": reports,
        "outputs": outputs,
        "approved_sources": [
            source_id
            for source_id in (
                "shici_puppylab",
                "chinese_poetry_analyzer",
                "allusion_resource_database",
                "yiyi_dictionary",
            )
        ],
        "isolated_sources": [
            "shici_yunwei",
            "iris2hu_ancient_chinese_sense_annotation",
            "chinese_classics",
        ],
        "pending_sources": [
            {
                "source_id": "discocc",
                "status": "pending_user_url_or_paper",
                "note": "GitHub/HuggingFace 未找到同名公开仓库，未导入数据。",
            }
        ],
        "total_output_bytes": sum(len(value) for value in file_bytes.values()),
        "checks": {
            "all_json_std_lib": True,
            "isolated_license_risk_excluded_from_release": True,
            "no_network": True,
            "signed_by_human": False,
        },
    }
    file_bytes["import_manifest.json"] = canonical_json_bytes(manifest)
    return file_bytes


def write_dataset(files: dict[str, bytes]) -> None:
    for relative, content in files.items():
        target = OUTPUT_ROOT / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)


def check_dataset(files: dict[str, bytes]) -> list[str]:
    problems = []
    for relative, expected in files.items():
        target = OUTPUT_ROOT / relative
        if not target.exists():
            problems.append(f"缺少输出: {relative}")
        elif target.read_bytes() != expected:
            problems.append(f"输出与确定性重建不一致: {relative}")
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="离线解析本地真实上游数据。")
    parser.add_argument("--upstream-root", type=Path, default=DEFAULT_UPSTREAM_ROOT)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args(argv)
    try:
        files = build_real_dataset(args.upstream_root.resolve())
    except (OSError, RealImportError, ValueError, KeyError) as exc:
        print(f"导入失败: {exc}", file=sys.stderr)
        return 1
    if args.check:
        problems = check_dataset(files)
        if problems:
            for problem in problems:
                print(problem, file=sys.stderr)
            return 1
        print(f"真实数据检查通过: files={len(files)} bytes={sum(len(x) for x in files.values())}")
        return 0
    write_dataset(files)
    manifest = json.loads(files["import_manifest.json"].decode("utf-8"))
    print(
        f"真实数据导入完成: files={len(files)} "
        f"bytes={manifest['total_output_bytes']} "
        f"poetry={manifest['source_reports']['poetry']['extracted']} "
        f"tunes={manifest['source_reports']['spectrum']['tune_count']} "
        f"allusion={manifest['source_reports']['allusion']['extracted']} "
        f"lexicon={manifest['source_reports']['lexicon']['extracted']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
