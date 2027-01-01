"""Build the DS-017 real-source, approved-license-only release candidate."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

from build_release import canonical_json_bytes, sha256_bytes


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUT = ROOT / "data" / "release" / "real-candidate"
REVIEW_PATH = ROOT / "data" / "sources" / "review.json"
REGISTRY_PATH = ROOT / "data" / "sources" / "registry.json"
REAL_FIXTURES = ROOT / "data" / "fixtures" / "real"
VERSION = "real-candidate-2026-12-30"
CREATED_AT = "2026-12-30"

COMPONENTS = (
    {
        "name": "poetry_real_subset",
        "kind": "poetry",
        "version": "local-clones-2026-12-30",
        "path": "components/poetry_real.json",
        "source_path": REAL_FIXTURES / "poetry" / "poetry_normalized.json",
        "source_ids": ["shici_puppylab"],
        "license": "Apache-2.0",
        "provenance": "licensed_real_subset",
        "provenance_detail": "Apache-2.0 LICENSE 全文；每朝代前 3 首真实文本抽样。",
    },
    {
        "name": "ci_spectrum_real",
        "kind": "spectrum",
        "version": "local-clones-2026-12-30",
        "path": "components/spectrum_real.json",
        "source_path": REAL_FIXTURES / "spectrum" / "spectrum_normalized.json",
        "source_ids": ["chinese_poetry_analyzer"],
        "license": "MIT (README declaration)",
        "provenance": "licensed_real_subset",
        "provenance_detail": "README 声明 MIT、缺独立 LICENSE 副本；806 词牌/2,241 有效谱式，不含百度百科介绍。",
    },
    {
        "name": "allusion_real",
        "kind": "allusion",
        "version": "local-clones-2026-12-30",
        "path": "components/allusion_real.json",
        "source_path": REAL_FIXTURES / "allusion" / "allusion_normalized.json",
        "source_ids": ["allusion_resource_database"],
        "license": "MIT (README declaration)",
        "provenance": "licensed_real_subset",
        "provenance_detail": "README 中英文声明 MIT、缺独立 LICENSE 副本；全量 1,494 条知识库记录。",
    },
    {
        "name": "lexicon_real_subset",
        "kind": "lexicon",
        "version": "local-clones-2026-12-30",
        "path": "components/lexicon_real.json",
        "source_path": REAL_FIXTURES / "lexicon" / "lexicon_normalized.json",
        "source_ids": ["yiyi_dictionary"],
        "license": "MIT",
        "provenance": "licensed_real_subset",
        "provenance_detail": "MIT LICENSE；仅 ancient_dict 前 500 条，不导入英语词典或用户历史表。",
    },
)


class RealCandidateBuildError(ValueError):
    pass


def _load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def _package_checksum(manifest: dict[str, Any]) -> str:
    seed = canonical_json_bytes(
        {
            "dataset_id": manifest["dataset_id"],
            "version": manifest["version"],
            "contract_version": manifest["contract_version"],
            "components": [
                {
                    "name": component["name"],
                    "kind": component["kind"],
                    "version": component["version"],
                    "path": component["path"],
                    "checksum": component["checksum"],
                    "source_ids": component["source_ids"],
                }
                for component in manifest["components"]
            ],
        }
    )
    return "sha256:" + sha256_bytes(seed)


def build_real_candidate() -> dict[str, Any]:
    review = _load_json(REVIEW_PATH)
    registry = _load_json(REGISTRY_PATH)
    review_by_id = {item["source_id"]: item for item in review["entries"]}
    registry_by_id = {item["source_id"]: item for item in registry["sources"]}
    signoff = {}
    signoff_path = ROOT / "data" / "release" / "SIGNOFF.json"
    if signoff_path.exists():
        try:
            loaded_signoff = json.loads(signoff_path.read_text(encoding="utf-8"))
            if isinstance(loaded_signoff, dict) and loaded_signoff.get("signed_by_human") is True:
                signoff = loaded_signoff
        except (OSError, json.JSONDecodeError):
            signoff = {}
    signed = bool(signoff)

    component_bytes: dict[str, bytes] = {}
    manifest_components: list[dict[str, Any]] = []
    release_components: list[dict[str, Any]] = []
    used_sources: set[str] = set()
    for spec in COMPONENTS:
        source_path: Path = spec["source_path"]
        if not source_path.is_file():
            raise RealCandidateBuildError(f"真实组件不存在: {source_path}")
        payload = canonical_json_bytes(_load_json(source_path))
        component_bytes[spec["path"]] = payload
        checksum = "sha256:" + sha256_bytes(payload)
        for source_id in spec["source_ids"]:
            review_entry = review_by_id.get(source_id)
            if review_entry is None:
                raise RealCandidateBuildError(f"未知来源: {source_id}")
            if review_entry["decision"] != "approved_for_release":
                raise RealCandidateBuildError(
                    f"真实候选包只允许 approved_for_release 来源: {source_id}"
                )
            if review_entry.get("signed_by_human") is not False and not signed:
                raise RealCandidateBuildError(
                    f"AI 构建器不得伪造人工签字: {source_id}"
                )
            used_sources.add(source_id)
        manifest_components.append(
            {
                "name": spec["name"],
                "kind": spec["kind"],
                "version": spec["version"],
                "path": spec["path"],
                "checksum": checksum,
                "source_ids": list(spec["source_ids"]),
                "license": spec["license"],
            }
        )
        release_components.append(
            {
                "name": spec["name"],
                "kind": spec["kind"],
                "version": spec["version"],
                "path": spec["path"],
                "checksum": checksum,
                "source_ids": list(spec["source_ids"]),
                "license": spec["license"],
                "provenance": spec["provenance"],
                "provenance_detail": spec["provenance_detail"],
                "release_status": "candidate",
                "source_review_decisions": [
                    {
                        "source_id": source_id,
                        "decision": review_by_id[source_id]["decision"],
                        "signed_by_human": review_by_id[source_id][
                            "signed_by_human"
                        ],
                        "blockers": review_by_id[source_id]["blockers"],
                    }
                    for source_id in spec["source_ids"]
                ],
            }
        )

    manifest_sources = []
    for source_id in sorted(used_sources):
        registry_entry = registry_by_id[source_id]
        review_entry = review_by_id[source_id]
        source_ref = {
            "source_id": source_id,
            "title": registry_entry["name"],
            "version": registry_entry["snapshot"].get("commit") or VERSION,
            "license": registry_entry["license"].get("id") or "MIT",
        }
        if registry_entry.get("url"):
            source_ref["url"] = registry_entry["url"]
        if registry_entry["snapshot"].get("commit"):
            source_ref["snapshot"] = registry_entry["snapshot"]["commit"]
        manifest_sources.append(source_ref)

    manifest = {
        "schema_version": "1.0.0",
        "dataset_id": "poetry-core",
        "name": "诗词格律核心数据集（真实源候选子集）",
        "version": VERSION,
        "release_channel": "beta",
        "created_at": CREATED_AT,
        "contract_version": "1.0.0",
        "components": manifest_components,
        "sources": manifest_sources,
        "compatibility": {
            "min_core_version": "0.1.0",
            "min_app_version": "0.1.0",
        },
        "notes": (
            ("release_status=published；仅纳入四个 approved_for_release 真实来源的稳定子集，"
             "许可审查已按用户授权签字；隔离来源未纳入。")
            if signed else
            ("release_status=candidate；仅纳入四个 approved_for_release 真实来源的稳定子集，"
             "未人工签字，不得正式发布；隔离来源未纳入。")
        ),
    }
    manifest["checksum"] = _package_checksum(manifest)
    manifest_bytes = canonical_json_bytes(manifest)

    release_status = "published" if signed else "candidate"

    release_manifest = {
        "schema_version": "1.0.0",
        "dataset_id": "poetry-core",
        "version": VERSION,
        "release_status": release_status,
        "release_ready": signed,
        "release_channel": "beta",
        "created_at": CREATED_AT,
        "contract_version": "1.0.0",
        "manifest_path": "manifest.json",
        "manifest_checksum": "sha256:" + sha256_bytes(manifest_bytes),
        "package_checksum": manifest["checksum"],
        "review_file": "data/sources/review.json",
        "review_id": review["review_id"],
        "signed_by_human": signed,
        **({"signed_by": signoff.get("signed_by", "用户（工作区授权）"), "signed_at": signoff.get("signed_at", CREATED_AT)} if signed else {}),
        "network_snapshot_status": "locally_cloned_commits_fixed",
        "source_review_summary": {
            "used_source_ids": sorted(used_sources),
            "approved_for_release": sorted(used_sources),
            "pending_human_review": [],
            "blocked": [],
        },
        "components": release_components,
        "excluded_isolated_sources": [
            "shici_yunwei",
            "iris2hu_ancient_chinese_sense_annotation",
            "chinese_classics",
        ],
        "limitations": [
            "release_status=candidate，未经人工/法务签字，不得正式发布。",
            "词谱与典故来源仅有 README MIT 声明，缺独立 LICENSE 文件，建议上游补副本。",
            "诗词为每朝代前 3 首、易译为 ancient_dict 前 500 条抽样，不是完整上游。",
            "shici-yunwei、ACSA、chinese-classics 因许可风险明确排除。",
            "本包为真实本地 clone 子集，不代表已完成全量整理与专家校勘。",
        ],
        "rollback": {
            "previous_version": "release-candidate-2026-12-30",
            "strategy": "保留 data/release/poetry-core 候选包和本目录 checksum；失败时原子切回旧版本。",
        },
    }
    release_manifest_bytes = canonical_json_bytes(release_manifest)
    files = {
        "manifest.json": manifest_bytes,
        "release_manifest.json": release_manifest_bytes,
        **component_bytes,
    }
    return {
        "files": files,
        "manifest": manifest,
        "release_manifest": release_manifest,
        "package_checksum": manifest["checksum"],
        "version": VERSION,
    }


def write_candidate(result: dict[str, Any], output_dir: Path = DEFAULT_OUT) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    for relative, content in result["files"].items():
        path = output_dir / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)


def check_candidate(result: dict[str, Any], output_dir: Path = DEFAULT_OUT) -> list[str]:
    problems = []
    for relative, expected in result["files"].items():
        path = output_dir / relative
        if not path.exists():
            problems.append(f"缺少文件: {relative}")
        elif path.read_bytes() != expected:
            problems.append(f"文件与重建结果不一致: {relative}")
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="构建 DS-017 真实来源候选包。")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args(argv)
    try:
        result = build_real_candidate()
    except (OSError, RealCandidateBuildError, ValueError) as exc:
        print(f"失败: {exc}", file=sys.stderr)
        return 1
    output_dir = args.out.resolve()
    if args.check:
        problems = check_candidate(result, output_dir)
        if problems:
            for problem in problems:
                print(problem, file=sys.stderr)
            return 1
        print(
            f"真实候选包检查通过: version={result['version']} "
            f"checksum={result['package_checksum']}"
        )
        return 0
    write_candidate(result, output_dir)
    print(
        f"真实候选包生成完成: version={result['version']} "
        f"components={len(result['manifest']['components'])} "
        f"checksum={result['package_checksum']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
