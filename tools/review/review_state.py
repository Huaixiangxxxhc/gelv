"""Human-review state machine and deterministic audit sampling."""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import math
import re
import sys
from collections import Counter
from datetime import date
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_RELEASE_ROOT = ROOT / "data" / "release" / "poetry-core"
DEFAULT_RECORDS = ROOT / "data" / "review" / "review_records.json"
INITIAL_NOTE = "machine-assisted draft; awaiting two human reviewers"

STATES = ("fixture_only", "pending_review", "reviewed", "rejected")
LEGAL_TRANSITIONS = {
    "fixture_only": {"pending_review"},
    "pending_review": {"reviewed", "rejected"},
    "reviewed": set(),
    "rejected": {"fixture_only"},
}
DATE_PATTERN = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")


class ReviewTransitionError(ValueError):
    """Raised when a review transition or record violates policy."""


def canonical_json_bytes(value: Any) -> bytes:
    text = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    return text.encode("utf-8")


def _valid_date(value: Any) -> bool:
    if not isinstance(value, str) or not DATE_PATTERN.fullmatch(value):
        return False
    try:
        date.fromisoformat(value)
    except ValueError:
        return False
    return True


def _unique_reviewers(reviewers: Any, minimum: int) -> list[str]:
    if not isinstance(reviewers, list):
        raise ReviewTransitionError("reviewers 必须是数组")
    normalized: list[str] = []
    for reviewer in reviewers:
        if not isinstance(reviewer, str) or not reviewer.strip():
            raise ReviewTransitionError("reviewer 必须是非空字符串")
        normalized.append(reviewer.strip())
    if len(normalized) != len(set(normalized)):
        raise ReviewTransitionError("reviewed/rejected 的 reviewer 必须互不相同")
    if len(normalized) < minimum:
        raise ReviewTransitionError(
            f"需要至少 {minimum} 个不同 reviewer，当前为 {len(normalized)}"
        )
    return normalized


def _normalize_evidence(evidence: Any) -> list[str]:
    if not isinstance(evidence, list) or not evidence:
        raise ReviewTransitionError("过渡到 reviewed/rejected 必须提供非空 evidence")
    normalized: list[str] = []
    for item in evidence:
        if not isinstance(item, str) or not item.strip():
            raise ReviewTransitionError("evidence 项必须是非空字符串")
        normalized.append(item.strip())
    return normalized


def _validate_signoff(
    signoff: Any,
    *,
    reviewers: list[str],
    reviewed_at: str,
) -> dict[str, Any]:
    if not isinstance(signoff, dict):
        raise ReviewTransitionError("reviewed 必须提供 signoff 对象")
    signed_by = _unique_reviewers(signoff.get("signed_by"), 2)
    if set(signed_by) != set(reviewers):
        raise ReviewTransitionError("signoff.signed_by 必须与 reviewers 集合一致")
    signed_at = signoff.get("signed_at")
    if not _valid_date(signed_at):
        raise ReviewTransitionError("signoff.signed_at 必须是 YYYY-MM-DD 合法日期")
    if signed_at != reviewed_at:
        raise ReviewTransitionError("signoff.signed_at 必须与 reviewed_at 一致")
    return {
        "signed_by": sorted(signed_by),
        "signed_at": signed_at,
        "decision": signoff.get("decision", "approved"),
    }


def validate_record(record: dict[str, Any]) -> None:
    if not isinstance(record, dict):
        raise ReviewTransitionError("review record 必须是对象")
    required = (
        "record_id",
        "target_type",
        "target_id",
        "status",
        "reviewers",
        "signoff",
        "evidence",
        "reviewed_at",
        "note",
        "history",
    )
    for field in required:
        if field not in record:
            raise ReviewTransitionError(f"review record 缺少字段 {field}")
    status = record["status"]
    if status not in STATES:
        raise ReviewTransitionError(f"非法状态: {status!r}")
    if not isinstance(record["record_id"], str) or not record["record_id"]:
        raise ReviewTransitionError("record_id 必须是非空字符串")
    if not isinstance(record["note"], str) or not record["note"]:
        raise ReviewTransitionError("note 必须是非空字符串")
    if not isinstance(record["history"], list):
        raise ReviewTransitionError("history 必须是数组")
    if not isinstance(record["evidence"], list):
        raise ReviewTransitionError("evidence 必须是数组")
    _unique_reviewers(record["reviewers"], 0)

    if status == "fixture_only":
        if record["reviewers"] or record["signoff"] is not None:
            raise ReviewTransitionError("fixture_only 不得有 reviewer/signoff")
        if record["reviewed_at"] is not None:
            raise ReviewTransitionError("fixture_only 的 reviewed_at 必须为 null")
    elif status == "pending_review":
        if record["signoff"] is not None:
            raise ReviewTransitionError("pending_review 的 signoff 必须为 null")
    elif status == "reviewed":
        reviewers = _unique_reviewers(record["reviewers"], 2)
        if not _valid_date(record["reviewed_at"]):
            raise ReviewTransitionError("reviewed 的 reviewed_at 必须是合法日期")
        _normalize_evidence(record["evidence"])
        _validate_signoff(
            record["signoff"],
            reviewers=reviewers,
            reviewed_at=record["reviewed_at"],
        )
    elif status == "rejected":
        _unique_reviewers(record["reviewers"], 1)
        if record["signoff"] is not None:
            raise ReviewTransitionError("rejected 的 signoff 必须为 null")
        if not _valid_date(record["reviewed_at"]):
            raise ReviewTransitionError("rejected 的 reviewed_at 必须是合法日期")
        _normalize_evidence(record["evidence"])


