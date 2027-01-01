"""Build deterministic normalized poetry data from local-only fixtures."""

from __future__ import annotations

import argparse
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

from chinese_poetry_adapter import load_chinese_poetry_fixture
from poetry_common import (
    FixtureError,
    canonical_json_bytes,
    load_json,
    relative_posix,
    sha256_bytes,
    sha256_file,
)
from puppylab_adapter import load_puppylab_fixture


ROOT = Path(__file__).resolve().parents[3]
REGISTRY_PATH = ROOT / "data" / "sources" / "registry.json"
OUTPUT_DIR = ROOT / "data" / "manifests" / "poetry"
NORMALIZED_PATH = OUTPUT_DIR / "normalized-works.json"
MANIFEST_PATH = OUTPUT_DIR / "import-manifest.json"

FIXTURE_SPECS = (
    {
        "adapter": "puppylab",
        "source_id": "shici_puppylab",
        "path": ROOT
        / "data"
        / "fixtures"
        / "poetry"
        / "shici_puppylab"
        / "fixture_snapshot.json",
    },
    {
        "adapter": "chinese_poetry",
        "source_id": "chinese_poetry",
        "path": ROOT
        / "data"
        / "fixtures"
        / "poetry"
        / "chinese_poetry"
        / "fixture_snapshot.json",
    },
)


def generate_dataset(root: Path = ROOT) -> dict[str, Any]:
    registry_path = root / "data" / "sources" / "registry.json"
    registry = load_json(registry_path)
    registry_by_id = {entry["source_id"]: entry for entry in registry["sources"]}

    records: list[dict[str, Any]] = []
    inputs: list[dict[str, Any]] = []
    source_versions: list[str] = []

    for spec in FIXTURE_SPECS:
        source_id = spec["source_id"]
        registry_entry = registry_by_id.get(source_id)
        if registry_entry is None:
            raise FixtureError(f"登记表缺少导入来源 {source_id!r}")
        if registry_entry.get("entry_kind") != "dataset":
            raise FixtureError(f"来源 {source_id!r} 不是数据源条目")

        fixture_path = root / spec["path"].relative_to(ROOT)
        if spec["adapter"] == "puppylab":
            source_records, input_summary = load_puppylab_fixture(
                fixture_path,
                repo_root=root,
                registry_entry=registry_entry,
            )
        elif spec["adapter"] == "chinese_poetry":
            source_records, input_summary = load_chinese_poetry_fixture(
                fixture_path,
                repo_root=root,
                registry_entry=registry_entry,
            )
        else:
            raise FixtureError(f"未知适配器 {spec['adapter']!r}")

        records.extend(source_records)
        source_versions.append(input_summary["version"])
        inputs.append(
            {
                "source_id": source_id,
                "path": relative_posix(fixture_path, root),
                "sha256": sha256_file(fixture_path),
                "version": input_summary["version"],
                "fixture_only": True,
                "record_count": len(source_records),
            }
        )

    records.sort(
        key=lambda record: (
            record["source"]["source_id"],
            record["source"]["source_item_id"],
            record["id"],
        )
    )

    record_ids = [record["id"] for record in records]
    if len(record_ids) != len(set(record_ids)):
        raise FixtureError("规范化记录 ID 发生重复；请检查 source_item_id")

    unique_versions = sorted(set(source_versions))
    if len(unique_versions) != 1:
        raise FixtureError(f"夹具版本不一致: {unique_versions}")
    dataset_version = unique_versions[0]

    source_counts = Counter(record["source"]["source_id"] for record in records)
    work_to_sources: dict[str, set[str]] = defaultdict(set)
    for record in records:
        work_to_sources[record["work_id"]].add(record["source"]["source_id"])

    cross_source_groups = [
        {"work_id": work_id, "source_ids": sorted(source_ids)}
        for work_id, source_ids in sorted(work_to_sources.items())
        if len(source_ids) > 1
    ]

    dataset_block = {
        "dataset_id": "poetry-local-fixtures",
        "dataset_version": dataset_version,
        "description": "DS-002 本地格式夹具规范化结果，用于验证字段、稳定 ID 和可重复构建。",
        "fixture_only": True,
        "release_allowed": False,
        "release_note": "仅含模拟输入与公有领域示例，不包含真实上游抓取结果，禁止发布。",
    }

    normalized = {
        "schema_version": "1.0.0",
        "dataset": dataset_block,
        "records": records,
    }
    normalized_bytes = canonical_json_bytes(normalized)

    source_summaries: list[dict[str, Any]] = []
    for spec in FIXTURE_SPECS:
        source_id = spec["source_id"]
        registry_entry = registry_by_id[source_id]
        source_summaries.append(
            {
                "source_id": source_id,
                "version": source_versions[FIXTURE_SPECS.index(spec)],
                "record_count": source_counts[source_id],
                "registry_snapshot_commit": registry_entry["snapshot"]["commit"],
                "license_id": registry_entry["license"]["id"],
                "license_status": registry_entry["license"]["status"],
                "registry_release_allowed": registry_entry["release_allowed"],
                "fixture_release_allowed": False,
            }
        )

    manifest = {
        "schema_version": "1.0.0",
        "dataset": dataset_block,
        "generator": {
            "tool": "tools/import/poetry/build_fixture_dataset.py",
            "runtime": "Python standard library only",
            "network_access": False,
        },
        "inputs": inputs,
        "outputs": [
            {
                "path": relative_posix(NORMALIZED_PATH, ROOT),
                "sha256": sha256_bytes(normalized_bytes),
                "bytes": len(normalized_bytes),
                "record_count": len(records),
                "unique_work_count": len(work_to_sources),
            }
        ],
        "sources": source_summaries,
        "cross_source_work_groups": cross_source_groups,
        "id_policy": {
            "id": "poem_<20 hex>，由 source_id 与 source_item_id 的 SHA-256 稳定生成",
            "work_id": "work_<20 hex>，由朝代、作者、篇名与忽略换行后的规范化原文的 SHA-256 稳定生成",
            "ordering": "按 source_id、source_item_id、id 排序",
            "text_normalization": "NFC、CRLF/CR 转 LF、去除行尾空白与首尾换行，不改动字词和标点",
        },
    }
    manifest_bytes = canonical_json_bytes(manifest)

    return {
        "normalized_bytes": normalized_bytes,
        "manifest_bytes": manifest_bytes,
        "normalized_sha256": sha256_bytes(normalized_bytes),
        "manifest_sha256": sha256_bytes(manifest_bytes),
        "record_count": len(records),
        "unique_work_count": len(work_to_sources),
        "source_counts": dict(sorted(source_counts.items())),
        "dataset_version": dataset_version,
    }


