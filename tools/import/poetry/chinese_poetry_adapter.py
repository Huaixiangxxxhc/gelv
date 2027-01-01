"""Adapter for the local chinese-poetry-format fixture."""

from __future__ import annotations

from pathlib import Path
from typing import Any

from poetry_common import (
    FixtureError,
    fallback_item_id,
    load_json,
    make_record,
    relative_posix,
    require_nonempty_string,
)


SOURCE_ID = "chinese_poetry"


def _extract_text(item: dict[str, Any], context: str) -> str | list[str]:
    for field in ("paragraphs", "lines", "body", "content", "text"):
        if field in item:
            value = item[field]
            if isinstance(value, (str, list)):
                return value
            raise FixtureError(f"{context}: 字段 {field!r} 必须是字符串或列表")
    raise FixtureError(f"{context}: 缺少 paragraphs/lines/body/content/text")


def load_chinese_poetry_fixture(
    path: Path,
    *,
    repo_root: Path,
    registry_entry: dict[str, Any],
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    document = load_json(path)
    if not isinstance(document, dict):
        raise FixtureError("chinese_poetry 夹具顶层必须是对象")
    if document.get("fixture_only") is not True:
        raise FixtureError("chinese_poetry 夹具必须显式标记 fixture_only=true")

    snapshot = document.get("snapshot")
    if not isinstance(snapshot, dict):
        raise FixtureError("chinese_poetry 夹具缺少 snapshot 对象")
    if snapshot.get("source_id") != SOURCE_ID:
        raise FixtureError(
            f"chinese_poetry 夹具 source_id 应为 {SOURCE_ID!r}，实际为 {snapshot.get('source_id')!r}"
        )

    version = require_nonempty_string(snapshot.get("version"), "snapshot.version", SOURCE_ID)
    declared_license = require_nonempty_string(
        snapshot.get("license_id"), "snapshot.license_id", SOURCE_ID
    )
    registry_license_id = registry_entry["license"]["id"]
    if declared_license != registry_license_id:
        raise FixtureError(
            f"{SOURCE_ID}: 夹具许可 {declared_license!r} 与登记表 {registry_license_id!r} 不一致"
        )

    collection = document.get("collection")
    if not isinstance(collection, dict):
        raise FixtureError("chinese_poetry 夹具缺少 collection 默认元数据对象")
    default_dynasty = require_nonempty_string(
        collection.get("dynasty"), "collection.dynasty", SOURCE_ID
    )
    default_genre = require_nonempty_string(
        collection.get("genre"), "collection.genre", SOURCE_ID
    )

    items = document.get("items")
    if not isinstance(items, list) or not items:
        raise FixtureError("chinese_poetry 夹具必须包含非空 items 列表")

    source_file = relative_posix(path, repo_root)
    records: list[dict[str, Any]] = []
    for index, item in enumerate(items):
        context = f"{SOURCE_ID}.items[{index}]"
        if not isinstance(item, dict):
            raise FixtureError(f"{context}: 条目必须是对象")

        title = require_nonempty_string(item.get("title"), "title", context)
        author = require_nonempty_string(item.get("author"), "author", context)
        dynasty = require_nonempty_string(
            item.get("dynasty", default_dynasty), "dynasty", context
        )
        genre = require_nonempty_string(item.get("genre", default_genre), "genre", context)
        original_text = _extract_text(item, context)
        item_id = item.get("id")
        if not isinstance(item_id, str) or not item_id.strip():
            fallback_text = (
                original_text
                if isinstance(original_text, str)
                else "\n".join(original_text)
            )
            item_id = fallback_item_id(
                source_id=SOURCE_ID,
                title=title,
                author=author,
                dynasty=dynasty,
                text=fallback_text,
            )

        records.append(
            make_record(
                title=title,
                author=author,
                dynasty=dynasty,
                genre=genre,
                original_text=original_text,
                source_id=SOURCE_ID,
                source_version=version,
                source_item_id=item_id,
                source_file=source_file,
                registry_entry=registry_entry,
                fixture_only=True,
            )
        )

    return records, {
        "source_id": SOURCE_ID,
        "path": source_file,
        "version": version,
        "record_count": len(records),
    }
