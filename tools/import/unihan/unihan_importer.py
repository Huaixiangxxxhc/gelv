"""Offline Unihan readings/variants importer for the char-reading contract."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterator

from pinyin_utils import ParsedPinyin, PinyinError, parse_pinyin


ROOT = Path(__file__).resolve().parents[3]
SCHEMA_VERSION = "1.0.0"
SOURCE_ID = "unicode_unihan"
SOURCE_TITLE = "Unicode Han Database (Unihan)"
UNICODE_LICENSE_ID = "Unicode-3.0"
UNICODE_LICENSE_NAME = "Unicode License v3"
UNICODE_LICENSE_URL = "https://www.unicode.org/license.txt"
DEFAULT_UNICODE_VERSION = "15.1.0"

PINGZE_NOTE = "平仄为今音推导，入声与平水韵韵部待韵表数据接入后复核"

FIXTURE_READINGS_PATH = ROOT / "data" / "fixtures" / "chars" / "unihan_fixture_readings.txt"
FIXTURE_VARIANTS_PATH = ROOT / "data" / "fixtures" / "chars" / "unihan_fixture_variants.txt"
FIXTURE_NORMALIZED_PATH = (
    ROOT / "data" / "fixtures" / "chars" / "unihan_normalized.json"
)
FIXTURE_MANIFEST_PATH = (
    ROOT / "data" / "fixtures" / "chars" / "unihan_import_manifest.json"
)

READING_FIELDS = ("kMandarin", "kHanyuPinlu")
VARIANT_FIELDS = (
    "kTraditionalVariant",
    "kSimplifiedVariant",
    "kSemanticVariant",
    "kSpecializedSemanticVariant",
    "kZVariant",
)

CODEPOINT_PATTERN = re.compile(r"^U\+[0-9A-F]{4,6}$")
VARIANT_CODEPOINT_PATTERN = re.compile(r"U\+[0-9A-F]{4,6}")


class UnihanImportError(ValueError):
    """Raised when an input file violates the expected Unihan line format."""


@dataclass(frozen=True)
class UnihanRow:
    codepoint: str
    field: str
    value: str
    line_number: int


@dataclass
class FileStats:
    total_lines: int = 0
    comment_or_blank_lines: int = 0
    data_rows: int = 0
    used_rows: int = 0
    ignored_rows: int = 0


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


def codepoint_to_char(codepoint: str) -> str:
    if not CODEPOINT_PATTERN.fullmatch(codepoint):
        raise UnihanImportError(f"非法 Unicode 码位: {codepoint!r}")
    number = int(codepoint[2:], 16)
    if number > 0x10FFFF or 0xD800 <= number <= 0xDFFF:
        raise UnihanImportError(f"码位不是有效 Unicode 标量: {codepoint!r}")
    return chr(number)


def iter_unihan_rows(path: Path) -> Iterator[tuple[UnihanRow, FileStats]]:
    if not path.is_file():
        raise UnihanImportError(f"输入文件不存在: {path}")

    stats = FileStats()
    try:
        handle = path.open("r", encoding="utf-8-sig", newline="")
    except OSError as exc:
        raise UnihanImportError(f"无法打开输入文件 {path}: {exc}") from exc

    with handle:
        for line_number, raw_line in enumerate(handle, start=1):
            stats.total_lines += 1
            line = raw_line.rstrip("\r\n")
            if not line or line.lstrip().startswith("#"):
                stats.comment_or_blank_lines += 1
                continue

            parts = line.split("\t")
            if len(parts) != 3:
                raise UnihanImportError(
                    f"{path.name}:{line_number}: 应为 3 列制表符分隔，实际 {len(parts)} 列"
                )
            codepoint, field, value = parts
            if not CODEPOINT_PATTERN.fullmatch(codepoint):
                raise UnihanImportError(
                    f"{path.name}:{line_number}: 非法码位 {codepoint!r}"
                )
            codepoint_to_char(codepoint)
            if not field.startswith("k") or not re.fullmatch(r"k[A-Za-z0-9_]+", field):
                raise UnihanImportError(
                    f"{path.name}:{line_number}: 非法 Unihan 字段 {field!r}"
                )
            if not value:
                raise UnihanImportError(f"{path.name}:{line_number}: 字段值不得为空")

            stats.data_rows += 1
            yield (
                UnihanRow(
                    codepoint=codepoint,
                    field=field,
                    value=value,
                    line_number=line_number,
                ),
                stats,
            )


def extract_reading_tokens(field: str, value: str) -> list[str]:
    tokens = [token for token in re.split(r"[\s,;]+", value.strip()) if token]
    if field == "kHanyuPinlu":
        cleaned: list[str] = []
        for token in tokens:
            without_frequency = re.sub(r"\([^)]*\)$", "", token)
            if without_frequency:
                cleaned.append(without_frequency)
        tokens = cleaned
    return tokens


def extract_variant_codepoints(value: str) -> list[str]:
    return VARIANT_CODEPOINT_PATTERN.findall(value)


def parse_unihan_inputs(
    readings_path: Path, variants_path: Path
) -> dict[str, Any]:
    readings_by_codepoint: dict[str, dict[str, tuple[int, int, ParsedPinyin]]] = {}
    readings_stats = FileStats()
    reading_sequence = 0

    for row, stats in iter_unihan_rows(readings_path):
        readings_stats = stats
        if row.field not in READING_FIELDS:
            stats.ignored_rows += 1
            continue
        stats.used_rows += 1
        priority = 0 if row.field == "kMandarin" else 1

        tokens = extract_reading_tokens(row.field, row.value)
        if not tokens:
            raise UnihanImportError(
                f"{readings_path.name}:{row.line_number}: {row.field} 没有读音"
            )
        for token in tokens:
            try:
                parsed = parse_pinyin(token)
            except PinyinError as exc:
                raise UnihanImportError(
                    f"{readings_path.name}:{row.line_number}: "
                    f"{row.field} 值 {token!r} 无法解析：{exc}"
                ) from exc
            reading_sequence += 1
            bucket = readings_by_codepoint.setdefault(row.codepoint, {})
            existing = bucket.get(parsed.pinyin_numeric)
            candidate = (priority, reading_sequence, parsed)
            if existing is None or candidate[:2] < existing[:2]:
                bucket[parsed.pinyin_numeric] = candidate

    variants_by_codepoint: dict[str, set[str]] = {}
    variants_stats = FileStats()
    for row, stats in iter_unihan_rows(variants_path):
        variants_stats = stats
        if row.field not in VARIANT_FIELDS:
            stats.ignored_rows += 1
            continue
        stats.used_rows += 1
        target_codepoints = extract_variant_codepoints(row.value)
        if not target_codepoints:
            raise UnihanImportError(
                f"{variants_path.name}:{row.line_number}: "
                f"{row.field} 未包含 U+XXXX 码位"
            )
        target_chars = variants_by_codepoint.setdefault(row.codepoint, set())
        for target_codepoint in target_codepoints:
            if target_codepoint == row.codepoint:
                continue
            target_chars.add(codepoint_to_char(target_codepoint))

    ordered_readings: dict[str, list[ParsedPinyin]] = {}
    for codepoint, bucket in readings_by_codepoint.items():
        ordered = sorted(bucket.values(), key=lambda item: (item[0], item[1]))
        ordered_readings[codepoint] = [item[2] for item in ordered]

    ordered_variants = {
        codepoint: [
            character for character in sorted(chars, key=lambda item: ord(item))
        ]
        for codepoint, chars in variants_by_codepoint.items()
    }

    return {
        "readings_by_codepoint": ordered_readings,
        "variants_by_codepoint": ordered_variants,
        "readings_stats": readings_stats,
        "variants_stats": variants_stats,
    }


def _validate_unicode_version(version: str) -> str:
    if not isinstance(version, str) or not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise UnihanImportError(f"Unicode 版本格式应类似 15.1.0，实际为 {version!r}")
    return version


def _snapshot_digest(
    readings_path: Path,
    variants_path: Path,
    unicode_version: str,
) -> str:
    input_fingerprints = sorted(
        [
            (readings_path.name, sha256_file(readings_path)),
            (variants_path.name, sha256_file(variants_path)),
        ]
    )
    payload = [unicode_version, *[f"{name}:{digest}" for name, digest in input_fingerprints]]
    return "sha256:" + hashlib.sha256("\n".join(payload).encode("utf-8")).hexdigest()


def _field_mapping_report() -> list[dict[str, str]]:
    return [
        {
            "field": "kMandarin",
            "target": "readings[]",
            "policy": "主要普通话读音；统一重音符号与数字调号后输出 pinyin/pinyin_numeric。",
        },
        {
            "field": "kHanyuPinlu",
            "target": "readings[]",
            "policy": "多音候选；去除括号内频次，与 kMandarin 按 pinyin_numeric 去重。",
        },
        {
            "field": "kTraditionalVariant",
            "target": "variants[]",
            "policy": "提取 U+XXXX 码位并映射为字符。",
        },
        {
            "field": "kSimplifiedVariant",
            "target": "variants[]",
            "policy": "提取 U+XXXX 码位并映射为字符。",
        },
        {
            "field": "kSemanticVariant",
            "target": "variants[]",
            "policy": "提取 U+XXXX 码位，忽略 <k...> 等来源注记。",
        },
        {
            "field": "kSpecializedSemanticVariant",
            "target": "variants[]",
            "policy": "提取 U+XXXX 码位，忽略附加来源注记。",
        },
        {
            "field": "kZVariant",
            "target": "variants[]",
            "policy": "提取 U+XXXX 码位并与其他异体字段合并去重。",
        },
    ]


def generate_unihan_dataset(
    *,
    readings_path: Path = FIXTURE_READINGS_PATH,
    variants_path: Path = FIXTURE_VARIANTS_PATH,
    unicode_version: str = DEFAULT_UNICODE_VERSION,
    fixture_mode: bool = True,
    dataset_id: str | None = None,
    dataset_version: str | None = None,
    output_path: Path = FIXTURE_NORMALIZED_PATH,
    manifest_path: Path = FIXTURE_MANIFEST_PATH,
    root: Path = ROOT,
) -> dict[str, Any]:
    unicode_version = _validate_unicode_version(unicode_version)
    parsed = parse_unihan_inputs(readings_path, variants_path)
    readings_by_codepoint: dict[str, list[ParsedPinyin]] = parsed[
        "readings_by_codepoint"
    ]
    variants_by_codepoint: dict[str, list[str]] = parsed["variants_by_codepoint"]

    snapshot = _snapshot_digest(readings_path, variants_path, unicode_version)
    source_ref = {
        "source_id": SOURCE_ID,
        "title": SOURCE_TITLE,
        "version": unicode_version,
        "url": f"https://www.unicode.org/Public/{unicode_version}/ucd/Unihan.zip",
        "license": UNICODE_LICENSE_ID,
        "snapshot": snapshot,
    }
    dataset_id = dataset_id or (
        "chars-unihan-fixture" if fixture_mode else "chars-unihan"
    )
    dataset_version = dataset_version or (
        f"{unicode_version}-fixture" if fixture_mode else unicode_version
    )
    dataset_ref = {
        "id": dataset_id,
        "version": dataset_version,
        "schema_version": SCHEMA_VERSION,
    }

    records: list[dict[str, Any]] = []
    reading_count = 0
    variant_count = 0
    for codepoint in sorted(readings_by_codepoint, key=lambda item: int(item[2:], 16)):
        parsed_readings = readings_by_codepoint[codepoint]
        if not parsed_readings:
            continue

        reading_objects = [
            {
                "pinyin": reading.pinyin,
                "pinyin_numeric": reading.pinyin_numeric,
                "tone": reading.tone,
                "tone_class": reading.tone_class,
                "meaning_tags": [PINGZE_NOTE],
                "source_id": SOURCE_ID,
                "review_status": "pending",
            }
            for reading in parsed_readings
        ]
        variants = variants_by_codepoint.get(codepoint, [])
        reading_count += len(reading_objects)
        variant_count += len(variants)

        records.append(
            {
                "schema_version": SCHEMA_VERSION,
                "char": codepoint_to_char(codepoint),
                "unicode": codepoint,
                "variants": variants,
                "readings": reading_objects,
                "sources": [source_ref],
                "dataset_version": dataset_ref,
            }
        )

    normalized_bytes = canonical_json_bytes(records)
    normalized_sha256 = sha256_bytes(normalized_bytes)
    readings_stats: FileStats = parsed["readings_stats"]
    variants_stats: FileStats = parsed["variants_stats"]
    variant_only_count = len(set(variants_by_codepoint) - set(readings_by_codepoint))

    manifest = {
        "schema_version": SCHEMA_VERSION,
        "dataset": {
            "id": dataset_id,
            "version": dataset_version,
            "fixture_only": fixture_mode,
            "publication_status": (
                "fixture_only_not_for_release"
                if fixture_mode
                else "pending_release_review"
            ),
        },
        "source": {
            "source_id": SOURCE_ID,
            "name": SOURCE_TITLE,
            "unicode_version": unicode_version,
            "snapshot": snapshot,
            "official_download_url": (
                f"https://www.unicode.org/Public/{unicode_version}/ucd/Unihan.zip"
            ),
            "license": {
                "id": UNICODE_LICENSE_ID,
                "name": UNICODE_LICENSE_NAME,
                "url": UNICODE_LICENSE_URL,
                "attribution_note": "Unicode, Inc.；保留 Unicode License v3 声明与许可链接。",
            },
        },
        "field_mapping": _field_mapping_report(),
        "tone_policy": {
            "source": "仅依据 Unihan 现代普通话读音推导。",
            "tone_number_to_class": {
                "1": "阴平",
                "2": "阳平",
                "3": "上声",
                "4": "去声",
                "0_or_5": "轻声",
            },
            "tone_number_to_pingze": {
                "1": "平",
                "2": "平",
                "3": "仄",
                "4": "仄",
                "0_or_5": "?",
            },
            "review_status": "pending",
            "warning": PINGZE_NOTE,
            "rhyme_group": "omitted_pending_rhyme_table",
        },
        "limitations": [
            "Unihan 仅提供现代普通话读音，不能直接判定中古音或入声。",
            PINGZE_NOTE,
            "rhyme_group 暂缺省，不伪造平水韵或其他韵部。",
            "只有存在 kMandarin 或 kHanyuPinlu 读音的字符会输出；仅有异体关联的字符因 readings 最少 1 条而不输出。",
            "夹具是自拟的小型格式样例，不是 Unicode 官方完整快照。",
            "真实文件导入前须固定 Unicode 版本、文件摘要，并复核 Unicode License v3 归属说明。",
        ],
        "inputs": [
            {
                "role": "readings",
                "path": relative_posix(readings_path, root),
                "sha256": sha256_file(readings_path),
                "bytes": readings_path.stat().st_size,
                "total_lines": readings_stats.total_lines,
                "data_rows": readings_stats.data_rows,
                "used_rows": readings_stats.used_rows,
                "ignored_rows": readings_stats.ignored_rows,
            },
            {
                "role": "variants",
                "path": relative_posix(variants_path, root),
                "sha256": sha256_file(variants_path),
                "bytes": variants_path.stat().st_size,
                "total_lines": variants_stats.total_lines,
                "data_rows": variants_stats.data_rows,
                "used_rows": variants_stats.used_rows,
                "ignored_rows": variants_stats.ignored_rows,
            },
        ],
        "outputs": [
            {
                "role": "normalized_char_readings",
                "path": relative_posix(output_path, root),
                "sha256": normalized_sha256,
                "bytes": len(normalized_bytes),
                "record_count": len(records),
                "reading_count": reading_count,
                "variant_count": variant_count,
            }
        ],
        "stats": {
            "record_count": len(records),
            "reading_count": reading_count,
            "variant_count": variant_count,
            "variant_only_codepoints_skipped": variant_only_count,
        },
    }
    manifest_bytes = canonical_json_bytes(manifest)

    return {
        "normalized_bytes": normalized_bytes,
        "manifest_bytes": manifest_bytes,
        "normalized_sha256": normalized_sha256,
        "manifest_sha256": sha256_bytes(manifest_bytes),
        "record_count": len(records),
        "reading_count": reading_count,
        "variant_count": variant_count,
        "output_path": output_path,
        "manifest_path": manifest_path,
    }


def _write_result(result: dict[str, Any]) -> None:
    output_path: Path = result["output_path"]
    manifest_path: Path = result["manifest_path"]
    output_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(result["normalized_bytes"])
    manifest_path.write_bytes(result["manifest_bytes"])


def _check_result(result: dict[str, Any]) -> list[str]:
    problems: list[str] = []
    expected = (
        (result["output_path"], result["normalized_bytes"]),
        (result["manifest_path"], result["manifest_bytes"]),
    )
    for path, expected_bytes in expected:
        if not path.exists():
            problems.append(f"缺少输出文件: {relative_posix(path)}")
        elif path.read_bytes() != expected_bytes:
            problems.append(
                f"输出文件与确定性重建结果不一致: {relative_posix(path)}"
            )
    return problems


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(
        description="离线导入 Unihan 字音与异体字属性并输出 char-reading JSON。"
    )
    parser.add_argument(
        "--fixture",
        action="store_true",
        help="读取 data/fixtures/chars 下的本地夹具（无输入参数时的默认模式）。",
    )
    parser.add_argument("--readings", type=Path, help="Unihan_Readings.txt 路径。")
    parser.add_argument("--variants", type=Path, help="Unihan_Variants.txt 路径。")
    parser.add_argument("--output", type=Path, help="规范化 JSON 输出路径。")
    parser.add_argument("--manifest", type=Path, help="导入清单输出路径。")
    parser.add_argument(
        "--unicode-version",
        help=f"Unicode 版本；夹具默认 {DEFAULT_UNICODE_VERSION}，外部文件必须显式提供。",
    )
    parser.add_argument("--dataset-id", help="覆盖输出 dataset_version.id。")
    parser.add_argument("--dataset-version", help="覆盖输出 dataset_version.version。")
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写文件，检查现有输出是否与确定性重建结果逐字节一致。",
    )
    args = parser.parse_args(argv)

    external_mode = args.readings is not None or args.variants is not None
    if args.fixture and external_mode:
        parser.error("--fixture 不能与 --readings/--variants 同时使用")
    if external_mode and (args.readings is None or args.variants is None):
        parser.error("外部模式必须同时提供 --readings 和 --variants")

    try:
        if external_mode:
            if not args.unicode_version:
                parser.error("外部文件模式必须显式提供 --unicode-version")
            if args.output is None or args.manifest is None:
                parser.error("外部文件模式必须提供 --output 和 --manifest")
            readings_path = args.readings.resolve()
            variants_path = args.variants.resolve()
            output_path = args.output.resolve()
            manifest_path = args.manifest.resolve()
            unicode_version = args.unicode_version
            fixture_mode = False
        else:
            readings_path = FIXTURE_READINGS_PATH
            variants_path = FIXTURE_VARIANTS_PATH
            output_path = (
                args.output.resolve() if args.output is not None else FIXTURE_NORMALIZED_PATH
            )
            manifest_path = (
                args.manifest.resolve() if args.manifest is not None else FIXTURE_MANIFEST_PATH
            )
            unicode_version = args.unicode_version or DEFAULT_UNICODE_VERSION
            fixture_mode = True

        result = generate_unihan_dataset(
            readings_path=readings_path,
            variants_path=variants_path,
            unicode_version=unicode_version,
            fixture_mode=fixture_mode,
            dataset_id=args.dataset_id,
            dataset_version=args.dataset_version,
            output_path=output_path,
            manifest_path=manifest_path,
        )
    except UnihanImportError as exc:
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
            f"{result['record_count']} 个字符，"
            f"{result['reading_count']} 条读音，"
            f"{result['variant_count']} 个异体关联，"
            f"normalized-sha256={result['normalized_sha256']}，"
            f"manifest-sha256={result['manifest_sha256']}"
        )
        return 0

    _write_result(result)
    print(
        "生成完成: "
        f"{result['record_count']} 个字符，"
        f"{result['reading_count']} 条读音，"
        f"{result['variant_count']} 个异体关联，"
        f"normalized-sha256={result['normalized_sha256']}，"
        f"manifest-sha256={result['manifest_sha256']}"
    )
    print(f"输出: {relative_posix(output_path)}")
    print(f"清单: {relative_posix(manifest_path)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
