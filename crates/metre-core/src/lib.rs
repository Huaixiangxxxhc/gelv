//! # metre-core
//!
//! 近体诗 MVP 校验内核（CX-003）：
//!
//! - 识别五言/七言绝句与律诗（4 句或 8 句，每句 5 或 7 字）；
//! - 校验平仄、押韵、粘对、孤平、三平尾（含三仄尾提示）；
//! - 对多音字做读音路径搜索，保留候选路径并在结论冲突时标记 `pending`；
//! - 输出与 `packages/contracts/core/schemas/validation-report.schema.json` 对齐的结构化报告，
//!   相同输入 + 相同数据包得到逐字节一致的结果。
//!
//! 引擎不硬编码任何具体韵书内容：字音、韵部、来源与数据版本全部来自 `DataPack`。

pub mod datapack;
pub mod engine;
pub mod model;
pub mod parser;
pub mod patterns;

pub use datapack::{DataPack, Reading, ReadingSpec, RhymeSystem};
pub use engine::{validate, ValidateRequest};
pub use model::*;
