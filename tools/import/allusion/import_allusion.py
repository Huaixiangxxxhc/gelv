"""Offline allusion and tongjiazi fixture importer with source gating."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import unicodedata
from pathlib import Path
from typing import Any

from gate import (
    REGISTRY_PATH,
    canonical_json_bytes,
    evaluate_registry,
    relative_posix,
    sha256_file,
)


ROOT = Path(__file__).resolve().parents[3]
FIXTURE_DIR = ROOT / "data" / "fixtures" / "allusion"
ALLUSION_INPUT = FIXTURE_DIR / "allusion_fixture.json"
TONGJIAZI_INPUT = FIXTURE_DIR / "tongjiazi_fixture.json"
GATE_OUTPUT = FIXTURE_DIR / "allusion_gate_report.json"
ALLUSION_OUTPUT = FIXTURE_DIR / "allusion_normalized.json"
TONGJIAZI_OUTPUT = FIXTURE_DIR / "tongjiazi_normalized.json"
EVIDENCE_OUTPUT = FIXTURE_DIR / "allusion_tongjiazi_evidence.json"
MANIFEST_OUTPUT = FIXTURE_DIR / "allusion_import_manifest.json"

SCHEMA_VERSION = "1.0.0"
EVIDENCE_SCHEMA_ID = "https://schemas.gelv.local/ai/evidence.schema.json"
QUOTE_LIMIT = 800
ALLOWED_REVIEW_STATUSES = {"approved", "pending", "rejected", "quarantined"}


class AllusionImportError(ValueError):
    """Raised when fixture or provenance constraints are violated."""


def sha256_bytes(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise AllusionImportError(f"无法读取 JSON {path}: {exc}") from exc


def require_nonempty_string(value: Any, field: str, context: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise AllusionImportError(f"{context}: {field} 必须是非空字符串")
    if "\x00" in value:
        raise AllusionImportError(f"{context}: {field} 不得包含 NUL 字符")
    return value


def normalize_text(value: Any, field: str, context: str) -> str:
    text = require_nonempty_string(value, field, context)
    text = unicodedata.normalize("NFC", text)
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    text = "\n".join(line.rstrip() for line in text.split("\n")).strip("\n")
    if not text.strip():
        raise AllusionImportError(f"{context}: {field} 规范化后为空")
    return text


def normalize_string_list(value: Any, field: str, context: str) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list):
        raise AllusionImportError(f"{context}: {field} 必须是数组")
    normalized: set[str] = set()
    for index, item in enumerate(value):
        normalized.add(normalize_text(item, f"{field}[{index}]", context))
    return sorted(normalized)


def validate_confidence(value: Any, context: str) -> float | None:
    if value is None:
        return None
    if not isinstance(value, (int, float)) or isinstance(value, bool):
        raise AllusionImportError(f"{context}: confidence 必须为数字或 null")
    if not 0 <= float(value) <= 1:
        raise AllusionImportError(f"{context}: confidence 必须在 0..1")
    return float(value)


def stable_id(prefix: str, *parts: str) -> str:
    seed = "\x1f".join(parts).encode("utf-8")
    return prefix + hashlib.sha256(seed).hexdigest()[:20]


def _candidate_map(gate_report: dict[str, Any]) -> dict[str, dict[str, Any]]:
    return {
        item["source_id"]: item for item in gate_report["candidate_decisions"]
    }


def _validate_document_header(
    document: dict[str, Any],
    *,
    expected_source_id: str,
    gate_report: dict[str, Any],
    context: str,
) -> tuple[dict[str, Any], dict[str, Any]]:
    if document.get("fixture_only") is not True:
        raise AllusionImportError(f"{context}: 必须显式标记 fixture_only=true")
    if document.get("release_allowed") is not False:
        raise AllusionImportError(f"{context}: release_allowed 必须为 false")
    snapshot = document.get("snapshot")
    if not isinstance(snapshot, dict):
        raise AllusionImportError(f"{context}: 缺少 snapshot 对象")

    source_id = require_nonempty_string(
        snapshot.get("source_id"), "snapshot.source_id", context
    )
    allowed_ids = set(gate_report["allowed_fixture_source_ids"])
    if source_id not in allowed_ids:
        raise AllusionImportError(
            f"{context}: 门禁拒绝来源 {source_id!r}；允许来源为 {sorted(allowed_ids)}"
        )
    if source_id != expected_source_id:
        raise AllusionImportError(
            f"{context}: source_id 应为 {expected_source_id!r}，实际为 {source_id!r}"
        )

    candidates = _candidate_map(gate_report)
    decision = candidates[source_id]
    if decision["decision"] != "allowed_with_conditions" or not decision["allowed_for_fixture"]:
        raise AllusionImportError(f"{context}: 门禁未允许来源 {source_id!r}")

    license_info = decision["license"]
    license_id = require_nonempty_string(
        snapshot.get("license_id"), "snapshot.license_id", context
    )
    license_url = require_nonempty_string(
        snapshot.get("license_url"), "snapshot.license_url", context
    )
    if license_id != license_info["id"] or license_url != license_info["url"]:
        raise AllusionImportError(f"{context}: 夹具许可证与登记表不一致")

    for field in ("version", "retrieved_at", "author"):
        require_nonempty_string(snapshot.get(field), f"snapshot.{field}", context)
    return snapshot, decision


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
        raise AllusionImportError(
            f"{evidence_id}: quote 长度 {quote_chars} 超出 1..{QUOTE_LIMIT}"
        )
    if not re.match(r"^https://", url):
        raise AllusionImportError(f"{evidence_id}: url 必须为 https URL")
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


def _add_evidence(
    evidence_by_id: dict[str, dict[str, Any]], evidence: dict[str, Any]
) -> None:
    existing = evidence_by_id.get(evidence["evidence_id"])
    if existing is not None and existing != evidence:
        raise AllusionImportError(
            f"证据 ID 冲突: {evidence['evidence_id']}"
        )
    evidence_by_id[evidence["evidence_id"]] = evidence


def _build_allusions(
    document: dict[str, Any],
    *,
    snapshot: dict[str, Any],
    gate_report: dict[str, Any],
    evidence_by_id: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    source_id = snapshot["source_id"]
    records = document.get("records")
    if not isinstance(records, list) or not records:
        raise AllusionImportError("allusion_fixture.records 必须是非空数组")

    output: list[dict[str, Any]] = []
    seen: dict[tuple[str, str, str, str], dict[str, Any]] = {}
    for index, raw in enumerate(records):
        context = f"allusion.records[{index}]"
        if not isinstance(raw, dict):
            raise AllusionImportError(f"{context}: 记录必须是对象")
        record_id = require_nonempty_string(
            raw.get("record_id"), "record_id", context
        )
        headword = normalize_text(raw.get("headword"), "headword", context)
        aliases = normalize_string_list(raw.get("aliases"), "aliases", context)
        work = require_nonempty_string(raw.get("source_work"), "source_work", context)
        chapter = require_nonempty_string(
            raw.get("source_chapter"), "source_chapter", context
        )
        author = require_nonempty_string(
            raw.get("source_author"), "source_author", context
        )
        dynasty = require_nonempty_string(
            raw.get("source_dynasty"), "source_dynasty", context
        )
        text = normalize_text(raw.get("source_text"), "source_text", context)
        fact = normalize_text(raw.get("allusion_fact"), "allusion_fact", context)
        persons = normalize_string_list(raw.get("persons"), "persons", context)
        places = normalize_string_list(raw.get("places"), "places", context)
        definition = normalize_text(raw.get("definition"), "definition", context)
        url = require_nonempty_string(raw.get("url"), "url", context)
        revision = require_nonempty_string(raw.get("revision"), "revision", context)
        confidence = validate_confidence(raw.get("confidence"), context)
        review_status = require_nonempty_string(
            raw.get("review_status"), "review_status", context
        )
        if review_status not in ALLOWED_REVIEW_STATUSES:
            raise AllusionImportError(f"{context}: 非法 review_status")
        if review_status != "pending":
            raise AllusionImportError(f"{context}: 夹具记录必须为 pending")

        evidence_id = stable_id("ev_all_", source_id, record_id)
        evidence = _make_evidence(
            evidence_id=evidence_id,
            source_id=source_id,
            title=f"{work}·{chapter}",
            author=author,
            version=revision,
            url=url,
            license_id=snapshot["license_id"],
            snapshot=snapshot["version"],
            quote=text,
            retrieved_at=snapshot["retrieved_at"],
            locator=f"{work}·{chapter}",
        )
        citation = {
            "work": work,
            "chapter": chapter,
            "author": author,
            "dynasty": dynasty,
            "quote": text,
            "source_id": source_id,
            "version": revision,
            "license": snapshot["license_id"],
            "evidence_id": evidence_id,
        }
        record = {
            "id": stable_id("all_", source_id, record_id),
            "kind": "allusion",
            "headword": headword,
            "aliases": aliases,
            "allusion_source": {
                "work": work,
                "chapter": chapter,
                "author": author,
                "dynasty": dynasty,
                "text": text,
                "source_id": source_id,
                "version": revision,
                "license": snapshot["license_id"],
                "evidence_id": evidence_id,
            },
            "allusion_fact": fact,
            "persons": persons,
            "places": places,
            "definition": definition,
            "citations": [citation],
            "source_id": source_id,
            "version": snapshot["version"],
            "license": snapshot["license_id"],
            "license_url": snapshot["license_url"],
            "share_alike": bool(
                _candidate_map(gate_report)[source_id]["share_alike"]
            ),
            "confidence": confidence,
            "review_status": review_status,
            "evidence_ids": [evidence_id],
            "fixture_only": True,
            "release_allowed": False,
        }

        dedupe_key = (headword, work, chapter, text)
        existing = seen.get(dedupe_key)
        if existing is not None:
            comparable = (
                "allusion_source",
                "allusion_fact",
                "persons",
                "places",
                "definition",
                "source_id",
                "license",
                "confidence",
                "review_status",
            )
            if any(existing[field] != record[field] for field in comparable):
                raise AllusionImportError(
                    f"{context}: 相同典故身份存在冲突字段"
                )
            existing["aliases"] = sorted(set(existing["aliases"]) | set(aliases))
            _add_evidence(evidence_by_id, evidence)
            continue

        seen[dedupe_key] = record
        output.append(record)
        _add_evidence(evidence_by_id, evidence)

    output.sort(key=lambda item: (item["headword"], item["id"]))
    return output


def _build_tongjiazi(
    document: dict[str, Any],
    *,
    snapshot: dict[str, Any],
    gate_report: dict[str, Any],
    evidence_by_id: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    source_id = snapshot["source_id"]
    candidates = _candidate_map(gate_report)
    allowed_ids = set(gate_report["allowed_fixture_source_ids"])
    citation_source_id = require_nonempty_string(
        snapshot.get("citation_source_id"), "snapshot.citation_source_id", "tongjiazi"
    )
    if citation_source_id not in allowed_ids:
        raise AllusionImportError(
            f"门禁拒绝书证来源 {citation_source_id!r}"
        )
    citation_decision = candidates[citation_source_id]
    citation_license_id = require_nonempty_string(
        snapshot.get("citation_license_id"),
        "snapshot.citation_license_id",
        "tongjiazi",
    )
    citation_license_url = require_nonempty_string(
        snapshot.get("citation_license_url"),
        "snapshot.citation_license_url",
        "tongjiazi",
    )
    if (
        citation_license_id != citation_decision["license"]["id"]
        or citation_license_url != citation_decision["license"]["url"]
    ):
        raise AllusionImportError("通假字书证许可证与登记表不一致")

    records = document.get("records")
    if not isinstance(records, list) or not records:
        raise AllusionImportError("tongjiazi_fixture.records 必须是非空数组")

    output: list[dict[str, Any]] = []
    seen: dict[tuple[str, str, str, str, str], dict[str, Any]] = {}
    for index, raw in enumerate(records):
        context = f"tongjiazi.records[{index}]"
        if not isinstance(raw, dict):
            raise AllusionImportError(f"{context}: 记录必须是对象")
        record_id = require_nonempty_string(
            raw.get("record_id"), "record_id", context
        )
        loan_char = normalize_text(raw.get("loan_char"), "loan_char", context)
        original_char = normalize_text(
            raw.get("original_char"), "original_char", context
        )
        if len(loan_char) != 1 or len(original_char) != 1:
            raise AllusionImportError(f"{context}: loan_char 与 original_char 必须各为单字")
        if loan_char == original_char:
            raise AllusionImportError(f"{context}: 借字与本字不得相同")
        relation_basis = normalize_text(
            raw.get("relation_basis"), "relation_basis", context
        )
        relation = normalize_text(
            raw.get("phonetic_semantic_relation"),
            "phonetic_semantic_relation",
            context,
        )
        definition = normalize_text(raw.get("definition"), "definition", context)
        confidence = validate_confidence(raw.get("confidence"), context)
        review_status = require_nonempty_string(
            raw.get("review_status"), "review_status", context
        )
        if review_status not in ALLOWED_REVIEW_STATUSES:
            raise AllusionImportError(f"{context}: 非法 review_status")
        if review_status != "pending":
            raise AllusionImportError(f"{context}: 夹具记录必须为 pending")

        citation_raw = raw.get("citation")
        if not isinstance(citation_raw, dict):
            raise AllusionImportError(f"{context}: 缺少 citation 对象")
        work = require_nonempty_string(citation_raw.get("work"), "citation.work", context)
        chapter = require_nonempty_string(
            citation_raw.get("chapter"), "citation.chapter", context
        )
        author = require_nonempty_string(
            citation_raw.get("author"), "citation.author", context
        )
        dynasty = require_nonempty_string(
            citation_raw.get("dynasty"), "citation.dynasty", context
        )
        quote = normalize_text(citation_raw.get("quote"), "citation.quote", context)
        url = require_nonempty_string(citation_raw.get("url"), "citation.url", context)
        revision = require_nonempty_string(
            citation_raw.get("revision"), "citation.revision", context
        )

        relation_evidence_id = stable_id("ev_tj_rel_", source_id, record_id)
        relation_snapshot = require_nonempty_string(
            snapshot.get("registry_commit_reference"),
            "snapshot.registry_commit_reference",
            "tongjiazi",
        )
        relation_quote = f"{loan_char} → {original_char}：{relation}"
        relation_evidence = _make_evidence(
            evidence_id=relation_evidence_id,
            source_id=source_id,
            title="通假字关系（本地测试夹具）",
            author=snapshot["author"],
            version=snapshot["version"],
            url=candidates[source_id]["url"],
            license_id=snapshot["license_id"],
            snapshot=f"{snapshot['version']};commit={relation_snapshot}",
            quote=relation_quote,
            retrieved_at=snapshot["retrieved_at"],
            locator="通假关系",
        )
        citation_evidence_id = stable_id(
            "ev_tj_cit_", citation_source_id, work, chapter, quote
        )
        citation_evidence = _make_evidence(
            evidence_id=citation_evidence_id,
            source_id=citation_source_id,
            title=f"{work}·{chapter}",
            author=author,
            version=revision,
            url=url,
            license_id=citation_license_id,
            snapshot=snapshot["version"],
            quote=quote,
            retrieved_at=snapshot["retrieved_at"],
            locator=f"{work}·{chapter}",
        )
        citation = {
            "work": work,
            "chapter": chapter,
            "author": author,
            "dynasty": dynasty,
            "quote": quote,
            "source_id": citation_source_id,
            "version": revision,
            "license": citation_license_id,
            "evidence_id": citation_evidence_id,
        }
        record = {
            "id": stable_id("tj_", source_id, record_id),
            "kind": "tongjiazi",
            "loan_char": loan_char,
            "original_char": original_char,
            "relation_basis": relation_basis,
            "phonetic_semantic_relation": relation,
            "definition": definition,
            "citations": [citation],
            "source_id": source_id,
            "version": snapshot["version"],
            "license": snapshot["license_id"],
            "license_url": snapshot["license_url"],
            "registry_commit_reference": relation_snapshot,
            "confidence": confidence,
            "review_status": review_status,
            "evidence_ids": [relation_evidence_id, citation_evidence_id],
            "citation_evidence_ids": [citation_evidence_id],
            "license_isolation": {
                "metadata_license": snapshot["license_id"],
                "citation_license": citation_license_id,
                "mixed_export_allowed": False,
            },
            "fixture_only": True,
            "release_allowed": False,
        }

        dedupe_key = (loan_char, original_char, work, chapter, quote)
        existing = seen.get(dedupe_key)
        if existing is not None:
            if existing != record:
                raise AllusionImportError(
                    f"{context}: 相同通假关系身份存在冲突字段"
                )
            _add_evidence(evidence_by_id, relation_evidence)
            _add_evidence(evidence_by_id, citation_evidence)
            continue

        seen[dedupe_key] = record
        output.append(record)
        _add_evidence(evidence_by_id, relation_evidence)
        _add_evidence(evidence_by_id, citation_evidence)

    output.sort(
        key=lambda item: (
            item["loan_char"],
            item["original_char"],
            item["id"],
        )
    )
    return output


def _assert_unique_ids(
    records: list[dict[str, Any]], field: str, label: str
) -> None:
    values = [record[field] for record in records]
    if len(values) != len(set(values)):
        raise AllusionImportError(f"{label}: {field} 发生重复")


def generate_dataset(
    *,
    allusion_path: Path = ALLUSION_INPUT,
    tongjiazi_path: Path = TONGJIAZI_INPUT,
    registry_path: Path = REGISTRY_PATH,
    gate_output: Path = GATE_OUTPUT,
    allusion_output: Path = ALLUSION_OUTPUT,
    tongjiazi_output: Path = TONGJIAZI_OUTPUT,
    evidence_output: Path = EVIDENCE_OUTPUT,
    manifest_output: Path = MANIFEST_OUTPUT,
    root: Path = ROOT,
) -> dict[str, Any]:
    gate_report = evaluate_registry(registry_path)
    gate_bytes = canonical_json_bytes(gate_report)

    allusion_doc = load_json(allusion_path)
    tongjiazi_doc = load_json(tongjiazi_path)
    if not isinstance(allusion_doc, dict) or not isinstance(tongjiazi_doc, dict):
        raise AllusionImportError("两个夹具顶层必须是对象")

    allusion_snapshot, _ = _validate_document_header(
        allusion_doc,
        expected_source_id="zh_wikisource",
        gate_report=gate_report,
        context="allusion",
    )
    tongjiazi_snapshot, _ = _validate_document_header(
        tongjiazi_doc,
        expected_source_id="tongjiazi_resources",
        gate_report=gate_report,
        context="tongjiazi",
    )
    if allusion_snapshot["version"] != tongjiazi_snapshot["version"]:
        raise AllusionImportError("两个夹具版本不一致")
    dataset_version = allusion_snapshot["version"]

    dataset_block = {
        "id": "allusion-tongjiazi-fixture",
        "version": dataset_version,
        "fixture_only": True,
        "release_allowed": False,
        "schema_version": SCHEMA_VERSION,
    }
    evidence_by_id: dict[str, dict[str, Any]] = {}
    allusion_records = _build_allusions(
        allusion_doc,
        snapshot=allusion_snapshot,
        gate_report=gate_report,
        evidence_by_id=evidence_by_id,
    )
    tongjiazi_records = _build_tongjiazi(
        tongjiazi_doc,
        snapshot=tongjiazi_snapshot,
        gate_report=gate_report,
        evidence_by_id=evidence_by_id,
    )
    evidence_records = [
        evidence_by_id[evidence_id] for evidence_id in sorted(evidence_by_id)
    ]

    _assert_unique_ids(allusion_records, "id", "allusion")
    _assert_unique_ids(tongjiazi_records, "id", "tongjiazi")
    _assert_unique_ids(evidence_records, "evidence_id", "evidence")
    known_evidence_ids = set(evidence_by_id)
    for label, records in (
        ("allusion", allusion_records),
        ("tongjiazi", tongjiazi_records),
    ):
        for record in records:
            missing = set(record["evidence_ids"]) - known_evidence_ids
            if missing:
                raise AllusionImportError(
                    f"{label}/{record['id']}: 证据引用不存在 {sorted(missing)}"
                )
            for citation in record["citations"]:
                if citation["evidence_id"] not in known_evidence_ids:
                    raise AllusionImportError(
                        f"{label}/{record['id']}: 书证证据不存在"
                    )

    allusion_document = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "record_type": "allusion",
        "records": allusion_records,
    }
    tongjiazi_document = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "record_type": "tongjiazi",
        "records": tongjiazi_records,
    }
    evidence_document = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "citation_schema": EVIDENCE_SCHEMA_ID,
        "evidence": evidence_records,
    }
    allusion_bytes = canonical_json_bytes(allusion_document)
    tongjiazi_bytes = canonical_json_bytes(tongjiazi_document)
    evidence_bytes = canonical_json_bytes(evidence_document)

    source_ids_used = sorted(
        {item["source_id"] for item in allusion_records + tongjiazi_records}
        | {item["source_id"] for item in evidence_records}
    )
    candidate_by_id = _candidate_map(gate_report)
    source_summaries = []
    for source_id in source_ids_used:
        decision = candidate_by_id[source_id]
        source_summaries.append(
            {
                "source_id": source_id,
                "name": decision["name"],
                "url": decision["url"],
                "license": decision["license"]["id"],
                "license_url": decision["license"]["url"],
                "share_alike": decision["share_alike"],
                "gate_decision": decision["decision"],
                "registry_review_status": decision["review_status"],
                "fixture_release_allowed": False,
            }
        )

    manifest = {
        "schema_version": SCHEMA_VERSION,
        "dataset": dataset_block,
        "gate_report": {
            "path": relative_posix(gate_output, root),
            "sha256": sha256_bytes(gate_bytes),
            "summary": gate_report["summary"],
            "allowed_fixture_source_ids": gate_report["allowed_fixture_source_ids"],
        },
        "sources": source_summaries,
        "inputs": [
            {
                "role": "allusion_fixture",
                "path": relative_posix(allusion_path, root),
                "sha256": sha256_file(allusion_path),
                "bytes": allusion_path.stat().st_size,
            },
            {
                "role": "tongjiazi_fixture",
                "path": relative_posix(tongjiazi_path, root),
                "sha256": sha256_file(tongjiazi_path),
                "bytes": tongjiazi_path.stat().st_size,
            },
        ],
        "outputs": [
            {
                "role": "source_gate_report",
                "path": relative_posix(gate_output, root),
                "sha256": sha256_bytes(gate_bytes),
                "bytes": len(gate_bytes),
                "record_count": len(gate_report["candidate_decisions"]),
            },
            {
                "role": "allusion_records",
                "path": relative_posix(allusion_output, root),
                "sha256": sha256_bytes(allusion_bytes),
                "bytes": len(allusion_bytes),
                "record_count": len(allusion_records),
            },
            {
                "role": "tongjiazi_records",
                "path": relative_posix(tongjiazi_output, root),
                "sha256": sha256_bytes(tongjiazi_bytes),
                "bytes": len(tongjiazi_bytes),
                "record_count": len(tongjiazi_records),
            },
            {
                "role": "evidence_records",
                "path": relative_posix(evidence_output, root),
                "sha256": sha256_bytes(evidence_bytes),
                "bytes": len(evidence_bytes),
                "record_count": len(evidence_records),
            },
        ],
        "license_isolation": {
            "tongjiazi_metadata_license": "MIT",
            "book_citation_license": "CC-BY-SA-4.0",
            "mixed_export_allowed": False,
            "share_alike_layer_isolated": True,
            "rule": "MIT 通假关系与 CC BY-SA 书证分别记录来源和许可证，不得混写为单一无限制数据。",
        },
        "stats": {
            "allusion_records": len(allusion_records),
            "tongjiazi_records": len(tongjiazi_records),
            "evidence_records": len(evidence_records),
        },
        "limitations": [
            "本地夹具只使用公有领域短句和自拟通假关系，不代表真实 Upstream 快照。",
            "allusion_resource_database 已通过来源审计但当前夹具未采用其数据；夹具仅包含 allowed_fixture_source_ids 中的来源。",
            "所有记录为 pending 且 confidence 为 null 或保留字段，未经专家复核。",
            "通假字关系使用 MIT，书证使用 CC BY-SA 4.0，两者导出时须隔离。",
        ],
    }
    manifest_bytes = canonical_json_bytes(manifest)

    return {
        "gate_bytes": gate_bytes,
        "allusion_bytes": allusion_bytes,
        "tongjiazi_bytes": tongjiazi_bytes,
        "evidence_bytes": evidence_bytes,
        "manifest_bytes": manifest_bytes,
        "gate_sha256": sha256_bytes(gate_bytes),
        "allusion_sha256": sha256_bytes(allusion_bytes),
        "tongjiazi_sha256": sha256_bytes(tongjiazi_bytes),
        "evidence_sha256": sha256_bytes(evidence_bytes),
        "manifest_sha256": sha256_bytes(manifest_bytes),
        "allusion_count": len(allusion_records),
        "tongjiazi_count": len(tongjiazi_records),
        "evidence_count": len(evidence_records),
        "gate_output": gate_output,
        "allusion_output": allusion_output,
        "tongjiazi_output": tongjiazi_output,
        "evidence_output": evidence_output,
        "manifest_output": manifest_output,
    }


def _output_pairs(result: dict[str, Any]) -> tuple[tuple[Path, bytes], ...]:
    return (
        (result["gate_output"], result["gate_bytes"]),
        (result["allusion_output"], result["allusion_bytes"]),
        (result["tongjiazi_output"], result["tongjiazi_bytes"]),
        (result["evidence_output"], result["evidence_bytes"]),
        (result["manifest_output"], result["manifest_bytes"]),
    )


def _write_result(result: dict[str, Any]) -> None:
    for path, content in _output_pairs(result):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)


def _check_result(result: dict[str, Any], root: Path = ROOT) -> list[str]:
    problems: list[str] = []
    for path, expected in _output_pairs(result):
        if not path.exists():
            problems.append(f"缺少输出文件: {relative_posix(path, root)}")
        elif path.read_bytes() != expected:
            problems.append(
                f"输出文件与确定性重建结果不一致: {relative_posix(path, root)}"
            )
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(
        description="离线导入门禁通过的典故与通假字本地夹具。"
    )
    parser.add_argument("--allusion", type=Path, default=ALLUSION_INPUT)
    parser.add_argument("--tongjiazi", type=Path, default=TONGJIAZI_INPUT)
    parser.add_argument("--registry", type=Path, default=REGISTRY_PATH)
    parser.add_argument("--output-dir", type=Path, default=FIXTURE_DIR)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写文件，检查现有输出是否与确定性重建结果一致。",
    )
    args = parser.parse_args(argv)

    output_dir = args.output_dir.resolve()
    try:
        result = generate_dataset(
            allusion_path=args.allusion.resolve(),
            tongjiazi_path=args.tongjiazi.resolve(),
            registry_path=args.registry.resolve(),
            gate_output=output_dir / GATE_OUTPUT.name,
            allusion_output=output_dir / ALLUSION_OUTPUT.name,
            tongjiazi_output=output_dir / TONGJIAZI_OUTPUT.name,
            evidence_output=output_dir / EVIDENCE_OUTPUT.name,
            manifest_output=output_dir / MANIFEST_OUTPUT.name,
        )
    except (AllusionImportError, ValueError, OSError, json.JSONDecodeError) as exc:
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
            f"典故 {result['allusion_count']} 条，"
            f"通假字 {result['tongjiazi_count']} 条，"
            f"证据 {result['evidence_count']} 条，"
            f"gate={result['gate_sha256']} "
            f"allusion={result['allusion_sha256']} "
            f"tongjiazi={result['tongjiazi_sha256']} "
            f"evidence={result['evidence_sha256']} "
            f"manifest={result['manifest_sha256']}"
        )
        return 0

    _write_result(result)
    print(
        "生成完成: "
        f"典故 {result['allusion_count']} 条，"
        f"通假字 {result['tongjiazi_count']} 条，"
        f"证据 {result['evidence_count']} 条"
    )
    print(
        "SHA256: "
        f"gate={result['gate_sha256']} "
        f"allusion={result['allusion_sha256']} "
        f"tongjiazi={result['tongjiazi_sha256']} "
        f"evidence={result['evidence_sha256']} "
        f"manifest={result['manifest_sha256']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
