//! 逆配词谱基础算法（CX-006）。
//!
//! 流程：
//! 1. 结构硬过滤：输入句数不得多于格体句数；每句字数必须与格体对应句一致，否则记冲突；
//! 2. 平仄软匹配：“中”按满足计；其余逐字比较平仄；
//! 3. 韵位一致性：仅对输入中有证据的韵位比较韵部；
//! 4. 残句处理：缺失的句位不计为满足，以覆盖度系数降低得分；
//! 5. 输出按得分降序的候选、得分与冲突条件。

use data_format::{SpectrumBook, Tune, Variant};
use metre_core::parser::{line_chars, split_lines};
use metre_core::{DataPack, DatasetRef};
use serde::{Deserialize, Serialize};

use crate::util::{first_reading, first_tone, normalize_tone, round4};

/// 单条逆配候选。
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ReverseMatchCandidate {
    pub tune_id: String,
    pub tune_name: String,
    pub variant_id: String,
    pub variant_name: String,
    /// 综合得分（0–1）：`(0.8 × 平仄命中率 + 0.2 × 韵位一致) × (0.6 + 0.4 × 覆盖度)`。
    pub score: f64,
    /// 字数与句长均匹配的输入句数。
    pub matched_lines: u32,
    /// 输入的句数。
    pub total_input_lines: u32,
    pub tone_matches: u32,
    pub tone_total: u32,
    /// 韵位一致性：`true`=一致，`false`=不一致，`null`=证据不足（少于 2 个韵位）。
    pub rhyme_consistent: Option<bool>,
    /// 冲突条件（字数不符、句数过多、韵部不一致等）。
    pub conflicts: Vec<String>,
    /// 说明（如残句缺失句数、未计满足）。
    pub notes: Vec<String>,
}

/// 逆配结果。
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ReverseMatchResult {
    pub schema_version: String,
    pub input_lines: Vec<String>,
    pub candidates: Vec<ReverseMatchCandidate>,
    pub dataset_version: DatasetRef,
}

impl ReverseMatchResult {
    pub fn to_json(&self) -> String {
        serde_json::to_string(self).unwrap_or_else(|_| "{}".to_string())
    }
}

/// 对输入文本做逆配词谱，返回按得分降序的至多 `top_k` 条候选。
pub fn reverse_match(
    text: &str,
    spectra: &SpectrumBook,
    data: &DataPack,
    top_k: usize,
) -> ReverseMatchResult {
    let line_texts = split_lines(text);
    let line_chars_all: Vec<Vec<char>> = line_texts.iter().map(|l| line_chars(l)).collect();
    let mut candidates: Vec<ReverseMatchCandidate> = Vec::new();
    if !line_chars_all.is_empty() {
        for tune in &spectra.tunes {
            for variant in &tune.variants {
                candidates.push(score_variant(tune, variant, &line_chars_all, data));
            }
        }
        candidates.sort_by(|a, b| {
            b.score
                .total_cmp(&a.score)
                .then_with(|| a.variant_id.cmp(&b.variant_id))
        });
        if top_k > 0 && candidates.len() > top_k {
            candidates.truncate(top_k);
        }
    }
    ReverseMatchResult {
        schema_version: "1.0.0".to_string(),
        input_lines: line_texts,
        candidates,
        dataset_version: data.dataset_version.clone(),
    }
}

fn score_variant(
    tune: &Tune,
    variant: &Variant,
    input: &[Vec<char>],
    data: &DataPack,
) -> ReverseMatchCandidate {
    let n_in = input.len();
    let mut conflicts: Vec<String> = Vec::new();
    let mut notes: Vec<String> = Vec::new();
    let mut tone_matches: u32 = 0;
    let mut tone_total: u32 = 0;
    let mut matched_lines: u32 = 0;

    if n_in > variant.line_count as usize {
        conflicts.push(format!(
            "输入 {} 句多于该格体 {} 句",
            n_in, variant.line_count
        ));
        return ReverseMatchCandidate {
            tune_id: tune.id.clone(),
            tune_name: tune.name.clone(),
            variant_id: variant.id.clone(),
            variant_name: variant.name.clone(),
            score: 0.0,
            matched_lines: 0,
            total_input_lines: n_in as u32,
            tone_matches: 0,
            tone_total: 0,
            rhyme_consistent: None,
            conflicts,
            notes,
        };
    }

    // 1) 结构 + 2) 平仄
    for (i, line) in input.iter().enumerate() {
        let spec_line = &variant.lines[i];
        if spec_line.slots.len() != line.len() {
            conflicts.push(format!(
                "第 {} 句字数不符：输入 {} 字，格体 {} 字",
                i + 1,
                line.len(),
                spec_line.slots.len()
            ));
            continue;
        }
        matched_lines += 1;
        for (j, ch) in line.iter().enumerate() {
            let slot = spec_line.slots[j].as_str();
            tone_total += 1;
            if slot == "中" {
                tone_matches += 1;
                continue;
            }
            let expected = normalize_tone(slot);
            if let Some(actual) = first_tone(data, *ch) {
                if actual == expected {
                    tone_matches += 1;
                }
            }
        }
    }

    // 3) 韵位一致性（仅对有证据的韵位）
    let mut groups: Vec<String> = Vec::new();
    for (i, line) in input.iter().enumerate() {
        let spec_line = &variant.lines[i];
        let Some(rhyme) = &spec_line.rhyme else {
            continue;
        };
        if rhyme.positions.is_empty() {
            continue;
        }
        let j = rhyme.positions[0] as usize;
        if j >= line.len() {
            continue;
        }
        if let Some((_, _, Some(group))) = first_reading(data, line[j]) {
            groups.push(group);
        }
    }
    let rhyme_consistent = if groups.len() >= 2 {
        let first = groups.first().cloned();
        Some(groups.iter().all(|g| Some(g) == first.as_ref()))
    } else {
        None
    };
    if rhyme_consistent == Some(false) {
        conflicts.push(format!("韵位不一致：{}", groups.join(" / ")));
    }

    let tone_ratio = if tone_total == 0 {
        0.0
    } else {
        tone_matches as f64 / tone_total as f64
    };
    let rhyme_score = match rhyme_consistent {
        Some(true) => 1.0,
        Some(false) => 0.0,
        None => 0.0,
    };
    let base = 0.8 * tone_ratio + 0.2 * rhyme_score;
    let coverage = n_in as f64 / variant.line_count as f64;
    let score = round4((base * (0.6 + 0.4 * coverage)).clamp(0.0, 1.0));

    if n_in < variant.line_count as usize {
        notes.push(format!(
            "残句：仅输入 {} 句，格体共 {} 句，缺失 {} 句未按满足计分（coverage={:.2}）",
            n_in,
            variant.line_count,
            variant.line_count as usize - n_in,
            coverage
        ));
    }
    if n_in == variant.line_count as usize && conflicts.is_empty() {
        notes.push("句数与各句字数完全匹配".to_string());
    }

    ReverseMatchCandidate {
        tune_id: tune.id.clone(),
        tune_name: tune.name.clone(),
        variant_id: variant.id.clone(),
        variant_name: variant.name.clone(),
        score,
        matched_lines,
        total_input_lines: n_in as u32,
        tone_matches,
        tone_total,
        rhyme_consistent,
        conflicts,
        notes,
    }
}