def transition_record(
    record: dict[str, Any],
    new_status: str,
    *,
    reviewers: list[str] | None = None,
    evidence: list[str] | None = None,
    reviewed_at: str | None = None,
    note: str | None = None,
    signoff: dict[str, Any] | None = None,
) -> dict[str, Any]:
    validate_record(record)
    old_status = record["status"]
    if new_status not in STATES:
        raise ReviewTransitionError(f"非法目标状态: {new_status!r}")
    if new_status not in LEGAL_TRANSITIONS[old_status]:
        raise ReviewTransitionError(
            f"非法状态迁移: {old_status} -> {new_status}; "
            f"允许={sorted(LEGAL_TRANSITIONS[old_status])}"
        )

    updated = copy.deepcopy(record)
    history_note = note if note is not None else updated["note"]
    history_reviewers = list(updated["reviewers"])

    if old_status == "fixture_only" and new_status == "pending_review":
        if reviewers not in (None, []):
            raise ReviewTransitionError("fixture_only -> pending_review 不得预填 reviewer")
        if signoff is not None or evidence not in (None, []):
            raise ReviewTransitionError("fixture_only -> pending_review 不得预填签字或证据")
        if reviewed_at is not None:
            raise ReviewTransitionError("fixture_only -> pending_review 的 reviewed_at 必须为空")
        updated["reviewers"] = []
        updated["signoff"] = None
        updated["evidence"] = []
        updated["reviewed_at"] = None
        if note is not None:
            if not note.strip():
                raise ReviewTransitionError("note 必须是非空字符串")
            updated["note"] = note.strip()
    elif old_status == "pending_review" and new_status == "reviewed":
        normalized_reviewers = _unique_reviewers(reviewers, 2)
        normalized_evidence = _normalize_evidence(evidence)
        if not _valid_date(reviewed_at):
            raise ReviewTransitionError("reviewed 需要合法 reviewed_at 日期")
        if not isinstance(note, str) or not note.strip():
            raise ReviewTransitionError("reviewed 需要非空 note")
        normalized_signoff = _validate_signoff(
            signoff,
            reviewers=normalized_reviewers,
            reviewed_at=reviewed_at,
        )
        updated["reviewers"] = sorted(normalized_reviewers)
        updated["signoff"] = normalized_signoff
        updated["evidence"] = normalized_evidence
        updated["reviewed_at"] = reviewed_at
        updated["note"] = note.strip()
        history_reviewers = sorted(normalized_reviewers)
    elif old_status == "pending_review" and new_status == "rejected":
        normalized_reviewers = _unique_reviewers(reviewers, 1)
        normalized_evidence = _normalize_evidence(evidence)
        if not _valid_date(reviewed_at):
            raise ReviewTransitionError("rejected 需要合法 reviewed_at 日期")
        if not isinstance(note, str) or not note.strip():
            raise ReviewTransitionError("rejected 需要非空 note")
        if signoff is not None:
            raise ReviewTransitionError("rejected 不得提供 signoff")
        updated["reviewers"] = sorted(normalized_reviewers)
        updated["signoff"] = None
        updated["evidence"] = normalized_evidence
        updated["reviewed_at"] = reviewed_at
        updated["note"] = note.strip()
        history_reviewers = sorted(normalized_reviewers)
    elif old_status == "rejected" and new_status == "fixture_only":
        if not isinstance(note, str) or not note.strip():
            raise ReviewTransitionError("rejected -> fixture_only 需要返工说明 note")
        updated["reviewers"] = []
        updated["signoff"] = None
        updated["evidence"] = []
        updated["reviewed_at"] = None
        updated["note"] = note.strip()
        history_note = note.strip()

    history_reviewers = sorted(set(updated["reviewers"]))
    updated["history"].append(
        {
            "from": old_status,
            "to": new_status,
            "reviewed_at": reviewed_at,
            "reviewers": history_reviewers,
            "note": history_note,
        }
    )
    updated["status"] = new_status
    validate_record(updated)
    return updated


