"""License and upstream gate for allusion/tongjiazi fixtures."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[3]
REGISTRY_PATH = ROOT / "data" / "sources" / "registry.json"
REPORT_PATH = ROOT / "data" / "fixtures" / "allusion" / "allusion_gate_report.json"
CANDIDATE_SOURCE_IDS = (
    "allusion_resource_database",
    "tongjiazi_resources",
    "zh_wikisource",
)
SCRAPING_RISK_STATUSES = {
    "scraping_based",
    "derived_from_unverified_scrape",
}


def canonical_json_bytes(value: Any) -> bytes:
    text = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    return text.encode("utf-8")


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


def _denial_reasons(entry: dict[str, Any]) -> list[str]:
    reasons: list[str] = []
    license_status = entry["license"]["status"]
    review_status = entry["review"]["status"]
    if license_status != "clear":
        reasons.append(f"license.status={license_status}")
    if review_status != "conditionally_approved":
        reasons.append(f"review.status={review_status}")
    if entry.get("release_allowed") is not True:
        reasons.append("release_allowed=false")
    if entry.get("quarantine_required") is True:
        reasons.append("quarantine_required=true")
    if entry.get("scraping_status") in SCRAPING_RISK_STATUSES:
        reasons.append(f"scraping_status={entry['scraping_status']}")
    return reasons


def _candidate_conditions(source_id: str, entry: dict[str, Any]) -> list[str]:
    conditions = [entry["release_gate"]]
    if source_id == "tongjiazi_resources":
        conditions.extend(
            [
                "保留 MIT 版权与许可声明。",
                "逐条保存借字、本字、音义关系和原始书证。",
                "通假边界与书证须经专家复核后才能改为 approved。",
            ]
        )
    elif source_id == "zh_wikisource":
        conditions.extend(
            [
                "仅使用固定的官方转储或明确本地快照作为书证。",
                "履行 CC BY-SA 4.0 署名、许可链接、修改说明和相同方式共享义务。",
                "CC BY-SA 书证与 MIT 关系元数据必须分层隔离导出。",
            ]
        )
    return conditions


def evaluate_registry(
    registry_path: Path = REGISTRY_PATH,
) -> dict[str, Any]:
    document = json.loads(registry_path.read_text(encoding="utf-8"))
    entries = document.get("sources")
    if not isinstance(entries, list) or not entries:
        raise ValueError("登记表缺少 sources 数组")
    by_id = {entry["source_id"]: entry for entry in entries}

    decisions: list[dict[str, Any]] = []
    for source_id in CANDIDATE_SOURCE_IDS:
        if source_id not in by_id:
            raise ValueError(f"登记表缺少必要候选来源 {source_id}")
        entry = by_id[source_id]
        reasons = _denial_reasons(entry)
        allowed = not reasons
        decision = {
            "source_id": source_id,
            "name": entry["name"],
            "url": entry["url"],
            "snapshot": entry["snapshot"],
            "license": entry["license"],
            "upstream_source": entry["upstream_source"],
            "scraping_status": entry["scraping_status"],
            "review_status": entry["review"]["status"],
            "review_conclusion": entry["review"]["conclusion"],
            "release_allowed_by_registry": entry["release_allowed"],
            "quarantine_required": entry["quarantine_required"],
            "decision": "allowed_with_conditions" if allowed else "denied",
            "allowed_for_fixture": allowed,
            "allowed_for_release": bool(allowed and entry["release_allowed"]),
            "share_alike": entry["license"]["id"] == "CC-BY-SA-4.0",
            "reasons": reasons,
            "conditions": _candidate_conditions(source_id, entry) if allowed else [],
        }
        decisions.append(decision)

    denied_sources: list[dict[str, Any]] = []
    eligible_data_source_ids: list[str] = []
    for entry in entries:
        if entry.get("entry_kind") not in {"dataset", "candidate"}:
            continue
        reasons = _denial_reasons(entry)
        if reasons:
            denied_sources.append(
                {
                    "source_id": entry["source_id"],
                    "name": entry["name"],
                    "entry_kind": entry["entry_kind"],
                    "license_id": entry["license"]["id"],
                    "license_status": entry["license"]["status"],
                    "review_status": entry["review"]["status"],
                    "release_allowed": entry["release_allowed"],
                    "quarantine_required": entry["quarantine_required"],
                    "reasons": reasons,
                }
            )
        else:
            eligible_data_source_ids.append(entry["source_id"])

    allowed_candidates = [
        item["source_id"] for item in decisions if item["allowed_for_fixture"]
    ]
    denied_candidates = [
        item["source_id"] for item in decisions if not item["allowed_for_fixture"]
    ]
    forbidden_fixture_source_ids = sorted(
        set(denied_candidates)
        | {item["source_id"] for item in denied_sources}
    )

    return {
        "schema_version": "1.0.0",
        "gate_id": "allusion-tongjiazi-source-gate",
        "registry": {
            "path": relative_posix(registry_path),
            "registry_id": document.get("registry_id"),
            "updated_at": document.get("updated_at"),
            "sha256": sha256_file(registry_path),
        },
        "policy": {
            "default_fixture_allowed": False,
            "require_license_status": "clear",
            "require_review_status": "conditionally_approved",
            "require_release_allowed": True,
            "deny_scraping_statuses": sorted(SCRAPING_RISK_STATUSES),
            "rule": "被拒绝来源不得出现在任何夹具记录、证据或发布包中；夹具输出仍固定 release_allowed=false。",
        },
        "candidate_decisions": decisions,
        "allowed_fixture_source_ids": sorted(allowed_candidates),
        "forbidden_fixture_source_ids": forbidden_fixture_source_ids,
        "eligible_data_source_ids": sorted(eligible_data_source_ids),
        "denied_registry_sources": denied_sources,
        "summary": {
            "registry_data_entry_count": (
                len(eligible_data_source_ids) + len(denied_sources)
            ),
            "eligible_data_entry_count": len(eligible_data_source_ids),
            "denied_data_entry_count": len(denied_sources),
            "candidate_count": len(decisions),
            "allowed_candidate_count": len(allowed_candidates),
            "denied_candidate_count": len(denied_candidates),
        },
        "fixture_rule": "本轮只允许 allowed_fixture_source_ids 中的来源进入本地夹具；禁止来源数据不得进入任何夹具或发布包。",
    }


def write_report(report: dict[str, Any], path: Path = REPORT_PATH) -> bytes:
    content = canonical_json_bytes(report)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(content)
    return content


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="检查典故/通假字来源许可与上游门槛。")
    parser.add_argument("--registry", type=Path, default=REGISTRY_PATH)
    parser.add_argument("--out", type=Path, default=REPORT_PATH)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写文件，检查现有报告是否与确定性计算结果一致。",
    )
    args = parser.parse_args(argv)

    try:
        report = evaluate_registry(args.registry.resolve())
        expected = canonical_json_bytes(report)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"失败: {exc}", file=sys.stderr)
        return 1

    out_path = args.out.resolve()
    if args.check:
        if not out_path.exists() or out_path.read_bytes() != expected:
            print(f"门禁报告缺失或与重建结果不一致: {relative_posix(out_path)}", file=sys.stderr)
            return 1
    else:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_bytes(expected)

    summary = report["summary"]
    print(
        f"门禁完成: allowed_candidates={summary['allowed_candidate_count']} "
        f"denied_candidates={summary['denied_candidate_count']} "
        f"denied_data_entries={summary['denied_data_entry_count']}"
    )
    for item in report["candidate_decisions"]:
        print(
            f"- {item['source_id']}: {item['decision']} "
            f"(allowed_for_fixture={str(item['allowed_for_fixture']).lower()})"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
