#!/usr/bin/env python3
"""跨语言 FFI 冒烟测试（CX-005）：用 Python ctypes 加载 metre_ffi 动态库，走完 C ABI。

用法：
    python ctypes_smoke.py <metre_ffi.dll|libmetre_ffi.so|libmetre_ffi.dylib> <datapack.json>
"""
import ctypes
import json
import pathlib
import sys


def main() -> int:
    if len(sys.argv) < 3:
        print("用法: python ctypes_smoke.py <libmetre_ffi 路径> <datapack.json>")
        return 2
    lib_path, pack_path = sys.argv[1], sys.argv[2]

    lib = ctypes.CDLL(lib_path)
    lib.metre_ffi_abi_version.restype = ctypes.c_uint32
    lib.metre_pack_create.argtypes = [ctypes.c_char_p]
    lib.metre_pack_create.restype = ctypes.c_void_p
    lib.metre_pack_destroy.argtypes = [ctypes.c_void_p]
    lib.metre_validate.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lib.metre_validate.restype = ctypes.c_void_p
    lib.metre_string_free.argtypes = [ctypes.c_void_p]
    lib.metre_ffi_last_error.restype = ctypes.c_char_p

    abi = lib.metre_ffi_abi_version()
    assert abi == 1, f"unexpected abi_version: {abi}"

    pack = lib.metre_pack_create(pathlib.Path(pack_path).read_bytes())
    if not pack:
        print("metre_pack_create failed:", lib.metre_ffi_last_error().decode("utf-8"))
        return 1

    def call(request: dict) -> dict:
        payload = json.dumps(request, ensure_ascii=False).encode("utf-8")
        out = lib.metre_validate(pack, payload)
        try:
            raw = ctypes.string_at(out).decode("utf-8")
        finally:
            lib.metre_string_free(out)
        return json.loads(raw)

    try:
        r_pass = call({"text": "白日依山尽，黄河入海流。欲穷千里目，更上一层楼。"})
        assert r_pass["ok"] is True, r_pass
        assert r_pass["report"]["status"] == "pass", r_pass
        assert r_pass["report"]["recognized"]["form"] == "五言绝句"

        r_pending = call(
            {"text": "孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。", "include_explain": False}
        )
        assert r_pending["ok"] is True, r_pending
        assert r_pending["report"]["status"] == "pending", r_pending
        assert len(r_pending["report"]["reading_paths"]) >= 2

        r_empty = call({"text": ""})
        assert r_empty["ok"] is False and r_empty["error"]["code"] == "MISSING_FIELD", r_empty

        r_bad_profile = call({"text": "白日依山尽", "profile": "weird"})
        assert r_bad_profile["error"]["code"] == "INVALID_ARGUMENT", r_bad_profile
    finally:
        lib.metre_pack_destroy(pack)

    print(
        "CTYPES_SMOKE_OK: abi=%d pass=%s pending=%s paths=%d error_codes=%s"
        % (
            abi,
            r_pass["report"]["status"],
            r_pending["report"]["status"],
            len(r_pending["report"]["reading_paths"]),
            r_empty["error"]["code"] + "," + r_bad_profile["error"]["code"],
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
