"""Pinyin tone parsing and modern Mandarin to ping-ze derivation."""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass


COMBINING_TO_TONE = {
    "\u0304": 1,  # macron
    "\u0301": 2,  # acute
    "\u030c": 3,  # caron
    "\u0300": 4,  # grave
}
TONE_TO_COMBINING = {tone: mark for mark, tone in COMBINING_TO_TONE.items()}
TONE_CLASS_BY_NUMBER = {
    1: "阴平",
    2: "阳平",
    3: "上声",
    4: "去声",
    0: "轻声",
    5: "轻声",
}
TONE_BY_NUMBER = {
    1: "平",
    2: "平",
    3: "仄",
    4: "仄",
    0: "?",
    5: "?",
}


class PinyinError(ValueError):
    """Raised when a kMandarin or kHanyuPinlu syllable cannot be normalized."""


@dataclass(frozen=True)
class ParsedPinyin:
    pinyin: str
    pinyin_numeric: str
    tone_number: int | None
    tone: str
    tone_class: str


def _apply_tone_mark(base: str, tone_number: int) -> str:
    if tone_number not in TONE_TO_COMBINING:
        return base

    lower = base.lower()
    index: int | None = None
    for preferred in ("a", "o", "e"):
        if preferred in lower:
            index = lower.index(preferred)
            break

    if index is None:
        iu_index = lower.find("iu")
        ui_index = lower.find("ui")
        if iu_index >= 0:
            index = iu_index + 1
        elif ui_index >= 0:
            index = ui_index + 1
        else:
            vowel_indices = [
                position
                for position, character in enumerate(lower)
                if character in "iuüê"
            ]
            if vowel_indices:
                index = vowel_indices[-1]

    if index is None:
        for consonant in ("m", "n"):
            if consonant in lower:
                index = lower.index(consonant)
                break

    if index is None:
        return base

    vowel = base[index]
    toned = unicodedata.normalize(
        "NFC",
        unicodedata.normalize("NFD", vowel) + TONE_TO_COMBINING[tone_number],
    )
    return base[:index] + toned + base[index + 1 :]


def parse_pinyin(raw_value: str) -> ParsedPinyin:
    """Normalize accented or numbered pinyin and derive a provisional tone."""

    if not isinstance(raw_value, str):
        raise PinyinError("拼音必须是字符串")
    value = raw_value.strip().lower()
    if not value:
        raise PinyinError("拼音不得为空")

    value = value.replace("u:", "ü").replace("v", "ü")

    numeric_tone: int | None = None
    match = re.search(r"([0-5])$", value)
    if match:
        numeric_tone = int(match.group(1))
        value = value[:-1]
    if not value:
        raise PinyinError(f"拼音缺少音节: {raw_value!r}")

    decomposed = unicodedata.normalize("NFD", value)
    accent_tones: list[int] = []
    base_characters: list[str] = []
    for character in decomposed:
        tone = COMBINING_TO_TONE.get(character)
        if tone is None:
            base_characters.append(character)
        else:
            accent_tones.append(tone)

    unique_accent_tones = set(accent_tones)
    if len(unique_accent_tones) > 1:
        raise PinyinError(f"拼音包含冲突的声调符号: {raw_value!r}")
    accent_tone = accent_tones[0] if accent_tones else None

    if (
        numeric_tone is not None
        and numeric_tone not in (0, 5)
        and accent_tone is not None
        and numeric_tone != accent_tone
    ):
        raise PinyinError(f"数字调号与声调符号冲突: {raw_value!r}")

    base = unicodedata.normalize("NFC", "".join(base_characters))
    if not base or not all(character.isalpha() for character in base):
        raise PinyinError(f"拼音包含无法识别字符: {raw_value!r}")

    tone_number = numeric_tone if numeric_tone is not None else accent_tone
    if tone_number in (1, 2, 3, 4):
        display = _apply_tone_mark(base, tone_number)
        numeric = f"{base}{tone_number}"
        tone = TONE_BY_NUMBER[tone_number]
        tone_class = TONE_CLASS_BY_NUMBER[tone_number]
    elif tone_number in (0, 5):
        display = base
        numeric = f"{base}{tone_number}"
        tone = TONE_BY_NUMBER[tone_number]
        tone_class = TONE_CLASS_BY_NUMBER[tone_number]
    else:
        display = base
        numeric = base
        tone = "?"
        tone_class = "未定"

    return ParsedPinyin(
        pinyin=display,
        pinyin_numeric=numeric,
        tone_number=tone_number,
        tone=tone,
        tone_class=tone_class,
    )
