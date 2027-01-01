"""Offline lexicon fixture importer with strict original/curated layer isolation."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import unicodedata
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[3]
REGISTRY_PATH = ROOT / "data" / "sources" / "registry.json"
FIXTURE_DIR = ROOT / "data" / "fixtures" / "lexicon"
WIKISOURCE_FIXTURE = FIXTURE_DIR / "zh_wikisource_fixture.json"
WIKTIONARY_FIXTURE = FIXTURE_DIR / "zh_wiktionary_fixture.json"
ORIGINAL_OUTPUT = FIXTURE_DIR / "lexicon_original_layer.json"
CURATED_OUTPUT = FIXTURE_DIR / "lexicon_curated_layer.json"
EVIDENCE_OUTPUT = FIXTURE_DIR / "lexicon_evidence.json"
MANIFEST_OUTPUT = FIXTURE_DIR / "lexicon_import_manifest.json"

SCHEMA_VERSION = "1.0.0"
EXPECTED_LICENSE_ID = "CC-BY-SA-4.0"
EXPECTED_LICENSE_URL = "https://creativecommons.org/licenses/by-sa/4.0/"
EVIDENCE_SCHEMA_ID = "https://schemas.gelv.local/ai/evidence.schema.json"
QUOTE_LIMIT = 800
REVIEW_NOTE = "整理释义层：本地夹具，发布前须人工复核并遵守 CC BY-SA 4.0 相同方式共享义务。"


class LexiconImportError(ValueError):
    """Raised when an input fixture or generated record violates the contract."""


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


def relative_posix(path: Path, root: Path = ROOT) -> str:
    try:
        return path.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        return path.resolve().as_posix()


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise LexiconImportError(f"无法读取 JSON {path}: {exc}") from exc


def require_nonempty_string(value: Any, field: str, context: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise LexiconImportError(f"{context}: {field} 必须是非空字符串")
    if "\x00" in value:
        raise LexiconImportError(f"{context}: {field} 不得包含 NUL 字符")
    return value


def normalize_text(value: Any, field: str, context: str) -> str:
    text = require_nonempty_string(value, field, context)
    text = unicodedata.normalize("NFC", text)
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    text = "\n".join(line.rstrip() for line in text.split("\n")).strip("\n")
    if not text.strip():
        raise LexiconImportError(f"{context}: {field} 规范化后为空")
    return text


def stable_id(prefix: str, *parts: str) -> str:
    seed = "\x1f".join(parts).encode("utf-8")
    return prefix + hashlib.sha256(seed).hexdigest()[:20]


def _registry_sources(registry_path: Path) -> dict[str, dict[str, Any]]:
    registry = load_json(registry_path)
    entries = registry.get("sources")
    if not isinstance(entries, list):
        raise LexiconImportError("来源登记表缺少 sources 数组")
    return {entry["source_id"]: entry for entry in entries}


def _validate_fixture_header(
    document: dict[str, Any],
    *,
    expected_source_id: str,
    registry_entry: dict[str, Any],
    context: str,
) -> dict[str, Any]:
    if document.get("fixture_only") is not True:
        raise LexiconImportError(f"{context}: 必须显式标记 fixture_only=true")
    snapshot = document.get("snapshot")
    if not isinstance(snapshot, dict):
        raise LexiconImportError(f"{context}: 缺少 snapshot 对象")
    if snapshot.get("source_id") != expected_source_id:
        raise LexiconImportError(
            f"{context}: source_id 应为 {expected_source_id!r}，实际为 {snapshot.get('source_id')!r}"
        )
    license_id = require_nonempty_string(
        snapshot.get("license_id"), "snapshot.license_id", context
    )
    license_url = require_nonempty_string(
        snapshot.get("license_url"), "snapshot.license_url", context
    )
    registry_license = registry_entry["license"]
    if license_id != registry_license["id"] or license_id != EXPECTED_LICENSE_ID:
        raise LexiconImportError(
            f"{context}: 许可证 {license_id!r} 与登记表或 CC BY-SA 隔离要求不一致"
        )
    if license_url != registry_license["url"] or license_url != EXPECTED_LICENSE_URL:
        raise LexiconImportError(f"{context}: 许可证 URL 与登记表不一致")

    require_nonempty_string(snapshot.get("version"), "snapshot.version", context)
    require_nonempty_string(
        snapshot.get("retrieved_at"), "snapshot.retrieved_at", context
    )
    return snapshot


def _make_evidence(
    *,
    evidence_id: str,
    source_id: str,
    title: str,
    author: str,
    version: str,
    url: str,
    license_id: str,
    snapshot: str,
    quote: str,
    retrieved_at: str,
    locator: str,
) -> dict[str, Any]:
    quote_chars = len(quote)
    if quote_chars < 1 or quote_chars > QUOTE_LIMIT:
        raise LexiconImportError(
            f"{evidence_id}: quote 长度 {quote_chars} 超出 1..{QUOTE_LIMIT}"
        )
    if not re.match(r"^https://", url):
        raise LexiconImportError(f"{evidence_id}: url 必须为 https URL")
    return {
        "evidence_id": evidence_id,
        "source_id": source_id,
        "title": title,
        "author": author,
        "version": version,
        "url": url,
        "license": license_id,
        "snapshot": snapshot,
        "quote": quote,
        "quote_chars": quote_chars,
        "quote_limit": QUOTE_LIMIT,
        "retrieved_at": retrieved_at,
        "trust": "untrusted_external",
        "trust_level": "untrusted",
        "untrusted": True,
        "instruction_isolation": True,
        "citation_range": {
            "start": 0,
            "end": quote_chars,
            "unit": "char",
            "locator": locator,
        },
    }


def _validate_pos(value: Any, context: str) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list) or any(
        not isinstance(item, str) or not item.strip() for item in value
    ):
        raise LexiconImportError(f"{context}: pos 必须是非空字符串数组")
    return list(value)


def generate_lexicon_dataset(
    *,
    wikisource_path: Path = WIKISOURCE_FIXTURE,
    wiktionary_path: Path = WIKTIONARY_FIXTURE,
    registry_path: Path = REGISTRY_PATH,
    original_output: Path = ORIGINAL_OUTPUT,
    curated_output: Path = CURATED_OUTPUT,
    evidence_output: Path = EVIDENCE_OUTPUT,
    manifest_output: Path = MANIFEST_OUTPUT,
    root: Path = ROOT,
) -> dict[str, Any]:
    registry_sources = _registry_sources(registry_path)
    for source_id in ("zh_wikisource", "zh_wiktionary"):
        if source_id not in registry_sources:
            raise LexiconImportError(f"来源登记表缺少 {source_id}")
        if registry_sources[source_id]["license"]["id"] != EXPECTED_LICENSE_ID:
            raise LexiconImportError(f"{source_id}: 登记许可证不是 CC-BY-SA-4.0")

    ws_doc = load_json(wikisource_path)
    wt_doc = load_json(wiktionary_path)
    if not isinstance(ws_doc, dict) or not isinstance(wt_doc, dict):
        raise LexiconImportError("两个夹具顶层都必须是对象")

    ws_snapshot = _validate_fixture_header(
        ws_doc,
        expected_source_id="zh_wikisource",
        registry_entry=registry_sources["zh_wikisource"],
        context="zh_wikisource",
    )
    wt_snapshot = _validate_fixture_header(
        wt_doc,
        expected_source_id="zh_wiktionary",
        registry_entry=registry_sources["zh_wiktionary"],
        context="zh_wiktionary",
    )
    if ws_snapshot["version"] != wt_snapshot["version"]:
        raise LexiconImportError(
            f"两个夹具版本不一致: {ws_snapshot['version']!r} / {wt_snapshot['version']!r}"
        )
    dataset_version = ws_snapshot["version"]
    dataset_block = {
        "id": "lexicon-open-fixture",
        "version": dataset_version,
        "fixture_only": True,
        "release_allowed": False,
        "schema_version": SCHEMA_VERSION,
    }

    ws_pages = ws_doc.get("pages")
    wt_entries = wt_doc.get("entries")
    if not isinstance(ws_pages, list) or not ws_pages:
        raise LexiconImportError("zh_wikisource 夹具必须包含非空 pages")
    if not isinstance(wt_entries, list) or not wt_entries:
        raise LexiconImportError("zh_wiktionary 夹具必须包含非空 entries")

    original_records: list[dict[str, Any]] = []
    curated_records: list[dict[str, Any]] = []
    evidence_records: list[dict[str, Any]] = []
    original_evidence_by_headword: dict[str, list[str]] = {}

    for index, page in enumerate(ws_pages):
        context = f"zh_wikisource.pages[{index}]"
        if not isinstance(page, dict):
            raise LexiconImportError(f"{context}: 条目必须是对象")
        page_id = require_nonempty_string(page.get("page_id"), "page_id", context)
        headword = normalize_text(page.get("headword"), "headword", context)
        work = require_nonempty_string(page.get("work"), "work", context)
        section = require_nonempty_string(page.get("section"), "section", context)
        author = require_nonempty_string(page.get("author"), "author", context)
        revision = require_nonempty_string(page.get("revision"), "revision", context)
        url = require_nonempty_string(page.get("url"), "url", context)
        text = normalize_text(page.get("text"), "text", context)

        evidence_id = stable_id("ev_ws_", "zh_wikisource", page_id)
        evidence = _make_evidence(
            evidence_id=evidence_id,
            source_id="zh_wikisource",
            title=f"{work}·{section}",
            author=author,
            version=revision,
            url=url,
            license_id=ws_snapshot["license_id"],
            snapshot=dataset_version,
            quote=text,
            retrieved_at=ws_snapshot["retrieved_at"],
            locator=f"{work}·{section}",
        )
        evidence_records.append(evidence)
        original_evidence_by_headword.setdefault(headword, []).append(evidence_id)
        original_records.append(
            {
                "id": stable_id("lex_orig_", "zh_wikisource", page_id),
                "headword": headword,
                "layer": "original_text",
                "work": work,
                "section": section,
                "text": text,
                "source_id": "zh_wikisource",
                "source_version": ws_snapshot["version"],
                "license": ws_snapshot["license_id"],
                "license_url": ws_snapshot["license_url"],
                "share_alike": True,
                "review_status": "pending",
                "evidence_ids": [evidence_id],
            }
        )

    wt_author = require_nonempty_string(
        wt_snapshot.get("author"), "snapshot.author", "zh_wiktionary"
    )
    for entry_index, entry in enumerate(wt_entries):
        context = f"zh_wiktionary.entries[{entry_index}]"
        if not isinstance(entry, dict):
            raise LexiconImportError(f"{context}: 条目必须是对象")
        page_id = require_nonempty_string(entry.get("page_id"), "page_id", context)
        headword = normalize_text(entry.get("headword"), "headword", context)
        revision = require_nonempty_string(entry.get("revision"), "revision", context)
        url = require_nonempty_string(entry.get("url"), "url", context)
        senses = entry.get("senses")
        if not isinstance(senses, list) or not senses:
            raise LexiconImportError(f"{context}: senses 必须是非空数组")

        supporting_originals = sorted(
            original_evidence_by_headword.get(headword, [])
        )
        for sense_index, sense in enumerate(senses):
            sense_context = f"{context}.senses[{sense_index}]"
            if not isinstance(sense, dict):
                raise LexiconImportError(f"{sense_context}: 释义必须是对象")
            sense_id = require_nonempty_string(
                sense.get("sense_id"), "sense_id", sense_context
            )
            definition = normalize_text(
                sense.get("definition"), "definition", sense_context
            )
            reading = sense.get("reading")
            if reading is not None:
                reading = require_nonempty_string(reading, "reading", sense_context)
            pos = _validate_pos(sense.get("pos"), sense_context)

            evidence_id = stable_id(
                "ev_wt_", "zh_wiktionary", page_id, sense_id
            )
            evidence = _make_evidence(
                evidence_id=evidence_id,
                source_id="zh_wiktionary",
                title=f"{headword}（维基词典测试夹具）",
                author=wt_author,
                version=revision,
                url=url,
                license_id=wt_snapshot["license_id"],
                snapshot=dataset_version,
                quote=definition,
                retrieved_at=wt_snapshot["retrieved_at"],
                locator=f"词条 {headword} / 释义 {sense_id}",
            )
            evidence_records.append(evidence)
            curated_records.append(
                {
                    "id": stable_id(
                        "lex_def_", "zh_wiktionary", page_id, sense_id
                    ),
                    "headword": headword,
                    "layer": "curated_definition",
                    "definition": definition,
                    "pos": pos,
                    "reading": reading,
                    "source_id": "zh_wiktionary",
                    "source_version": wt_snapshot["version"],
                    "license": wt_snapshot["license_id"],
                    "license_url": wt_snapshot["license_url"],
                    "share_alike": True,
                    "review_status": "pending",
                    "review_note": REVIEW_NOTE,
                    "evidence_ids": [evidence_id],
                    "supporting_original_evidence_ids": supporting_originals,
                }
            )

    original_records.sort(key=lambda record: (record["headword"], record["id"]))
    curated_records.sort(
        key=lambda record: (
            record["headword"],
            record["reading"] or "",
            record["id"],
        )
    )
    evidence_records.sort(key=lambda record: record["evidence_id"])

    def assert_unique(records: list[dict[str, Any]], field: str, label: str) -> None:
        values = [record[field] for record in records]
        if len(values) != len(set(values)):
            raise LexiconImportError(f"{label}: {field} 发生重复")

    assert_unique(original_records, "id", "original_layer")
    assert_unique(curated_records, "id", "curated_layer")
    assert_unique(evidence_records, "evidence_id", "evidence")
    evidence_ids = {item["evidence_id"] for item in evidence_records}
    for label, records in (
        ("original_layer", original_records),
        ("curated_layer", curated_records),
    ):
        for record in records:
            missing = set(record["evidence_ids"]) - evidence_ids
            if missing:
                raise LexiconImportError(
                    f"{label}/{record['id']}: 引用了不存在的证据 {sorted(missing)}"
                )
            missing_support = (
                set(record.get("supporting_original_evidence_ids", [])) - evidence_ids
            )
            if missing_support:
                raise LexiconImportError(
                    f"{label}/{record['id']}: 支撑证据不存在 {sorted(missing_support)}"
                )

    layer_policy = {
        "original_and_curated_separated": True,
        "share_alike": True,
        "mixed_license_allowed": False,
        "evidence_schema": EVIDENCE_SCHEMA_ID,
    }
    original_document = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "layer": "original_text",
        "layer_policy": layer_policy,
        "records": original_records,
    }
    curated_document = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "layer": "curated_definition",
        "layer_policy": layer_policy,
        "records": curated_records,
    }
    evidence_document = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "citation_schema": EVIDENCE_SCHEMA_ID,
        "evidence": evidence_records,
    }

    original_bytes = canonical_json_bytes(original_document)
    curated_bytes = canonical_json_bytes(curated_document)
    evidence_bytes = canonical_json_bytes(evidence_document)

    source_summaries = []
    for source_id in ("zh_wikisource", "zh_wiktionary"):
        entry = registry_sources[source_id]
        source_summaries.append(
            {
                "source_id": source_id,
                "registry_url": entry["url"],
                "fixture_version": (
                    ws_snapshot["version"]
                    if source_id == "zh_wikisource"
                    else wt_snapshot["version"]
                ),
                "license": entry["license"]["id"],
                "license_url": entry["license"]["url"],
                "registry_review_status": entry["review"]["status"],
                "release_allowed_by_registry": entry["release_allowed"],
                "fixture_release_allowed": False,
            }
        )

    manifest = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "sources": source_summaries,
        "inputs": [
            {
                "role": "zh_wikisource_fixture",
                "path": relative_posix(wikisource_path, root),
                "sha256": sha256_file(wikisource_path),
                "bytes": wikisource_path.stat().st_size,
            },
            {
                "role": "zh_wiktionary_fixture",
                "path": relative_posix(wiktionary_path, root),
                "sha256": sha256_file(wiktionary_path),
                "bytes": wiktionary_path.stat().st_size,
            },
        ],
        "outputs": [
            {
                "role": "original_text_layer",
                "path": relative_posix(original_output, root),
                "sha256": sha256_bytes(original_bytes),
                "bytes": len(original_bytes),
                "record_count": len(original_records),
            },
            {
                "role": "curated_definition_layer",
                "path": relative_posix(curated_output, root),
                "sha256": sha256_bytes(curated_bytes),
                "bytes": len(curated_bytes),
                "record_count": len(curated_records),
            },
            {
                "role": "evidence_records",
                "path": relative_posix(evidence_output, root),
                "sha256": sha256_bytes(evidence_bytes),
                "bytes": len(evidence_bytes),
                "record_count": len(evidence_records),
            },
        ],
        "layer_isolation": {
            "separate_files": True,
            "original_layer_path": relative_posix(original_output, root),
            "curated_layer_path": relative_posix(curated_output, root),
            "rule": "原文层与整理释义层分文件输出，禁止混写；每条释义必须带来源、许可证和 evidence_ids。",
            "export_policy": "仅允许与其它 CC BY-SA 4.0 数据同层隔离导出；本轮夹具禁止发布。",
        },
        "stats": {
            "original_records": len(original_records),
            "curated_definitions": len(curated_records),
            "evidence_records": len(evidence_records),
        },
        "limitations": [
            "本地夹具是自拟结构与节选文本，不是 Wikimedia 官方转储。",
            "所有输入证据按不可信外部内容处理，保留 untrusted 与 instruction_isolation 标记。",
            "整理释义层均为 pending，发布前需人工校勘并核对原始页面、修订版本和许可。",
            "CC BY-SA 4.0 层须单独隔离并履行署名、许可链接、修改说明和相同方式共享义务。",
            "本轮不解析 MediaWiki XML 转储，也不联网获取真实页面。",
        ],
    }
    manifest_bytes = canonical_json_bytes(manifest)

    return {
        "original_bytes": original_bytes,
        "curated_bytes": curated_bytes,
        "evidence_bytes": evidence_bytes,
        "manifest_bytes": manifest_bytes,
        "original_sha256": sha256_bytes(original_bytes),
        "curated_sha256": sha256_bytes(curated_bytes),
        "evidence_sha256": sha256_bytes(evidence_bytes),
        "manifest_sha256": sha256_bytes(manifest_bytes),
        "original_count": len(original_records),
        "curated_count": len(curated_records),
        "evidence_count": len(evidence_records),
        "original_output": original_output,
        "curated_output": curated_output,
        "evidence_output": evidence_output,
        "manifest_output": manifest_output,
    }


def _output_pairs(result: dict[str, Any]) -> tuple[tuple[Path, bytes], ...]:
    return (
        (result["original_output"], result["original_bytes"]),
        (result["curated_output"], result["curated_bytes"]),
        (result["evidence_output"], result["evidence_bytes"]),
        (result["manifest_output"], result["manifest_bytes"]),
    )


def _write_result(result: dict[str, Any]) -> None:
    for path, content in _output_pairs(result):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)


def _check_result(result: dict[str, Any]) -> list[str]:
    problems: list[str] = []
    for path, expected in _output_pairs(result):
        if not path.exists():
            problems.append(f"缺少输出文件: {relative_posix(path)}")
        elif path.read_bytes() != expected:
            problems.append(
                f"输出文件与确定性重建结果不一致: {relative_posix(path)}"
            )
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(
        description="离线导入维基文库/维基词典本地夹具，拆分原文层与整理释义层。"
    )
    parser.add_argument("--wikisource", type=Path, default=WIKISOURCE_FIXTURE)
    parser.add_argument("--wiktionary", type=Path, default=WIKTIONARY_FIXTURE)
    parser.add_argument("--output-dir", type=Path, default=FIXTURE_DIR)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写文件，检查现有输出是否与确定性重建结果逐字节一致。",
    )
    args = parser.parse_args(argv)

    output_dir = args.output_dir.resolve()
    try:
        result = generate_lexicon_dataset(
            wikisource_path=args.wikisource.resolve(),
            wiktionary_path=args.wiktionary.resolve(),
            original_output=output_dir / ORIGINAL_OUTPUT.name,
            curated_output=output_dir / CURATED_OUTPUT.name,
            evidence_output=output_dir / EVIDENCE_OUTPUT.name,
            manifest_output=output_dir / MANIFEST_OUTPUT.name,
        )
    except LexiconImportError as exc:
        print(f"失败: {exc}", file=sys.stderr)
        return 1

    if args.check:
        problems = _check_result(result)
        if problems:
            for problem in problems:
                print(problem, file=sys.stderr)
            return 1
        print(
            "check 通过: "
            f"原文 {result['original_count']} 条，"
            f"整理释义 {result['curated_count']} 条，"
            f"证据 {result['evidence_count']} 条，"
            f"original-sha256={result['original_sha256']}，"
            f"curated-sha256={result['curated_sha256']}，"
            f"evidence-sha256={result['evidence_sha256']}，"
            f"manifest-sha256={result['manifest_sha256']}"
        )
        return 0

    _write_result(result)
    print(
        "生成完成: "
        f"原文 {result['original_count']} 条，"
        f"整理释义 {result['curated_count']} 条，"
        f"证据 {result['evidence_count']} 条"
    )
    print(
        "SHA256: "
        f"original={result['original_sha256']} "
        f"curated={result['curated_sha256']} "
        f"evidence={result['evidence_sha256']} "
        f"manifest={result['manifest_sha256']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
