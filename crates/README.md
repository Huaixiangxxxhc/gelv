# crates

Rust 共享核心（Codex 写入范围）。

规划中的 crate：

| crate | 任务 | 职责 |
| --- | --- | --- |
| `metre-core` | `CX-003`、`CX-006` | 近体诗 MVP 校验：平仄、押韵、粘对、孤平、三平尾、多音字候选路径；后续扩展词、曲、对联与逆配词谱 |
| `data-format` | `CX-004` | 版本化数据包加载：manifest 必填字段校验、组件 sha256 校验和、韵表（字→韵部）与谱库（词牌→格体→谱句）查询、结构一致性校验 |
| `metre-ffi` | `CX-005` | C ABI / FFI 契约：`metre_pack_create` / `metre_validate` / `metre_string_free` 等 6 个导出函数，JSON 信封与稳定错误码，`include/metre_ffi.h`，Python ctypes 跨语言冒烟 |
| `metre-ext` | `CX-006` | 词校验（正体/变格、平仄、韵位）、对联校验骨架、曲校验扩展接口、逆配词谱基础算法（候选/得分/冲突/残句覆盖度） |

在 `CX-003` 落地时于本目录建立 Cargo workspace（`crates/Cargo.toml`），CI 会自动开始执行 `cargo fmt --check`、`cargo clippy -D warnings` 与 `cargo test --workspace`。
