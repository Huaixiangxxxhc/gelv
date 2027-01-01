"""Validate data/sources/registry.json with Python's standard library."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[3]
DEFAULT_REGISTRY = ROOT / "data" / "sources" / "registry.json"

REQUIRED_SOURCE_IDS = {
    "unicode_unihan",
    "zh_wikisource",
    "zh_wiktionary",
    "allusion_resource_database",
    "tongjiazi_resources",
    "shici_puppylab",
    "chinese_poetry",
    "cc_cedict",
    "wikimedia_zhwikisource_dump",
    "wikimedia_zhwiktionary_dump",
    "cihai_unihan_etl",
    "opencc",
    "lwl5219_ancient_chinese",
    "aeilot_ancient_chinese_dict_cli",
    "charlesix59_chinese_word_rhyme",
    "guyuefangpan_classical_chinese_dictionary",
    "ksanaforge_guhanyu",
    "abusilulei_oldspeak_collocation",
    "iris2hu_ancient_chinese_sense_annotation",
    "kanripo",
    "pingshui_rhyme_candidate",
    "cilin_zhengyun_candidate",
    "zhongyuan_yinyun_candidate",
    "zhonghua_xinyun_candidate",
    "zhonghua_tongyun_candidate",
    "licensed_spectrum_books_candidate",
    "licensed_qu_spectra_candidate",
    "medieval_phonology_research",
    "existing_rhyme_tables",
    "project_curated_rhyme_rules",
}

ENTRY_KINDS = {"dataset", "tool", "candidate"}
LICENSE_STATUSES = {
    "clear",
    "code_only",
    "missing",
    "unverified",
    "not_applicable",
}
REVIEW_STATUSES = {
    "conditionally_approved",
    "tools_only",
    "prohibited",
    "blocked_pending_source",
}
SCRAPING_STATUSES = {
    "not_scraping",
    "not_applicable",
    "scraping_based",
    "derived_from_unverified_scrape",
    "unknown",
}
SCRAPING_RISK_STATUSES = {"scraping_based", "derived_from_unverified_scrape"}


def _is_nonempty_string(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def validate_registry_data(document: dict[str, Any]) -> list[str]:
    errors: list[str] = []
    if not isinstance(document, dict):
        return ["登记表顶层必须是 JSON 对象"]

    for field in ("schema_version", "registry_id", "updated_at", "policy", "status_definitions"):
        if field not in document:
            errors.append(f"顶层缺少字段 {field!r}")
    policy = document.get("policy")
    if not isinstance(policy, dict):
        errors.append("policy 必须是对象")
    elif policy.get("default_release_allowed") is not False:
        errors.append("policy.default_release_allowed 必须为 false")

    sources = document.get("sources")
    if not isinstance(sources, list) or not sources:
        errors.append("sources 必须是非空数组")
        return errors

    seen_ids: set[str] = set()
    for index, entry in enumerate(sources):
        prefix = f"sources[{index}]"
        if not isinstance(entry, dict):
            errors.append(f"{prefix} 必须是对象")
            continue

        source_id = entry.get("source_id")
        if not _is_nonempty_string(source_id):
            errors.append(f"{prefix}.source_id 必须是非空字符串")
            source_id = "<missing>"
        elif source_id in seen_ids:
            errors.append(f"{prefix}.source_id 重复: {source_id}")
        else:
            seen_ids.add(source_id)
        prefix = f"{source_id}"

        required = (
            "name",
            "entry_kind",
            "url",
            "snapshot",
            "license",
            "upstream_source",
            "content_types",
            "roles",
            "acquisition_mode",
            "scraping_status",
            "review",
            "risks",
            "release_allowed",
            "release_gate",
            "quarantine_required",
        )
        for field in required:
            if field not in entry:
                errors.append(f"{prefix}: 缺少字段 {field!r}")

        if not _is_nonempty_string(entry.get("name")):
            errors.append(f"{prefix}.name 必须是非空字符串")
        if entry.get("entry_kind") not in ENTRY_KINDS:
            errors.append(f"{prefix}.entry_kind 非法: {entry.get('entry_kind')!r}")

        url = entry.get("url")
        if url is None:
            if not _is_nonempty_string(entry.get("url_note")):
                errors.append(f"{prefix}.url 为 null 时必须提供 url_note")
        elif not (isinstance(url, str) and url.startswith(("https://", "http://"))):
            errors.append(f"{prefix}.url 必须是 http(s) URL 或 null")

        snapshot = entry.get("snapshot")
        if not isinstance(snapshot, dict):
            errors.append(f"{prefix}.snapshot 必须是对象")
        else:
            for field in ("commit", "version", "fixed", "basis"):
                if field not in snapshot:
                    errors.append(f"{prefix}.snapshot 缺少字段 {field!r}")
            if snapshot.get("commit") is not None and not _is_nonempty_string(
                snapshot.get("commit")
            ):
                errors.append(f"{prefix}.snapshot.commit 必须是字符串或 null")
            if not _is_nonempty_string(snapshot.get("version")):
                errors.append(f"{prefix}.snapshot.version 必须是非空字符串")
            if not isinstance(snapshot.get("fixed"), bool):
                errors.append(f"{prefix}.snapshot.fixed 必须是布尔值")
            if snapshot.get("commit") and snapshot.get("fixed") is not True:
                errors.append(f"{prefix}: 有 commit 时 snapshot.fixed 应为 true")

        license_info = entry.get("license")
        license_status = None
        license_id = None
        if not isinstance(license_info, dict):
            errors.append(f"{prefix}.license 必须是对象")
        else:
            for field in ("id", "name", "url", "status", "scope_note"):
                if field not in license_info:
                    errors.append(f"{prefix}.license 缺少字段 {field!r}")
            license_status = license_info.get("status")
            license_id = license_info.get("id")
            if license_status not in LICENSE_STATUSES:
                errors.append(f"{prefix}.license.status 非法: {license_status!r}")
            if not _is_nonempty_string(license_info.get("name")):
                errors.append(f"{prefix}.license.name 必须是非空字符串")
            if not _is_nonempty_string(license_info.get("scope_note")):
                errors.append(f"{prefix}.license.scope_note 必须是非空字符串")
            if license_id is not None and not _is_nonempty_string(license_id):
                errors.append(f"{prefix}.license.id 必须是字符串或 null")

        for field in ("content_types", "roles", "risks"):
            value = entry.get(field)
            if not isinstance(value, list):
                errors.append(f"{prefix}.{field} 必须是数组")
            elif field == "risks" and not value:
                errors.append(f"{prefix}.risks 不得为空")
            elif any(not _is_nonempty_string(item) for item in value):
                errors.append(f"{prefix}.{field} 的元素必须是非空字符串")

        scraping_status = entry.get("scraping_status")
        if scraping_status not in SCRAPING_STATUSES:
            errors.append(f"{prefix}.scraping_status 非法: {scraping_status!r}")

        review = entry.get("review")
        review_status = None
        if not isinstance(review, dict):
            errors.append(f"{prefix}.review 必须是对象")
        else:
            for field in ("status", "conclusion", "reviewed_at", "reviewed_by"):
                if not _is_nonempty_string(review.get(field)):
                    errors.append(f"{prefix}.review.{field} 必须是非空字符串")
            review_status = review.get("status")
            if review_status not in REVIEW_STATUSES:
                errors.append(f"{prefix}.review.status 非法: {review_status!r}")

        release_allowed = entry.get("release_allowed")
        quarantine_required = entry.get("quarantine_required")
        if not isinstance(release_allowed, bool):
            errors.append(f"{prefix}.release_allowed 必须是布尔值")
        if not isinstance(quarantine_required, bool):
            errors.append(f"{prefix}.quarantine_required 必须是布尔值")
        if not _is_nonempty_string(entry.get("upstream_source")):
            errors.append(f"{prefix}.upstream_source 必须是非空字符串")
        if not _is_nonempty_string(entry.get("acquisition_mode")):
            errors.append(f"{prefix}.acquisition_mode 必须是非空字符串")
        if not _is_nonempty_string(entry.get("release_gate")):
            errors.append(f"{prefix}.release_gate 必须是非空字符串")

        if release_allowed is True:
            if license_status != "clear":
                errors.append(
                    f"{prefix}: release_allowed=true 时 license.status 必须为 'clear'"
                )
            if review_status != "conditionally_approved":
                errors.append(
                    f"{prefix}: release_allowed=true 时 review.status 必须为 "
                    "'conditionally_approved'"
                )
            if scraping_status in SCRAPING_RISK_STATUSES:
                errors.append(f"{prefix}: 抓取或未核验搬运来源不得允许发布")
            if entry.get("entry_kind") == "tool":
                errors.append(f"{prefix}: 工具条目不得作为数据发布项")

        if scraping_status in SCRAPING_RISK_STATUSES and quarantine_required is not True:
            errors.append(f"{prefix}: 抓取派生条目必须 quarantine_required=true")

        if license_status in {"missing", "unverified"} and quarantine_required is not True:
            errors.append(
                f"{prefix}: 许可缺失或未确认时必须 quarantine_required=true"
            )

        if (
            license_status == "code_only"
            and entry.get("entry_kind") == "dataset"
            and quarantine_required is not True
        ):
            errors.append(f"{prefix}: 仅代码许可的数据集必须隔离")

        if review_status == "tools_only" and entry.get("entry_kind") != "tool":
            errors.append(f"{prefix}: tools_only 只能用于 tool 条目")

        if license_status == "missing" and license_id is not None:
            errors.append(f"{prefix}: license.status=missing 时 license.id 应为 null")

    missing_required = sorted(REQUIRED_SOURCE_IDS - seen_ids)
    if missing_required:
        errors.append(f"登记表遗漏文档来源: {missing_required}")

    return errors


def summarize_registry(document: dict[str, Any]) -> dict[str, Any]:
    sources = document["sources"]
    return {
        "registry_id": document["registry_id"],
        "schema_version": document["schema_version"],
        "source_count": len(sources),
        "release_allowed_count": sum(
            1 for entry in sources if entry["release_allowed"] is True
        ),
        "conditionally_approved_count": sum(
            1
            for entry in sources
            if entry["review"]["status"] == "conditionally_approved"
        ),
        "tools_only_count": sum(
            1 for entry in sources if entry["review"]["status"] == "tools_only"
        ),
        "prohibited_count": sum(
            1 for entry in sources if entry["review"]["status"] == "prohibited"
        ),
        "blocked_pending_source_count": sum(
            1
            for entry in sources
            if entry["review"]["status"] == "blocked_pending_source"
        ),
        "quarantine_required_count": sum(
            1 for entry in sources if entry["quarantine_required"] is True
        ),
    }


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="校验数据源与许可证登记表。")
    parser.add_argument(
        "--registry",
        type=Path,
        default=DEFAULT_REGISTRY,
        help="登记表 JSON 路径。",
    )
    args = parser.parse_args(argv)

    try:
        document = json.loads(args.registry.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"无法解析登记表: {exc}", file=sys.stderr)
        return 1

    errors = validate_registry_data(document)
    if errors:
        for error in errors:
            print(f"错误: {error}", file=sys.stderr)
        return 1

    print(
        json.dumps(
            summarize_registry(document),
            ensure_ascii=False,
            indent=2,
            sort_keys=True,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
