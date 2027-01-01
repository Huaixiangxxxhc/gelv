//! 曲校验扩展骨架（CX-006）。
//!
//! 曲的校验依赖：宫调、曲牌格体、正字/衬字结构化标记、入派三声、务头、套数等数据与规则；
//! 这些底本与授权尚未确定（见 `data/sources/registry.json`），因此这里只定义扩展接口与
//! 数据结构，校验入口明确返回 [`ExtError::UnsupportedGenre`]，**不伪造任何曲律结论**。

use data_format::SpectrumBook;
use metre_core::{DataPack, ValidationReport};

use crate::ExtError;

/// 衬字标记：曲谱中正字与衬字必须结构化区分，不能只按字数判断。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PaddingCharMark {
    pub line: u32,
    pub char_index: u32,
    pub ch: char,
}

/// 曲牌格体规格（预留字段：宫调、正字数、衬字上限、入派三声等）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct QuVariantSpec {
    pub tune_id: String,
    pub variant_id: String,
    pub gongdiao: Option<String>,
    pub line_count: u32,
    pub regular_char_count: u32,
    pub padding_char_count: u32,
}

/// 曲规则提供者接口：后续接入正式曲谱数据包时实现本 trait。
pub trait QuRuleProvider {
    fn variants(&self) -> Vec<QuVariantSpec>;
    /// 返回某格体某句某字的平仄槽位（平/仄/中/入）。
    fn slot_tone(&self, variant_id: &str, line: u32, char_index: u32) -> Option<&'static str>;
    /// 返回某格体的韵位列表（句号, 字索引），均为 0 起或 1 起由实现约定并文档化。
    fn rhyme_positions(&self, variant_id: &str) -> Vec<(u32, u32)>;
    /// 返回某格体允许的衬字位置（结构化为句号与字索引）。
    fn padding_marks(&self, variant_id: &str) -> Vec<PaddingCharMark>;
}

/// 曲校验入口（扩展骨架）。
///
/// 当前无论是否提供 [`QuRuleProvider`]，都返回 [`ExtError::UnsupportedGenre`]：
/// 曲谱底本与授权尚未确定，宁可明确报告“未支持”，也不输出可能误导的合律/出律结论。
pub fn validate_qu(
    _text: &str,
    _spectra: &SpectrumBook,
    _data: &DataPack,
    _profile: &str,
    _provider: Option<&dyn QuRuleProvider>,
) -> Result<ValidationReport, ExtError> {
    Err(ExtError::UnsupportedGenre("qu".to_string()))
}
