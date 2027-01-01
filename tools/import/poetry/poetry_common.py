"""Shared normalization helpers for the local poetry fixture adapters."""

from __future__ import annotations

import hashlib
import json
import unicodedata
from pathlib import Path
from typing import Any, Iterable


class FixtureError(ValueError):
    """Raised when a local input fixture violates the documented contract."""


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise FixtureError(f"无法读取 JSON 输入 {path}: {exc}") from exc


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


def relative_posix(path: Path, root: Path) -> str:
    try:
        return path.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        return path.name


def require_nonempty_string(value: Any, field: str, context: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise FixtureError(f"{context}: 字段 {field!r} 必须是非空字符串")
    if "\x00" in value:
        raise FixtureError(f"{context}: 字段 {field!r} 不得包含 NUL 字符")
    return value.strip()


def normalize_paragraphs(paragraphs: Iterable[str], context: str) -> list[str]:
    normalized: list[str] = []
    for index, paragraph in enumerate(paragraphs):
        if not isinstance(paragraph, str):
            raise FixtureError(f"{context}: paragraphs[{index}] 必须是字符串")
        text = unicodedata.normalize("NFC", paragraph)
        text = text.replace("\r\n", "\n").replace("\r", "\n")
        text = "\n".join(line.rstrip() for line in text.split("\n"))
        text = text.strip("\n")
        if not text:
            raise FixtureError(f"{context}: paragraphs[{index}] 不得为空")
        if "\x00" in text:
            raise FixtureError(f"{context}: 原文不得包含 NUL 字符")
        normalized.append(text)
    if not normalized:
        raise FixtureError(f"{context}: 原文段落不得为空")
    return normalized


def normalize_text(value: str | list[str], context: str) -> tuple[str, list[str]]:
    if isinstance(value, str):
        lines = normalize_paragraphs(value.splitlines(), context)
    elif isinstance(value, list):
        raw_lines: list[str] = []
        for index, paragraph in enumerate(value):
            if not isinstance(paragraph, str):
                raise FixtureError(f"{context}: paragraphs[{index}] 必须是字符串")
            text = unicodedata.normalize("NFC", paragraph)
            text = text.replace("\r\n", "\n").replace("\r", "\n")
            if "\n" in text:
                raw_lines.extend(text.split("\n"))
            else:
                raw_lines.append(text)
        lines = normalize_paragraphs(raw_lines, context)
    else:
        raise FixtureError(f"{context}: 原文必须是字符串或字符串列表")

    text = "\n".join(lines)
    if not text.strip():
        raise FixtureError(f"{context}: 原文不得为空")
    return text, lines


def stable_digest(*parts: str, length: int = 20) -> str:
    seed = "\x1f".join(parts).encode("utf-8")
    return sha256_bytes(seed)[:length]


def make_record(
    *,
    title: str,
    author: str,
    dynasty: str,
    genre: str,
    original_text: str | list[str],
    source_id: str,
    source_version: str,
    source_item_id: str,
    source_file: str,
    registry_entry: dict[str, Any],
    fixture_only: bool,
) -> dict[str, Any]:
    title = require_nonempty_string(title, "title", source_item_id)
    author = require_nonempty_string(author, "author", source_item_id)
    dynasty = require_nonempty_string(dynasty, "dynasty", source_item_id)
    genre = require_nonempty_string(genre, "genre", source_item_id)
    source_version = require_nonempty_string(source_version, "version", source_id)
    source_item_id = require_nonempty_string(source_item_id, "source_item_id", source_id)

    text, lines = normalize_text(original_text, f"{source_id}/{source_item_id}")
    if not fixture_only:
        raise FixtureError(
            "当前 DS-002 初版只接受 fixture_only=true 的本地夹具，"
            "真实上游文件必须先固定版本并完成发布审核"
        )

    record_id = "poem_" + stable_digest(source_id, source_item_id)
    # 不同来源可能按联或按句分行；作品身份只忽略换行，不改动字词与标点。
    identity_text = text.replace("\n", "")
    work_id = "work_" + stable_digest(dynasty, author, title, identity_text)

    registry_snapshot = registry_entry["snapshot"]
    registry_license = registry_entry["license"]

    return {
        "id": record_id,
        "work_id": work_id,
        "title": title,
        "author": author,
        "dynasty": dynasty,
        "genre": genre,
        "text": text,
        "lines": lines,
        "source": {
            "source_id": source_id,
            "version": source_version,
            "snapshot_commit": registry_snapshot["commit"],
            "license": {
                "id": registry_license["id"],
                "name": registry_license["name"],
                "url": registry_license["url"],
                "status": registry_license["status"],
            },
            "source_item_id": source_item_id,
            "source_file": source_file,
            "fixture_only": fixture_only,
        },
    }


def fallback_item_id(
    *,
    source_id: str,
    title: str,
    author: str,
    dynasty: str,
    text: str,
) -> str:
    return f"{source_id}:{dynasty}:{author}:{title}:{stable_digest(text, length=12)}"
