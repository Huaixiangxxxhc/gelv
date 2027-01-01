# ADR-0002：共享核心 FFI 契约

- 状态：已采纳
- 日期：2026-12-30
- 负责人：Codex（技术负责人）
- 关联任务：`CX-005`
- 依据：[功能矩阵](../release/functional-matrix.md)、[ADR-0001](0001-tech-selection-and-repo-layout.md)

## 1. 背景

Android、iOS 与桌面端必须复用同一套 Rust 规则内核（`crates/metre-core`）与版本化数据包，才能满足“三端一致性”验收。`CX-005` 要求提供三端可调用的共享核心接口与 FFI 契约，并保证错误类型和结构化结果在三端映射一致。

## 2. 决策

### 2.1 稳定 C ABI（`crates/metre-ffi`）

以 `extern "C"` 导出 6 个函数，产物为 `cdylib` + `rlib`（`metre_ffi.dll` / `libmetre_ffi.so` / `libmetre_ffi.dylib`）：

| 函数 | 作用 |
| --- | --- |
| `uint32_t metre_ffi_abi_version(void)` | 返回 ABI 版本（当前 `1`），不兼容变更必须递增 |
| `MetrePack *metre_pack_create(const char *datapack_json)` | 由数据包 JSON 创建只读句柄；失败返回 `NULL`，原因见 `metre_ffi_last_error()` |
| `void metre_pack_destroy(MetrePack *pack)` | 释放句柄；空指针安全 |
| `char *metre_validate(const MetrePack *pack, const char *request_json)` | 校验：返回 JSON 信封（见 2.2），调用方必须 `metre_string_free` |
| `void metre_string_free(char *ptr)` | 释放库返回的字符串；空指针安全 |
| `const char *metre_ffi_last_error(void)` | 返回当前线程最近一次错误（线程局部缓冲，不需释放） |

头文件：`crates/metre-ffi/include/metre_ffi.h`。

### 2.2 JSON 信封与错误码（契约）

`packages/contracts/core/schemas/ffi-response.schema.json`（引用 `ffi-error.schema.json` 与 `validation-report.schema.json`）：

```json
{ "ok": true, "abi_version": 1, "report": { "schema_version": "1.0.0", "...": "validation-report" } }
```

```json
{ "ok": false, "abi_version": 1, "error": { "code": "MISSING_FIELD", "message": "缺少必填字段 text。", "retryable": false, "details": { "field": "text" } } }
```

| 错误码 | 含义 | retryable |
| --- | --- | --- |
| `NULL_POINTER` | `pack` 或 `request_json` 为空指针 | `false` |
| `INVALID_REQUEST_JSON` | 请求不是合法 UTF-8 / JSON | `false` |
| `MISSING_FIELD` | 缺少必填字段或 `text` 为空白 | `false` |
| `INVALID_ARGUMENT` | `profile` / `genre` / `script` 取值非法 | `false` |
| `INVALID_DATAPACK` | 数据包 JSON 非法或缺少 `dataset_version`（`metre_pack_create` 返回 `NULL`，原因写入 last_error） | `false` |
| `INTERNAL` | 内部错误（如实暴露，不吞掉） | `true` |

规则引擎的业务判定（`pass` / `fail` / `pending`、问题列表、读音路径）**不是** FFI 错误：只要请求合法，`ok` 恒为 `true`，判定结论在 `report.status` 中。这样三端只需映射一套错误码，就能区分“调用失败”和“诗句不合律”。

### 2.3 请求结构

`request_json` 字段与 `validation-report` 的 `input` 对齐：`text`（必填）、`genre`（`auto|shi|ci|qu|duilian`）、`profile`（`strict|loose`）、`rhyme_system`、`script`（`auto|simplified|traditional`）、`include_explain`（默认 `true`）。未知字段被忽略，便于向后兼容地追加字段。

### 2.4 内存与线程

- `MetrePack` 内部持有解析后的 `DataPack`，只读、`Send + Sync`，可跨线程共享并发调用 `metre_validate`。
- 每次 `metre_validate` 返回独立堆字符串，所有权交给调用方；不释放会泄漏，释放后不得再读。
- `metre_ffi_last_error` 是线程局部缓冲，只在当前线程下一次写入错误前有效。
- 所有导出函数都不让 panic 越过 FFI 边界：空指针、非法 UTF-8、非法 JSON 均转为错误信封。

## 3. 三端调用样例

### 3.1 Dart / Flutter（`dart:ffi`）

```dart
typedef _PackCreateNative = Pointer<Void> Function(Pointer<Utf8>);
typedef _PackCreate = Pointer<Void> Function(Pointer<Utf8>);
typedef _ValidateNative = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>);
typedef _Validate = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _Free = void Function(Pointer<Utf8>);

// 加载 libmetre_ffi（Android: DynamicLibrary.open('libmetre_ffi.so')；
// iOS: DynamicLibrary.process()；桌面端按平台文件名打开）。
final pack = packCreate(datapackJson.toNativeUtf8());
final out = validate(pack, requestJson.toNativeUtf8());
final envelope = jsonDecode(out.toDartString()); // ok=true → envelope['report']
stringFree(out);
```

### 3.2 C

```c
#include "metre_ffi.h"

MetrePack *pack = metre_pack_create(datapack_json);
char *resp = metre_validate(pack, "{\"text\":\"白日依山尽，黄河入海流。\"}");
puts(resp);
metre_string_free(resp);
metre_pack_destroy(pack);
```

### 3.3 Python（跨语言冒烟测试）

`crates/metre-ffi/examples/ctypes_smoke.py` 用标准库 `ctypes` 加载动态库，验证：

1. `metre_ffi_abi_version() == 1`；
2. 成功报告（`pass`）与多音字待确认报告（`pending`，至少 2 条读音路径）；
3. 空 `text` → `MISSING_FIELD`、非法 `profile` → `INVALID_ARGUMENT`；
4. `metre_string_free` / `metre_pack_destroy` 正常释放。

运行方式（Windows 示例，动态库产物在 `CARGO_TARGET_DIR` 下）：

```powershell
$env:CARGO_TARGET_DIR = "$env:LOCALAPPDATA\Temp\gelv-target"
cargo build --manifest-path crates\Cargo.toml -p metre-ffi
python crates\metre-ffi\examples\ctypes_smoke.py `
  "$env:LOCALAPPDATA\Temp\gelv-target\debug\metre_ffi.dll" `
  crates\metre-core\tests\fixtures\poetry_fixture.json
```

## 4. 验收覆盖

| 验收项 | 证据 |
| --- | --- |
| 跨端调用样例通过 | `crates/metre-ffi/tests/ffi_tests.rs`（6 项，直接经 C ABI）；`ctypes_smoke.py` 经 Python ctypes 跨语言调用通过 |
| 错误类型与结构化结果映射一致 | `ffi-response.schema.json` + `ffi-error.schema.json` 契约样例（ok / error / 非法信封负例）通过 `pnpm check:contracts`；FFI 单测逐码断言 |
| 结果可复现 | 同一请求经 FFI 调用两次返回逐字节一致的 JSON |

## 5. 后续

- `CX-006` 的词/曲/对联扩展与逆配接口将沿用同一信封：在 `report.recognized.genre` 中体现文体，必要时追加 `extra` 字段并同步更新 `validation-report.schema.json`。
- 三端接入（Flutter `dart:ffi`、桌面端动态库打包）在 `CC-004`/`CC-007` 之后按本 ADR 的样例落地。