def _write_result(result: dict[str, Any]) -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    NORMALIZED_PATH.write_bytes(result["normalized_bytes"])
    MANIFEST_PATH.write_bytes(result["manifest_bytes"])


def _check_result(result: dict[str, Any]) -> list[str]:
    problems: list[str] = []
    expected = (
        (NORMALIZED_PATH, result["normalized_bytes"]),
        (MANIFEST_PATH, result["manifest_bytes"]),
    )
    for path, expected_bytes in expected:
        if not path.exists():
            problems.append(f"缺少输出文件: {relative_posix(path, ROOT)}")
        elif path.read_bytes() != expected_bytes:
            problems.append(f"输出文件与确定性重建结果不一致: {relative_posix(path, ROOT)}")
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(
        description="把本地诗词语料夹具规范化为稳定 JSON，并生成来源/许可证清单。"
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写文件，仅检查现有输出是否与确定性重建结果逐字节一致。",
    )
    args = parser.parse_args(argv)

    try:
        result = generate_dataset()
    except FixtureError as exc:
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
            f"{result['record_count']} 条记录，"
            f"{result['unique_work_count']} 个作品，"
            f"normalized-sha256={result['normalized_sha256']}，"
            f"manifest-sha256={result['manifest_sha256']}"
        )
        return 0

    _write_result(result)
    print(
        "生成完成: "
        f"{result['record_count']} 条记录，"
        f"{result['unique_work_count']} 个作品，"
        f"normalized-sha256={result['normalized_sha256']}，"
        f"manifest-sha256={result['manifest_sha256']}"
    )
    print(f"输出: {relative_posix(NORMALIZED_PATH, ROOT)}")
    print(f"清单: {relative_posix(MANIFEST_PATH, ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
