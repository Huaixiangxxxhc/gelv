"""Logical-layer migration, rollback, bad-package, and user-work drill."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

from build_release import build_release, canonical_json_bytes, write_release
from validate_release import validate_release


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_REPORT = (
    ROOT
    / "data"
    / "release"
    / "drills"
    / "migration-rollback-drill.json"
)
V1_VERSION = "release-candidate-2026-12-30"
V2_VERSION = "release-candidate-2026-12-31"
CHANGED_COMPONENT = "rhyme_ping_shui_106"
CHANGED_COMPONENT_PATH = "components/rhyme_ping_shui_106.json"


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _file_hashes(directory: Path) -> dict[str, str]:
    return {
        path.relative_to(directory).as_posix(): sha256_file(path)
        for path in sorted(directory.rglob("*"))
        if path.is_file()
    }


def _package_bytes(result: dict[str, Any]) -> int:
    return sum(len(content) for content in result["files"].values())


def _timed(
    function: Callable[[], Any],
) -> tuple[Any, float]:
    started = time.perf_counter()
    value = function()
    return value, round((time.perf_counter() - started) * 1000, 3)


def _install(
    result: dict[str, Any],
    packages_root: Path,
    runtime_root: Path,
) -> Path:
    package_dir = packages_root / f"poetry-core-{result['version']}"
    write_release(result, package_dir)
    _switch_current(runtime_root, package_dir, result)
    return package_dir


def _switch_current(
    runtime_root: Path,
    package_dir: Path,
    result: dict[str, Any],
) -> None:
    runtime_root.mkdir(parents=True, exist_ok=True)
    pointer = runtime_root / "current.json"
    document = {
        "schema_version": "1.0.0",
        "dataset_id": result["dataset_id"],
        "version": result["version"],
        "package_path": package_dir.relative_to(runtime_root).as_posix()
        if package_dir.is_relative_to(runtime_root)
        else str(package_dir),
        "package_checksum": result["package_checksum"],
    }
    temp_pointer = runtime_root / "current.json.tmp"
    temp_pointer.write_bytes(canonical_json_bytes(document))
    os.replace(temp_pointer, pointer)


def _current(runtime_root: Path) -> dict[str, Any]:
    return json.loads(
        (runtime_root / "current.json").read_text(encoding="utf-8")
    )


def _make_v2_component(v1_result: dict[str, Any]) -> bytes:
    component = json.loads(
        v1_result["files"][CHANGED_COMPONENT_PATH].decode("utf-8")
    )
    component["rhyme_system"]["version"] = "fixture-2026-12-31-v2"
    return canonical_json_bytes(component)


def run_drill(report_path: Path | None = DEFAULT_REPORT) -> dict[str, Any]:
    release_root = ROOT / "data" / "release"
    release_root.mkdir(parents=True, exist_ok=True)
    executed_at = (
        datetime.now(timezone.utc)
        .replace(microsecond=0)
        .isoformat()
        .replace("+00:00", "Z")
    )
    steps: list[dict[str, Any]] = []

    with tempfile.TemporaryDirectory(
        prefix=".drill-", dir=str(release_root)
    ) as temp_dir:
        work_root = Path(temp_dir)
        runtime_root = work_root / "runtime"
        packages_root = runtime_root / "packages"
        user_work_dir = work_root / "user"
        user_work_dir.mkdir(parents=True, exist_ok=True)
        user_work_path = user_work_dir / "sample_work.json"
        sample_work = {
            "schema_version": "1.0.0",
            "work_id": "user-work-drill-001",
            "title": "本地用户演练作品",
            "author": "本地用户",
            "text": "白日依山尽，黄河入海流。",
        }
        user_work_path.write_bytes(canonical_json_bytes(sample_work))
        user_hash_before = sha256_file(user_work_path)

        v1_result, build_v1_ms = _timed(lambda: build_release(version=V1_VERSION))
        steps.append(
            {
                "step": "build_v1",
                "status": "pass",
                "duration_ms": build_v1_ms,
                "bytes": _package_bytes(v1_result),
                "version": V1_VERSION,
                "package_checksum": v1_result["package_checksum"],
            }
        )

        v2_component_bytes = _make_v2_component(v1_result)
        v2_result, build_v2_ms = _timed(
            lambda: build_release(
                version=V2_VERSION,
                created_at="2026-12-31",
                component_overrides={CHANGED_COMPONENT: v2_component_bytes},
                component_version_overrides={
                    CHANGED_COMPONENT: "fixture-2026-12-31"
                },
            )
        )
        steps.append(
            {
                "step": "build_v2",
                "status": "pass",
                "duration_ms": build_v2_ms,
                "bytes": _package_bytes(v2_result),
                "version": V2_VERSION,
                "package_checksum": v2_result["package_checksum"],
                "changed_component": CHANGED_COMPONENT,
            }
        )

        installed_v1, install_v1_ms = _timed(
            lambda: _install(v1_result, packages_root, runtime_root)
        )
        validation_v1 = validate_release(installed_v1, strict=False)
        if not validation_v1["ok"]:
            raise RuntimeError(f"v1 安装校验失败: {validation_v1['errors']}")
        v1_hashes_before = _file_hashes(installed_v1)
        steps.append(
            {
                "step": "install_v1",
                "status": "pass",
                "duration_ms": install_v1_ms,
                "bytes": _package_bytes(v1_result),
                "installed_version": _current(runtime_root)["version"],
                "validation_ok": True,
            }
        )

        def update_to_v2() -> tuple[Path, dict[str, Any]]:
            installed = _install(v2_result, packages_root, runtime_root)
            validation = validate_release(installed, strict=False)
            if not validation["ok"]:
                raise RuntimeError(f"v2 更新校验失败: {validation['errors']}")
            return installed, validation

        (installed_v2, validation_v2), update_v2_ms = _timed(update_to_v2)
        current_after_update = _current(runtime_root)
        user_hash_after_update = sha256_file(user_work_path)
        steps.append(
            {
                "step": "update_v2",
                "status": "pass",
                "duration_ms": update_v2_ms,
                "bytes": _package_bytes(v2_result),
                "installed_version": current_after_update["version"],
                "validation_ok": True,
            }
        )

        def rollback_to_v1() -> dict[str, Any]:
            _switch_current(runtime_root, installed_v1, v1_result)
            return validate_release(installed_v1, strict=False)

        rollback_validation, rollback_v1_ms = _timed(rollback_to_v1)
        v1_hashes_after = _file_hashes(installed_v1)
        current_after_rollback = _current(runtime_root)
        user_hash_after_rollback = sha256_file(user_work_path)
        steps.append(
            {
                "step": "rollback_v1",
                "status": "pass" if rollback_validation["ok"] else "fail",
                "duration_ms": rollback_v1_ms,
                "bytes": _package_bytes(v1_result),
                "installed_version": current_after_rollback["version"],
                "validation_ok": rollback_validation["ok"],
                "sha256_restored": v1_hashes_before == v1_hashes_after,
            }
        )

        bad_dir = work_root / "bad-package"
        write_release(v2_result, bad_dir)
        tampered = bad_dir / "components" / "chars_unihan.json"
        tampered.write_bytes(tampered.read_bytes() + b" ")

        def attempt_bad_update() -> dict[str, Any]:
            validation = validate_release(bad_dir, strict=False)
            if validation["ok"]:
                _switch_current(runtime_root, bad_dir, v2_result)
            return validation

        bad_validation, bad_attempt_ms = _timed(attempt_bad_update)
        current_after_bad = _current(runtime_root)
        v1_hashes_after_bad = _file_hashes(installed_v1)
        user_hash_after_bad = sha256_file(user_work_path)
        steps.append(
            {
                "step": "bad_package_rejected",
                "status": "pass" if not bad_validation["ok"] else "fail",
                "duration_ms": bad_attempt_ms,
                "bytes": sum(
                    path.stat().st_size for path in bad_dir.rglob("*") if path.is_file()
                ),
                "rejected": not bad_validation["ok"],
                "error_count": len(bad_validation["errors"]),
            }
        )

    checks = {
        "v1_install_valid": validation_v1["ok"],
        "v2_update_valid": validation_v2["ok"],
        "rollback_v1_valid": rollback_validation["ok"],
        "v1_sha256_restored": v1_hashes_before == v1_hashes_after,
        "v1_hashes_before": v1_hashes_before,
        "v1_hashes_after_rollback": v1_hashes_after,
        "bad_package_rejected": not bad_validation["ok"],
        "bad_package_errors": bad_validation["errors"],
        "old_version_preserved_after_bad_update": (
            current_after_bad["version"] == V1_VERSION
            and v1_hashes_after_bad == v1_hashes_before
        ),
        "preserved_version_after_bad_attempt": current_after_bad["version"],
        "user_work_unchanged": (
            user_hash_before
            == user_hash_after_update
            == user_hash_after_rollback
            == user_hash_after_bad
        ),
        "user_work_sha256_before": user_hash_before,
        "user_work_sha256_after_update": user_hash_after_update,
        "user_work_sha256_after_rollback": user_hash_after_rollback,
        "user_work_sha256_after_bad_attempt": user_hash_after_bad,
        "current_version_after_update": current_after_update["version"],
        "current_version_after_rollback": current_after_rollback["version"],
        "current_version_after_bad_attempt": current_after_bad["version"],
    }
    passed = all(
        checks[key]
        for key in (
            "v1_install_valid",
            "v2_update_valid",
            "rollback_v1_valid",
            "v1_sha256_restored",
            "bad_package_rejected",
            "old_version_preserved_after_bad_update",
            "user_work_unchanged",
        )
    )
    report = {
        "schema_version": "1.0.0",
        "drill_id": "ds-013-migration-rollback",
        "executed_at": executed_at,
        "scope": "logical_layer_only",
        "device_execution": {
            "android": {
                "executed": False,
                "reason": "本机无 Android SDK 与真机工具链",
            },
            "ios": {
                "executed": False,
                "reason": "本机非 macOS，无 Xcode/archive 工具链",
            },
            "windows": {
                "executed": False,
                "reason": "本机未完成 VS C++ 安装包构建与真机安装验收",
            },
        },
        "versions": {
            "v1": {
                "version": V1_VERSION,
                "package_checksum": v1_result["package_checksum"],
                "component_changed": CHANGED_COMPONENT,
                "changed_component_checksum": v1_result["manifest"]["components"][0][
                    "checksum"
                ],
            },
            "v2": {
                "version": V2_VERSION,
                "package_checksum": v2_result["package_checksum"],
                "component_changed": CHANGED_COMPONENT,
                "changed_component_checksum": v2_result["manifest"]["components"][0][
                    "checksum"
                ],
            },
        },
        "steps": steps,
        "checks": checks,
        "passed": passed,
        "notes": [
            "本报告是逻辑层演练结果，不代表 Android/iOS/Windows 安装包或真机验收。",
            "用户作品使用本地示例 JSON，更新/回滚/坏包尝试前后逐字节一致。",
            "坏包仅在临时副本中篡改字节，校验失败后当前版本保持 v1。",
        ],
    }
    if report_path is not None:
        report_path.parent.mkdir(parents=True, exist_ok=True)
        report_path.write_bytes(canonical_json_bytes(report))
    return report


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="执行数据包迁移/回滚/坏包逻辑演练。")
    parser.add_argument("--out", type=Path, default=DEFAULT_REPORT)
    args = parser.parse_args(argv)

    try:
        report = run_drill(args.out.resolve())
    except Exception as exc:
        print(f"演练失败: {exc}", file=sys.stderr)
        return 1
    print(
        f"演练完成: passed={str(report['passed']).lower()} "
        f"v1_sha256_restored={report['checks']['v1_sha256_restored']} "
        f"bad_package_rejected={report['checks']['bad_package_rejected']} "
        f"user_work_unchanged={report['checks']['user_work_unchanged']}"
    )
    print(f"报告: {args.out}")
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
