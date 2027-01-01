//! 近体诗四种基本句型的平仄模板与“起式 + 首句入韵”四种组合。
//!
//! `LineType` 按“第二字平仄（P=平起 / Q=仄起）+ 句脚（a=仄收 / b=平收）”命名。
//! 同一套组合同时适用于五言与七言（七言即在五言前加两字相反平仄）。

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum LineType {
    /// 平起仄收
    Pa,
    /// 平起平收（韵句）
    Pb,
    /// 仄起仄收
    Qa,
    /// 仄起平收（韵句）
    Qb,
}

pub const PATTERN_SEQUENCES: [(&str, [LineType; 4]); 4] = [
    (
        "zeqi_buruyun",
        [LineType::Qa, LineType::Pb, LineType::Pa, LineType::Qb],
    ),
    (
        "zeqi_ruyun",
        [LineType::Qb, LineType::Pb, LineType::Pa, LineType::Qb],
    ),
    (
        "pingqi_buruyun",
        [LineType::Pa, LineType::Qb, LineType::Qa, LineType::Pb],
    ),
    (
        "pingqi_ruyun",
        [LineType::Pb, LineType::Qb, LineType::Qa, LineType::Pb],
    ),
];

/// 返回标准平仄模板（平/仄）。
pub fn base_pattern(kind: LineType, len: usize) -> &'static str {
    match (kind, len) {
        (LineType::Pa, 5) => "平平平仄仄",
        (LineType::Pb, 5) => "平平仄仄平",
        (LineType::Qa, 5) => "仄仄平平仄",
        (LineType::Qb, 5) => "仄仄仄平平",
        (LineType::Pa, 7) => "平平仄仄平平仄",
        (LineType::Pb, 7) => "平平仄仄仄平平",
        (LineType::Qa, 7) => "仄仄平平平仄仄",
        (LineType::Qb, 7) => "仄仄平平仄仄平",
        _ => "",
    }
}

/// 可平可仄位置（0 起）。
///
/// - 严格档：五言第一字可不论；七言第一、三字可不论。
/// - 宽松档：再放宽五言第三字 / 七言第五字（“一三五不论”）。
///
/// 孤平（五言 `平平仄仄平` 第一字、七言 `仄仄平平仄仄平` 第三字变仄）与
/// 三平尾不在“可平可仄”中豁免，分别由 `guping` / `sanpingwei` 规则单独判定。
pub fn is_flexible(_kind: LineType, len: usize, idx: usize, loose: bool) -> bool {
    match len {
        5 => idx == 0 || (loose && idx == 2),
        7 => idx == 0 || idx == 2 || (loose && idx == 4),
        _ => false,
    }
}

/// 该句是否为平收韵句（模板以平结尾）。
pub fn is_rhyme_line(kind: LineType) -> bool {
    matches!(kind, LineType::Pb | LineType::Qb)
}

/// 该句是否存在“孤平”风险（五言平起平收 / 七言仄起平收）。
pub fn guping_position(kind: LineType, len: usize) -> Option<usize> {
    match (kind, len) {
        (LineType::Pb, 5) => Some(0),
        (LineType::Qb, 7) => Some(2),
        _ => None,
    }
}