def generate_initial_records(
    release_root: Path = DEFAULT_RELEASE_ROOT,
) -> dict[str, Any]:
    release_manifest_path = release_root / "release_manifest.json"
    release_manifest = json.loads(
        release_manifest_path.read_text(encoding="utf-8")
    )
    if release_manifest.get("release_status") != "candidate":
        raise ReviewTransitionError("只能为 candidate 发布包生成待复核初始记录")
    records = []
    for component in release_manifest.get("components", []):
        name = component["name"]
        record = {
            "record_id": (
                f"{release_manifest['dataset_id']}:"
                f"{release_manifest['version']}:component:{name}"
            ),
            "dataset_id": release_manifest["dataset_id"],
            "dataset_version": release_manifest["version"],
            "target_type": "release_component",
            "target_id": name,
            "target_path": component["path"],
            "target_checksum": component["checksum"],
            "source_ids": sorted(component["source_ids"]),
            "license": component["license"],
            "provenance": component["provenance"],
            "status": "pending_review",
            "reviewers": [],
            "signoff": None,
            "evidence": [],
            "reviewed_at": None,
            "note": INITIAL_NOTE,
            "history": [],
        }
        validate_record(record)
        records.append(record)
    records.sort(key=lambda item: item["record_id"])
    return {
        "schema_version": "1.0.0",
        "dataset_id": release_manifest["dataset_id"],
        "dataset_version": release_manifest["version"],
        "generated_by": "DSH-AI-draft",
        "signed_by_human": False,
        "records": records,
    }


def audit_sample(
    record_documents: dict[str, Any],
    ratio: float,
    *,
    seed: str = "audit-2026-12-30",
) -> dict[str, Any]:
    if not isinstance(ratio, (int, float)) or isinstance(ratio, bool):
        raise ReviewTransitionError("ratio 必须是数字")
    if not 0 < float(ratio) <= 1:
        raise ReviewTransitionError("ratio 必须在 (0, 1]")
    records = record_documents.get("records")
    if not isinstance(records, list) or not records:
        raise ReviewTransitionError("records 必须是非空数组")
    for record in records:
        validate_record(record)

    def digest(record: dict[str, Any]) -> str:
        return hashlib.sha256(
            f"{seed}:{record['record_id']}".encode("utf-8")
        ).hexdigest()

    sample_size = max(1, math.ceil(len(records) * float(ratio)))
    ordered = sorted(records, key=lambda item: (digest(item), item["record_id"]))
    selected = ordered[:sample_size]
    selected.sort(key=lambda item: item["record_id"])

    population_counts = Counter(record["status"] for record in records)
    sample_counts = Counter(record["status"] for record in selected)
    return {
        "schema_version": "1.0.0",
        "method": "deterministic_sha256_bottom_k",
        "seed": seed,
        "ratio": float(ratio),
        "population_size": len(records),
        "sample_size": sample_size,
        "population_status_counts": dict(sorted(population_counts.items())),
        "sample_status_counts": dict(sorted(sample_counts.items())),
        "sample_ids": [record["record_id"] for record in selected],
        "records": [
            {
                "record_id": record["record_id"],
                "target_type": record["target_type"],
                "target_id": record["target_id"],
                "status": record["status"],
                "reviewers": record["reviewers"],
                "signoff": record["signoff"],
                "note": record["note"],
            }
            for record in selected
        ],
    }


def _load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="人工校勘复核状态机工具。")
    subparsers = parser.add_subparsers(dest="command", required=True)

    generate_parser = subparsers.add_parser("generate-initial")
    generate_parser.add_argument("--release-root", type=Path, default=DEFAULT_RELEASE_ROOT)
    generate_parser.add_argument("--out", type=Path, default=DEFAULT_RECORDS)

    validate_parser = subparsers.add_parser("validate")
    validate_parser.add_argument("--records", type=Path, default=DEFAULT_RECORDS)

    sample_parser = subparsers.add_parser("sample")
    sample_parser.add_argument("--records", type=Path, default=DEFAULT_RECORDS)
    sample_parser.add_argument("--ratio", type=float, required=True)
    sample_parser.add_argument("--seed", default="audit-2026-12-30")
    sample_parser.add_argument("--out", type=Path)

    args = parser.parse_args(argv)
    try:
        if args.command == "generate-initial":
            document = generate_initial_records(args.release_root.resolve())
            args.out.parent.mkdir(parents=True, exist_ok=True)
            args.out.write_bytes(canonical_json_bytes(document))
            print(
                f"初始复核记录生成: records={len(document['records'])} "
                f"signed_by_human=false"
            )
            return 0
        if args.command == "validate":
            document = _load_json(args.records)
            for record in document.get("records", []):
                validate_record(record)
            print(f"复核记录校验通过: records={len(document.get('records', []))}")
            return 0
        document = _load_json(args.records)
        report = audit_sample(document, args.ratio, seed=args.seed)
        content = canonical_json_bytes(report)
        if args.out:
            args.out.parent.mkdir(parents=True, exist_ok=True)
            args.out.write_bytes(content)
        else:
            sys.stdout.buffer.write(content)
        return 0
    except (OSError, json.JSONDecodeError, ReviewTransitionError) as exc:
        print(f"失败: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
