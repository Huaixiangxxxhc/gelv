//! # metre-ext
//!
//! CX-006：词、曲、对联规则引擎扩展骨架与逆配词谱基础算法。
//!
//! - [`validate_ci`]：依据 `SpectrumBook`（词谱数据包）校验词，支持正体与变格候选、
//!   逐字平仄（“中”为可平可仄）与韵位核对，输出与 `validation-report` 契约一致的报告。
//! - [`validate_duilian`]：对联骨架校验（上下两联、等长、联脚平仄、节奏点相对）。
//! - [`validate_qu`]：曲校验扩展骨架（接口与数据结构已定义，当前明确返回未实现错误，不伪造结论）。
//! - [`reverse_match`]：逆配词谱基础算法（结构硬过滤 → 平仄软匹配 → 韵位一致性 → 覆盖度惩罚，
//!   返回候选、得分与冲突条件；残句只对有证据的句位计分）。

pub mod ci;
pub mod duilian;
pub mod qu;
pub mod reverse;
mod util;

pub use ci::{has_ci_structure, validate_ci};
pub use duilian::validate_duilian;
pub use qu::validate_qu;
pub use reverse::{reverse_match, ReverseMatchCandidate, ReverseMatchResult};

use std::fmt;

/// `metre-ext` 的错误类型。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ExtError {
    /// 该文体尚未实现（例如曲校验的完整规则）。
    UnsupportedGenre(String),
    /// 找不到指定的词牌/曲牌。
    TuneNotFound(String),
    /// 输入为空或不含可识别汉字。
    EmptyInput,
}

impl fmt::Display for ExtError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ExtError::UnsupportedGenre(genre) => {
                let label = match genre.as_str() {
                    "qu" => "曲",
                    "ci" => "词",
                    "shi" => "诗",
                    "duilian" => "对联",
                    other => other,
                };
                write!(f, "文体 {} 的校验尚未实现（扩展骨架已预留）", label)
            }
            ExtError::TuneNotFound(name) => write!(f, "谱库中找不到词牌/曲牌《{}》", name),
            ExtError::EmptyInput => write!(f, "输入为空或不含可识别汉字"),
        }
    }
}

impl std::error::Error for ExtError {}
