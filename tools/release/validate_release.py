"""Validate a poetry-core release candidate directory and its review gate."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_RELEASE_ROOT = ROOT / "data" / "release" / "poetry-core"
DEFAULT_REVIEW_PATH = ROOT / "data" / "sources" / "review.json"

REQUIRED_MANIFEST_FIELDS = (
    "schema_version",
    "dataset_id",
    "name",
    "version",
    "release_channel",
    "created_at",
    "contract_version",
    "components",
    "sources",
)
ALLOWED_MANIFEST_FIELDS = set(REQUIRED_MANIFEST_FIELDS) | {
    "checksum",
    "compatibility",
    "notes",
}
REQUIRED_COMPONENT_FIELDS = (
    "name",
    "kind",
    "version",
    "path",
    "checksum",
    "source_ids",
)
ALLOWED_COMPONENT_FIELDS = set(REQUIRED_COMPONENT_FIELDS) | {"license"}
ALLOWED_SOURCE_REF_FIELDS = {
    "source_id",
    "title",
    "version",
    "url",
    "license",
    "snapshot",
}
ALLOWED_PROVENANCE = {
    "project_fixture",
    "public_domain_fixture",
    "licensed_real_subset",
}
ALLOWED_RELEASE_STATUS = {"candidate", "published"}
ALLOWED_KINDS = {
    "rhyme_table",
    "spectrum",
    "char_reading",
    "poetry",
    "lexicon",
    "allusion",
    "other",
}


def canonical_json_bytes(value: Any) -> bytes:
    text = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    return text.encode("utf-8")


def sha256_bytes(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def _load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def _is_checksum(value: Any) -> bool:
    return (
        isinstance(value, str)
        and value.startswith("sha256:")
        and len(value) == 7 + 64
        and all(character in "0123456789abcdef" for character in value[7:])
    )


def _expected_package_checksum(manifest: dict[str, Any]) -> str:
    seed = canonical_json_bytes(
        {
            "dataset_id": manifest.get("dataset_id"),
            "version": manifest.get("version"),
            "contract_version": manifest.get("contract_version"),
            "components": [
                {
                    "name": component.get("name"),
                    "kind": component.get("kind"),
                    "version": component.get("version"),
                    "path": component.get("path"),
                    "checksum": component.get("checksum"),
                    "source_ids": component.get("source_ids"),
                }
                for component in manifest.get("components", [])
                if isinstance(component, dict)
            ],
        }
    )
    return "sha256:" + sha256_bytes(seed)


def validate_release(
    release_root: Path = DEFAULT_RELEASE_ROOT,
    review_path: Path = DEFAULT_REVIEW_PATH,
    *,
    strict: bool = False,
) -> dict[str, Any]:
    errors: list[str] = []
    warnings: list[str] = []
    release_root = release_root.resolve()
    manifest_path = release_root / "manifest.json"
    release_manifest_path = release_root / "release_manifest.json"

    if not manifest_path.exists():
        return {
            "ok": False,
            "strict": strict,
            "errors": [f"缺少 manifest.json: {manifest_path}"],
            "warnings": [],
            "summary": {},
        }
    try:
        manifest_bytes = manifest_path.read_bytes()
        manifest = json.loads(manifest_bytes.decode("utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return {
            "ok": False,
            "strict": strict,
            "errors": [f"manifest.json 解析失败: {exc}"],
            "warnings": [],
            "summary": {},
        }
    if not isinstance(manifest, dict):
        return {
            "ok": False,
            "strict": strict,
            "errors": ["manifest.json 顶层必须是对象"],
            "warnings": [],
            "summary": {},
        }

    for field in REQUIRED_MANIFEST_FIELDS:
        if field not in manifest:
            errors.append(f"manifest.json 缺少字段 {field}")
    unexpected = sorted(set(manifest) - ALLOWED_MANIFEST_FIELDS)
    if unexpected:
        errors.append(f"manifest.json 含不允许的扩展字段: {unexpected}")
    if manifest.get("release_channel") not in {"stable", "beta", "nightly"}:
        errors.append("manifest.json release_channel 非法")
    if not _is_checksum(manifest.get("checksum")):
        errors.append("manifest.json checksum 格式非法")

    components = manifest.get("components")
    if not isinstance(components, list) or not components:
        errors.append("manifest.json components 必须是非空数组")
        components = []
    source_refs = manifest.get("sources")
    if not isinstance(source_refs, list) or not source_refs:
        errors.append("manifest.json sources 必须是非空数组")
        source_refs = []
    for index, source_ref in enumerate(source_refs):
        if not isinstance(source_ref, dict):
            errors.append(f"manifest.sources[{index}] 必须是对象")
            continue
        if "source_id" not in source_ref:
            errors.append(f"manifest.sources[{index}] 缺少 source_id")
        extra = sorted(set(source_ref) - ALLOWED_SOURCE_REF_FIELDS)
        if extra:
            errors.append(f"manifest.sources[{index}] 含额外字段: {extra}")

    try:
        review = _load_json(review_path)
        review_by_id = {
            entry["source_id"]: entry for entry in review.get("entries", [])
        }
    except (OSError, json.JSONDecodeError, KeyError, TypeError) as exc:
        review = {}
        review_by_id = {}
        errors.append(f"review.json 无法加载: {exc}")

    release_metadata: dict[str, Any] = {}
    if not release_manifest_path.exists():
        errors.append("缺少 release_manifest.json")
    else:
        try:
            release_metadata = _load_json(release_manifest_path)
        except (OSError, json.JSONDecodeError) as exc:
            errors.append(f"release_manifest.json 解析失败: {exc}")
            release_metadata = {}
        if not isinstance(release_metadata, dict):
            errors.append("release_manifest.json 顶层必须是对象")
            release_metadata = {}

    release_status = release_metadata.get("release_status")
    if release_status not in ALLOWED_RELEASE_STATUS:
        errors.append(f"release_manifest.release_status 非法: {release_status!r}")
    if release_metadata.get("dataset_id") != manifest.get("dataset_id"):
        errors.append("release_manifest 与 manifest 的 dataset_id 不一致")
    if release_metadata.get("version") != manifest.get("version"):
        errors.append("release_manifest 与 manifest 的 version 不一致")
    if release_metadata.get("package_checksum") != manifest.get("checksum"):
        errors.append("release_manifest.package_checksum 与 manifest.checksum 不一致")
    expected_manifest_checksum = "sha256:" + sha256_bytes(manifest_bytes)
    if release_metadata.get("manifest_checksum") != expected_manifest_checksum:
        errors.append("release_manifest.manifest_checksum 与 manifest.json 不一致")

    release_components_raw = release_metadata.get("components")
    release_components: dict[str, dict[str, Any]] = {}
    if not isinstance(release_components_raw, list) or not release_components_raw:
        errors.append("release_manifest.components 必须是非空数组")
    else:
        for index, item in enumerate(release_components_raw):
            if not isinstance(item, dict) or not item.get("name"):
                errors.append(f"release_manifest.components[{index}] 非法")
                continue
            release_components[item["name"]] = item

    manifest_component_names: set[str] = set()
    used_sources: set[str] = set()
    for index, component in enumerate(components):
        prefix = f"components[{index}]"
        if not isinstance(component, dict):
            errors.append(f"{prefix} 必须是对象")
            continue
        for field in REQUIRED_COMPONENT_FIELDS:
            if field not in component:
                errors.append(f"{prefix} 缺少字段 {field}")
        extra = sorted(set(component) - ALLOWED_COMPONENT_FIELDS)
        if extra:
            errors.append(f"{prefix} 含不允许字段: {extra}")
        name = component.get("name")
        if not isinstance(name, str) or not name:
            errors.append(f"{prefix}.name 必须是非空字符串")
            name = None
        elif name in manifest_component_names:
            errors.append(f"组件名重复: {name}")
        else:
            manifest_component_names.add(name)
        if component.get("kind") not in ALLOWED_KINDS:
            errors.append(f"{prefix}.kind 非法: {component.get('kind')!r}")
        if not _is_checksum(component.get("checksum")):
            errors.append(f"{prefix}.checksum 格式非法")
        source_ids = component.get("source_ids")
        if not isinstance(source_ids, list) or not source_ids:
            errors.append(f"{prefix}.source_ids 必须是非空数组")
            source_ids = []
        for source_id in source_ids:
            if not isinstance(source_id, str) or not source_id:
                errors.append(f"{prefix}.source_ids 含非法 source_id")
                continue
            used_sources.add(source_id)
            review_entry = review_by_id.get(source_id)
            if review_entry is None:
                errors.append(f"组件 {name} 引用未知来源: {source_id}")
                continue
            decision = review_entry.get("decision")
            if decision == "blocked":
                errors.append(f"组件 {name} 引用禁止来源: {source_id}")
            elif strict:
                if decision != "approved_for_release":
                    errors.append(f"严格模式阻断: {source_id} decision={decision}")
                if review_entry.get("signed_by_human") is not True:
                    errors.append(
                        f"严格模式阻断: {source_id} 未人工签字(signed_by_human=false)"
                    )
            else:
                if decision == "pending_human_review":
                    warnings.append(
                        f"candidate 告警: {source_id} 处于 pending_human_review"
                    )
                if review_entry.get("signed_by_human") is not True:
                    warnings.append(
                        f"candidate 告警: {source_id} 未人工签字，不得正式发布"
                    )

        component_path = component.get("path")
        if not isinstance(component_path, str) or not component_path:
            errors.append(f"{prefix}.path 必须是非空字符串")
        else:
            relative = Path(component_path)
            if relative.is_absolute() or ".." in relative.parts:
                errors.append(f"{prefix}.path 必须为包内安全相对路径: {component_path}")
            else:
                full_path = (release_root / relative).resolve()
                try:
                    full_path.relative_to(release_root)
                except ValueError:
                    errors.append(f"{prefix}.path 越出发布包: {component_path}")
                else:
                    if not full_path.exists():
                        errors.append(f"组件文件不存在: {component_path}")
                    else:
                        actual = "sha256:" + sha256_bytes(full_path.read_bytes())
                        if actual != component.get("checksum"):
                            errors.append(
                                f"组件 checksum 不匹配: {component_path} "
                                f"expected={component.get('checksum')} actual={actual}"
                            )

        if name:
            release_component = release_components.get(name)
            if release_component is None:
                errors.append(f"release_manifest 缺少组件元数据: {name}")
            else:
                if release_component.get("provenance") not in ALLOWED_PROVENANCE:
                    errors.append(
                        f"{name}: provenance 必须为 {sorted(ALLOWED_PROVENANCE)}"
                    )
                if release_component.get("release_status") != "candidate":
                    errors.append(f"{name}: 组件 release_status 必须为 candidate")
                for field in ("path", "checksum", "version", "source_ids", "license"):
                    if release_component.get(field) != component.get(field):
                        errors.append(
                            f"{name}: release_manifest.{field} 与 manifest 不一致"
                        )

    if release_components and set(release_components) != manifest_component_names:
        errors.append(
            "release_manifest 组件名集合与 manifest 不一致: "
            f"manifest={sorted(manifest_component_names)} "
            f"release={sorted(release_components)}"
        )

    manifest_source_ids: set[str] = set()
    for source_ref in source_refs:
        if isinstance(source_ref, dict) and isinstance(source_ref.get("source_id"), str):
            source_id = source_ref["source_id"]
            manifest_source_ids.add(source_id)
            review_entry = review_by_id.get(source_id)
            if review_entry is None:
                errors.append(f"manifest.sources 含未知来源: {source_id}")
            elif review_entry.get("decision") == "blocked":
                errors.append(f"manifest.sources 含禁止来源: {source_id}")
    if manifest_source_ids != used_sources:
        errors.append(
            "manifest.sources 必须恰好覆盖组件引用来源: "
            f"manifest={sorted(manifest_source_ids)} components={sorted(used_sources)}"
        )

    if components and isinstance(manifest.get("checksum"), str):
        expected_checksum = _expected_package_checksum(manifest)
        if manifest["checksum"] != expected_checksum:
            errors.append(
                f"整包 checksum 不匹配: expected={expected_checksum} "
                f"actual={manifest['checksum']}"
            )

    if strict:
        if review.get("signed_by_human") is not True:
            errors.append("严格模式阻断: review.json 顶层未人工签字")
        if release_metadata.get("signed_by_human") is not True:
            errors.append("严格模式阻断: release_manifest 未人工签字")
        if release_metadata.get("release_status") != "published":
            errors.append("严格模式阻断: release_status 仍为 candidate")

    errors = list(dict.fromkeys(errors))
    return {
        "ok": len(errors) == 0,
        "strict": strict,
        "errors": errors,
        "warnings": sorted(set(warnings)),
        "summary": {
            "dataset_id": manifest.get("dataset_id"),
            "version": manifest.get("version"),
            "release_status": release_status,
            "components": len(components),
            "used_sources": sorted(used_sources),
            "signed_by_human": bool(release_metadata.get("signed_by_human")),
            "error_count": len(errors),
            "warning_count": len(set(warnings)),
        },
    }


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="校验 release candidate 数据包。")
    parser.add_argument("--release-root", type=Path, default=DEFAULT_RELEASE_ROOT)
    parser.add_argument("--review", type=Path, default=DEFAULT_REVIEW_PATH)
    parser.add_argument(
        "--strict",
        action="store_true",
        help="要求全部来源 approved_for_release 且有人工签字，并要求 published。",
    )
    args = parser.parse_args(argv)

    result = validate_release(
        args.release_root, args.review, strict=args.strict
    )
    for warning in result["warnings"]:
        print(f"WARNING {warning}")
    for error in result["errors"]:
        print(f"ERROR {error}", file=sys.stderr)
    print(
        "RELEASE_VALIDATION "
        f"ok={str(result['ok']).lower()} strict={str(result['strict']).lower()} "
        f"errors={len(result['errors'])} warnings={len(result['warnings'])}"
    )
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
