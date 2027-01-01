"""Shared normalization, tokenization, and JSON helpers for the index pipeline."""

from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from pathlib import Path
from typing import Any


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
        return path.resolve().as_posix()


def normalize_label(value: Any) -> str:
    if not isinstance(value, str):
        return ""
    return unicodedata.normalize("NFC", value).strip()


def compact_text(value: Any) -> str:
    if not isinstance(value, str):
        return ""
    normalized = unicodedata.normalize("NFC", value).casefold()
    return "".join(
        character
        for character in normalized
        if unicodedata.category(character)[0] in {"L", "N", "M"}
    )


def _is_cjk(character: str) -> bool:
    codepoint = ord(character)
    return (
        0x3400 <= codepoint <= 0x4DBF
        or 0x4E00 <= codepoint <= 0x9FFF
        or 0xF900 <= codepoint <= 0xFAFF
        or 0x20000 <= codepoint <= 0x2EBEF
    )


def _cjk_ngrams(text: str, minimum: int = 2, maximum: int = 4) -> set[str]:
    tokens: set[str] = set()
    run: list[str] = []

    def flush() -> None:
        if len(run) < minimum:
            run.clear()
            return
        joined = "".join(run)
        for size in range(minimum, min(maximum, len(joined)) + 1):
            for start in range(0, len(joined) - size + 1):
                tokens.add(joined[start : start + size])
        run.clear()

    for character in text:
        if _is_cjk(character):
            run.append(character)
        else:
            flush()
    flush()
    return tokens


def tokenize_text(value: Any) -> set[str]:
    normalized = normalize_label(value).casefold()
    if not normalized:
        return set()
    compact = compact_text(normalized)
    tokens = _cjk_ngrams(compact)
    tokens.update(re.findall(r"[a-z0-9]+", normalized))
    return tokens


def record_word_text(record: dict[str, Any]) -> str:
    parts: list[str] = []
    for field in (
        "headword",
        "title",
        "author",
        "dynasty",
        "text",
        "definition",
        "allusion_fact",
        "work",
        "chapter",
        "genre",
        "reading",
    ):
        value = record.get(field)
        if isinstance(value, str) and value:
            parts.append(value)
    for field in (
        "aliases",
        "pos",
        "persons",
        "places",
        "rhyme_groups",
    ):
        value = record.get(field)
        if isinstance(value, list):
            parts.extend(item for item in value if isinstance(item, str) and item)
    citations = record.get("citations")
    if isinstance(citations, list):
        for citation in citations:
            if not isinstance(citation, dict):
                continue
            for field in ("work", "chapter", "author", "dynasty", "quote"):
                value = citation.get(field)
                if isinstance(value, str) and value:
                    parts.append(value)
    return " ".join(parts)


def record_meaning_text(record: dict[str, Any]) -> str:
    parts: list[str] = []
    for field in ("definition", "meaning_text", "allusion_fact", "reading"):
        value = record.get(field)
        if isinstance(value, str) and value:
            parts.append(value)
    for field in ("pos", "persons", "places"):
        value = record.get(field)
        if isinstance(value, list):
            parts.extend(item for item in value if isinstance(item, str) and item)
    return " ".join(parts)


def extract_rhyme_groups(raw: dict[str, Any]) -> list[str]:
    groups: set[str] = set()
    for field in ("rhyme_groups",):
        value = raw.get(field)
        if isinstance(value, list):
            for item in value:
                normalized = normalize_label(item)
                if normalized:
                    groups.add(normalized)
    for field in ("rhyme_group", "rhyme"):
        normalized = normalize_label(raw.get(field))
        if normalized:
            groups.add(normalized)
    lines = raw.get("lines")
    if isinstance(lines, list):
        for line in lines:
            if not isinstance(line, dict):
                continue
            for field in ("rhyme_group", "rhyme"):
                normalized = normalize_label(line.get(field))
                if normalized:
                    groups.add(normalized)
    return sorted(groups)
