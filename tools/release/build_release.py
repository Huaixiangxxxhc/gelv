"""Build the deterministic fixture-only poetry-core release candidate."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUTPUT = ROOT / "data" / "release" / "poetry-core"
REVIEW_PATH = ROOT / "data" / "sources" / "review.json"
REGISTRY_PATH = ROOT / "data" / "sources" / "registry.json"

SCHEMA_VERSION = "1.0.0"
CONTRACT_VERSION = "1.0.0"
DEFAULT_DATASET_ID = "poetry-core"
DEFAULT_VERSION = "release-candidate-2026-12-30"
DEFAULT_CREATED_AT = "2026-12-30"

RHYME_SOURCE = (
    ROOT
    / "crates"
    / "data-format"
    / "tests"
    / "fixtures"
    / "pack"
    / "components"
    / "rhyme_ping_shui_106.json"
)
SPECTRUM_SOURCE = (
    ROOT / "crates" / "metre-ext" / "tests" / "fixtures" / "ci_spectrum.json"
)
CHARS_SOURCE = ROOT / "data" / "fixtures" / "chars" / "unihan_normalized.json"
POETRY_SOURCE = ROOT / "data" / "manifests" / "poetry" / "normalized-works.json"
LEXICON_DIR = ROOT / "data" / "fixtures" / "lexicon"
ALLUSION_DIR = ROOT / "data" / "fixtures" / "allusion"

ALLOWED_PROVENANCE = {"project_fixture", "public_domain_fixture"}

COMPONENT_SPECS = (
    {
        "name": "rhyme_ping_shui_106",
        "kind": "rhyme_table",
        "version": "fixture-2026-12-30",
        "path": "components/rhyme_ping_shui_106.json",
        "source_ids": ["project_curated_rhyme_rules"],
        "license": "project-fixture",
        "provenance": "project_fixture",
        "source_path": RHYME_SOURCE,
    },
    {
        "name": "ci_spectrum_fixture",
        "kind": "spectrum",
        "version": "fixture-2026-12-30",
        "path": "components/spectrum_ci_fixture.json",
        "source_ids": ["licensed_spectrum_books_candidate"],
        "license": "public-domain-fixture",
        "provenance": "public_domain_fixture",
        "source_path": SPECTRUM_SOURCE,
        "transform": "spectrum_source_ids",
    },
    {
        "name": "chars_unihan_fixture",
        "kind": "char_reading",
        "version": "fixture-15.1.0",
        "path": "components/chars_unihan.json",
        "source_ids": ["unicode_unihan"],
        "license": "Unicode-3.0",
        "provenance": "project_fixture",
        "source_path": CHARS_SOURCE,
    },
    {
        "name": "poetry_fixture",
        "kind": "poetry",
        "version": "fixture-2026-12-29",
        "path": "components/poetry_normalized.json",
        "source_ids": ["shici_puppylab", "chinese_poetry"],
        "license": "Apache-2.0 AND MIT",
        "provenance": "public_domain_fixture",
        "source_path": POETRY_SOURCE,
    },
    {
        "name": "lexicon_original_layer",
        "kind": "lexicon",
        "version": "fixture-2026-12-30",
        "path": "components/lexicon_original_layer.json",
        "source_ids": ["zh_wikisource"],
        "license": "CC-BY-SA-4.0",
        "provenance": "public_domain_fixture",
        "source_path": LEXICON_DIR / "lexicon_original_layer.json",
    },
    {
        "name": "lexicon_curated_layer",
        "kind": "lexicon",
        "version": "fixture-2026-12-30",
        "path": "components/lexicon_curated_layer.json",
        "source_ids": ["zh_wiktionary", "zh_wikisource"],
        "license": "CC-BY-SA-4.0",
        "provenance": "public_domain_fixture",
        "source_path": LEXICON_DIR / "lexicon_curated_layer.json",
    },
    {
        "name": "lexicon_evidence",
        "kind": "lexicon",
        "version": "fixture-2026-12-30",
        "path": "components/lexicon_evidence.json",
        "source_ids": ["zh_wikisource", "zh_wiktionary"],
        "license": "CC-BY-SA-4.0",
        "provenance": "public_domain_fixture",
        "source_path": LEXICON_DIR / "lexicon_evidence.json",
    },
    {
        "name": "allusion_fixture",
        "kind": "allusion",
        "version": "fixture-2026-12-30",
        "path": "components/allusion_normalized.json",
        "source_ids": ["zh_wikisource"],
        "license": "CC-BY-SA-4.0",
        "provenance": "public_domain_fixture",
        "source_path": ALLUSION_DIR / "allusion_normalized.json",
    },
    {
        "name": "tongjiazi_fixture",
        "kind": "other",
        "version": "fixture-2026-12-30",
        "path": "components/tongjiazi_normalized.json",
        "source_ids": ["tongjiazi_resources", "zh_wikisource"],
        "license": "MIT AND CC-BY-SA-4.0",
        "provenance": "public_domain_fixture",
        "source_path": ALLUSION_DIR / "tongjiazi_normalized.json",
    },
)

SOURCE_VERSIONS = {
    "unicode_unihan": "fixture-15.1.0",
    "project_curated_rhyme_rules": "fixture-2026-12-30",
    "licensed_spectrum_books_candidate": "fixture-2026-12-30",
    "shici_puppylab": "fixture-2026-12-29",
    "chinese_poetry": "fixture-2026-12-29",
    "zh_wikisource": "fixture-2026-12-30",
    "zh_wiktionary": "fixture-2026-12-30",
    "tongjiazi_resources": "fixture-2026-12-30",
}


class ReleaseBuildError(ValueError):
    """Raised when inputs or generated release metadata are inconsistent."""


def canonical_json_bytes(value: Any) -> bytes:
    text = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    return text.encode("utf-8")


def sha256_bytes(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ReleaseBuildError(f"无法读取 {path}: {exc}") from exc


def _adapt_spectrum(document: dict[str, Any]) -> dict[str, Any]:
    book = document.get("book")
    if not isinstance(book, dict):
        raise ReleaseBuildError("spectrum fixture 缺少 book")
    book["source_id"] = "licensed_spectrum_books_candidate"
    book["edition"] = "公有领域/自拟测试夹具（release-candidate；非真实底本）"
    for tune in document.get("tunes", []):
        for variant in tune.get("variants", []):
            variant["source_ids"] = ["licensed_spectrum_books_candidate"]
    return document


def _prepare_component_payloads() -> dict[str, bytes]:
    payloads: dict[str, bytes] = {}
    for spec in COMPONENT_SPECS:
        source_path: Path = spec["source_path"]
        if not source_path.is_file():
            raise ReleaseBuildError(f"组件输入不存在: {source_path}")
        document = load_json(source_path)
        if spec.get("transform") == "spectrum_source_ids":
            if not isinstance(document, dict):
                raise ReleaseBuildError("spectrum fixture 顶层必须是对象")
            document = _adapt_spectrum(document)
        payloads[spec["name"]] = canonical_json_bytes(document)
    return payloads


def _package_checksum(metadata: dict[str, Any]) -> str:
    seed = canonical_json_bytes(
        {
            "dataset_id": metadata["dataset_id"],
            "version": metadata["version"],
            "contract_version": metadata["contract_version"],
            "components": [
                {
                    "name": component["name"],
                    "kind": component["kind"],
                    "version": component["version"],
                    "path": component["path"],
                    "checksum": component["checksum"],
                    "source_ids": component["source_ids"],
                }
                for component in metadata["components"]
            ],
        }
    )
    return "sha256:" + sha256_bytes(seed)


def build_release(
    *,
    dataset_id: str = DEFAULT_DATASET_ID,
    version: str = DEFAULT_VERSION,
    created_at: str = DEFAULT_CREATED_AT,
    component_overrides: dict[str, bytes] | None = None,
    component_version_overrides: dict[str, str] | None = None,
) -> dict[str, Any]:
    review = load_json(REVIEW_PATH)
    registry = load_json(REGISTRY_PATH)
    review_by_id = {entry["source_id"]: entry for entry in review["entries"]}
    registry_by_id = {entry["source_id"]: entry for entry in registry["sources"]}

    payloads = _prepare_component_payloads()
    overrides = component_overrides or {}
    version_overrides = component_version_overrides or {}
    for name, payload in overrides.items():
        if name not in payloads:
            raise ReleaseBuildError(f"未知组件覆盖: {name}")
        if not isinstance(payload, bytes):
            raise ReleaseBuildError(f"组件覆盖 {name} 必须是 bytes")
        payloads[name] = payload

    manifest_components: list[dict[str, Any]] = []
    release_components: list[dict[str, Any]] = []
    used_sources: set[str] = set()
    for spec in COMPONENT_SPECS:
        name = spec["name"]
        payload = payloads[name]
        checksum = "sha256:" + sha256_bytes(payload)
        component_version = version_overrides.get(name, spec["version"])
        for source_id in spec["source_ids"]:
            if source_id not in review_by_id:
                raise ReleaseBuildError(f"组件 {name} 引用未知来源 {source_id}")
            if source_id not in registry_by_id:
                raise ReleaseBuildError(f"组件 {name} 引用未登记来源 {source_id}")
            if review_by_id[source_id]["decision"] == "blocked":
                raise ReleaseBuildError(f"组件 {name} 引用禁止来源 {source_id}")
            used_sources.add(source_id)

        manifest_components.append(
            {
                "name": name,
                "kind": spec["kind"],
                "version": component_version,
                "path": spec["path"],
                "checksum": checksum,
                "source_ids": list(spec["source_ids"]),
                "license": spec["license"],
            }
        )
        release_components.append(
            {
                "name": name,
                "kind": spec["kind"],
                "version": component_version,
                "path": spec["path"],
                "checksum": checksum,
                "source_ids": list(spec["source_ids"]),
                "license": spec["license"],
                "provenance": spec["provenance"],
                "release_status": "candidate",
                "source_review_decisions": [
                    {
                        "source_id": source_id,
                        "decision": review_by_id[source_id]["decision"],
                        "signed_by_human": review_by_id[source_id][
                            "signed_by_human"
                        ],
                    }
                    for source_id in spec["source_ids"]
                ],
            }
        )

    if not used_sources:
        raise ReleaseBuildError("发布包没有来源")

    manifest_sources: list[dict[str, Any]] = []
    source_license: dict[str, str] = {}
    for component in manifest_components:
        for source_id in component["source_ids"]:
            source_license.setdefault(source_id, component["license"])
    for source_id in sorted(used_sources):
        registry_entry = registry_by_id[source_id]
        review_entry = review_by_id[source_id]
        source_ref: dict[str, Any] = {
            "source_id": source_id,
            "title": registry_entry["name"],
            "version": SOURCE_VERSIONS.get(source_id, version),
            "license": source_license[source_id],
        }
        if isinstance(registry_entry.get("url"), str) and registry_entry["url"]:
            source_ref["url"] = registry_entry["url"]
        if isinstance(review_entry.get("snapshot"), str) and review_entry["snapshot"]:
            source_ref["snapshot"] = review_entry["snapshot"]
        manifest_sources.append(source_ref)

    package_seed_metadata = {
        "dataset_id": dataset_id,
        "version": version,
        "contract_version": CONTRACT_VERSION,
        "components": manifest_components,
    }
    package_checksum = _package_checksum(package_seed_metadata)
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
    release_status = "published" if signed else "candidate"
    manifest = {
        "schema_version": SCHEMA_VERSION,
        "dataset_id": dataset_id,
        "name": "诗词格律核心数据集（release candidate 夹具包）",
        "version": version,
        "release_channel": "beta",
        "created_at": created_at,
        "contract_version": CONTRACT_VERSION,
        "components": manifest_components,
        "checksum": package_checksum,
        "sources": manifest_sources,
        "compatibility": {
            "min_core_version": "0.1.0",
            "min_app_version": "0.1.0",
        },
        "notes": (
            f"release_status={release_status}；包含项目自拟/公有领域夹具"
            + ("，已按用户授权完成许可签字（人工校勘签另记于 review_records）。" if signed else "，不代表真实上游底本已固定或人工签字完成。")
        ),
    }
    manifest_bytes = canonical_json_bytes(manifest)

    release_manifest = {
        "schema_version": SCHEMA_VERSION,
        "dataset_id": dataset_id,
        "version": version,
        "release_status": release_status,
        "release_ready": signed,
        "release_channel": "beta",
        "created_at": created_at,
        "contract_version": CONTRACT_VERSION,
        "manifest_path": "manifest.json",
        "manifest_checksum": "sha256:" + sha256_bytes(manifest_bytes),
        "package_checksum": package_checksum,
        "review_file": "data/sources/review.json",
        "review_id": review["review_id"],
        "signed_by_human": signed,
        **({"signed_by": signoff.get("signed_by", "用户（工作区授权）"), "signed_at": signoff.get("signed_at", created_at)} if signed else {}),
        "network_snapshot_status": "blocked_real_upstream_not_fixed",
        "source_review_summary": {
            "used_source_ids": sorted(used_sources),
            "approved_for_release": sorted(
                source_id
                for source_id in used_sources
                if review_by_id[source_id]["decision"] == "approved_for_release"
            ),
            "pending_human_review": sorted(
                source_id
                for source_id in used_sources
                if review_by_id[source_id]["decision"] == "pending_human_review"
            ),
            "blocked": [],
        },
        "components": release_components,
        "limitations": [
            "release_status=candidate，仅用于夹具与迁移逻辑验证，不得对外正式发布。",
            "真实上游底本/授权未固定，网络阻断事实见 data/sources/review.json。",
            "所有来源均未人工签字，pending_human_review 来源在 candidate 模式仅告警。",
            "lexicon 原文层、整理层和证据层保持独立组件，未混写。",
            "CC BY-SA 4.0 组件必须与宽松许可组件隔离导出。",
        ],
        "rollback": {
            "previous_version": None,
            "strategy": "原子替换 release 目录并保留旧版本 checksum；失败时按旧 manifest 回滚。",
        },
    }
    release_manifest_bytes = canonical_json_bytes(release_manifest)

    files: dict[str, bytes] = {
        "manifest.json": manifest_bytes,
        "release_manifest.json": release_manifest_bytes,
    }
    for spec in COMPONENT_SPECS:
        files[spec["path"]] = payloads[spec["name"]]

    return {
        "files": files,
        "manifest": manifest,
        "release_manifest": release_manifest,
        "dataset_id": dataset_id,
        "version": version,
        "package_checksum": package_checksum,
    }


def write_release(result: dict[str, Any], output_dir: Path = DEFAULT_OUTPUT) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    for relative_path, content in result["files"].items():
        target = output_dir / relative_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)


def check_release(result: dict[str, Any], output_dir: Path = DEFAULT_OUTPUT) -> list[str]:
    problems: list[str] = []
    for relative_path, expected in result["files"].items():
        target = output_dir / relative_path
        if not target.exists():
            problems.append(f"缺少发布文件: {relative_path}")
        elif target.read_bytes() != expected:
            problems.append(f"发布文件与重建结果不一致: {relative_path}")
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="构建 fixture-only release candidate 数据包。")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--version", default=DEFAULT_VERSION)
    parser.add_argument("--created-at", default=DEFAULT_CREATED_AT)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写文件，检查输出目录与确定性重建结果是否一致。",
    )
    args = parser.parse_args(argv)

    try:
        result = build_release(version=args.version, created_at=args.created_at)
    except ReleaseBuildError as exc:
        print(f"失败: {exc}", file=sys.stderr)
        return 1

    output_dir = args.out.resolve()
    if args.check:
        problems = check_release(result, output_dir)
        if problems:
            for problem in problems:
                print(problem, file=sys.stderr)
            return 1
        print(
            f"发布包检查通过: dataset_id={result['dataset_id']} "
            f"version={result['version']} checksum={result['package_checksum']}"
        )
        return 0

    write_release(result, output_dir)
    print(
        f"发布包生成完成: dataset_id={result['dataset_id']} "
        f"version={result['version']} "
        f"components={len(result['manifest']['components'])} "
        f"checksum={result['package_checksum']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
