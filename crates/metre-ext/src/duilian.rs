//! 对联校验骨架（CX-006）：上下两联、等长、联脚平仄（上仄下平）与节奏点相对。

use std::collections::BTreeMap;

use metre_core::parser::{line_chars, split_lines};
use metre_core::{
    DataPack, Issue, ReadingPath, Recognized, ReportChar, ReportInput, ReportLine,
    ValidationReport, SCHEMA_VERSION,
};

use crate::util::{first_reading, first_tone, opposite_tone, round4};
use crate::ExtError;

const GENRE_DUILIAN: &str = "duilian";

#[derive(Debug, Clone)]
struct DraftIssue {
    rule_id: &'static str,
    rule_type: &'static str,
    severity: &'static str,
    line: Option<u32>,
    char_index: Option<u32>,
    expected: Option<String>,
    actual: Option<String>,
    message: String,
}

/// 校验对联：输入应为上下两联（以逗号、句号或换行分隔）。
pub fn validate_duilian(
    text: &str,
    data: &DataPack,
    profile: &str,
) -> Result<ValidationReport, ExtError> {
    let line_texts = split_lines(text);
    if line_texts.is_empty() {
        return Err(ExtError::EmptyInput);
    }
    let line_chars_all: Vec<Vec<char>> = line_texts.iter().map(|l| line_chars(l)).collect();

    let mut drafts: Vec<DraftIssue> = Vec::new();
    let mut form_name = "对联".to_string();

    if line_chars_all.len() != 2 {
        drafts.push(DraftIssue {
            rule_id: "duilian.structure",
            rule_type: "other",
            severity: "error",
            line: None,
            char_index: None,
            expected: Some("上下两联（2 句）".to_string()),
            actual: Some(format!("{} 句", line_chars_all.len())),
            message: format!(
                "对联需要上下两联（2 句），当前识别到 {} 句。",
                line_chars_all.len()
            ),
        });
    } else {
        let up = &line_chars_all[0];
        let down = &line_chars_all[1];
        let up_len = up.len();
        let down_len = down.len();
        form_name = match up_len {
            5 if down_len == 5 => "五言联",
            7 if down_len == 7 => "七言联",
            _ => "对联",
        }
        .to_string();

        if up_len != down_len {
            drafts.push(DraftIssue {
                rule_id: "duilian.length",
                rule_type: "other",
                severity: "error",
                line: Some(2),
                char_index: None,
                expected: Some(format!("{} 字", up_len)),
                actual: Some(format!("{} 字", down_len)),
                message: format!("上下联字数不等：上联 {} 字，下联 {} 字。", up_len, down_len),
            });
        }

        // 联脚：上联末字仄声，下联末字平声。
        if let Some(last_up) = up.last() {
            if let Some(tone) = first_tone(data, *last_up) {
                if tone != "仄" {
                    drafts.push(DraftIssue {
                        rule_id: "duilian.foot",
                        rule_type: "other",
                        severity: "error",
                        line: Some(1),
                        char_index: Some((up_len.saturating_sub(1)) as u32),
                        expected: Some("仄".to_string()),
                        actual: Some(tone.clone()),
                        message: format!(
                            "上联联脚“{}”读{}声，对联上联应以仄声收尾（联脚倒置）。",
                            last_up, tone
                        ),
                    });
                }
            }
        }
        if let Some(last_down) = down.last() {
            if let Some(tone) = first_tone(data, *last_down) {
                if tone != "平" {
                    drafts.push(DraftIssue {
                        rule_id: "duilian.foot",
                        rule_type: "other",
                        severity: "error",
                        line: Some(2),
                        char_index: Some((down_len.saturating_sub(1)) as u32),
                        expected: Some("平".to_string()),
                        actual: Some(tone.clone()),
                        message: format!(
                            "下联联脚“{}”读{}声，对联下联应以平声收尾（联脚倒置）。",
                            last_down, tone
                        ),
                    });
                }
            }
        }

        // 节奏点相对：五言看第 2、4 字，七言看第 2、4、6 字（0 起索引 1、3、5）。
        let positions: Vec<usize> = match up_len {
            5 => vec![1, 3],
            7 => vec![1, 3, 5],
            _ => (1..up_len).step_by(2).collect(),
        };
        for j in positions {
            if j >= up.len() || j >= down.len() {
                break;
            }
            match (first_tone(data, up[j]), first_tone(data, down[j])) {
                (Some(a), Some(b)) if a != "?" && b != "?" && a == b => {
                    drafts.push(DraftIssue {
                        rule_id: "duilian.opposition",
                        rule_type: "opposition",
                        severity: "error",
                        line: Some(2),
                        char_index: Some(j as u32),
                        expected: Some(opposite_tone(&a).to_string()),
                        actual: Some(b.clone()),
                        message: format!(
                            "第 {} 字上联“{}”为{}声、下联“{}”也为{}声，未相对。",
                            j + 1,
                            up[j],
                            a,
                            down[j],
                            b
                        ),
                    });
                }
                _ => {}
            }
        }
    }

    let mut sorted: Vec<&DraftIssue> = drafts.iter().collect();
    sorted.sort_by(|a, b| {
        a.line
            .unwrap_or(0)
            .cmp(&b.line.unwrap_or(0))
            .then(
                a.char_index
                    .unwrap_or(u32::MAX)
                    .cmp(&b.char_index.unwrap_or(u32::MAX)),
            )
            .then_with(|| a.rule_id.cmp(b.rule_id))
    });
    let mut issues: Vec<Issue> = Vec::new();
    let mut by_line: BTreeMap<u32, Vec<String>> = BTreeMap::new();
    for (k, d) in sorted.into_iter().enumerate() {
        let id = format!("iss_{}", k + 1);
        if let Some(line) = d.line {
            by_line.entry(line).or_default().push(id.clone());
        }
        issues.push(Issue {
            issue_id: id,
            rule_id: d.rule_id.to_string(),
            rule_type: d.rule_type.to_string(),
            severity: d.severity.to_string(),
            line: d.line,
            char_index: d.char_index,
            expected: d.expected.clone(),
            actual: d.actual.clone(),
            message: d.message.clone(),
            suggestion: None,
            status: Some("confirmed".to_string()),
            source: None,
        });
    }

    let has_error = issues.iter().any(|issue| issue.severity == "error");
    let status = if has_error { "fail" } else { "pass" };
    let score = round4((1.0 - 0.15 * issues.len() as f64).clamp(0.0, 1.0));
    let all_ids: Vec<String> = issues.iter().map(|i| i.issue_id.clone()).collect();

    let report_lines: Vec<ReportLine> = line_chars_all
        .iter()
        .enumerate()
        .map(|(i, chars)| {
            let mut tones = Vec::new();
            let mut report_chars = Vec::new();
            for (j, ch) in chars.iter().enumerate() {
                let (pinyin, tone, rhyme) = match first_reading(data, *ch) {
                    Some((p, t, r)) => (Some(p), t, r),
                    None => (None, "?".to_string(), None),
                };
                tones.push(tone.clone());
                report_chars.push(ReportChar {
                    index: j as u32,
                    ch: ch.to_string(),
                    tone,
                    pinyin,
                    rhyme,
                    ok: None,
                    candidates: None,
                });
            }
            ReportLine {
                index: (i + 1) as u32,
                text: chars.iter().collect(),
                tones,
                rhyme: None,
                chars: Some(report_chars),
                issue_ids: by_line.get(&((i + 1) as u32)).cloned(),
            }
        })
        .collect();

    let recognized = if line_chars_all.len() == 2 {
        Some(Recognized {
            genre: GENRE_DUILIAN.to_string(),
            form: form_name.clone(),
            variant_id: None,
            standard: Some(data.rhyme_system.id.clone()),
            confidence: Some(score),
        })
    } else {
        None
    };

    let explain = if has_error {
        format!(
            "{}：共 {} 处问题。{}",
            form_name,
            issues.len(),
            issues
                .iter()
                .take(3)
                .map(|issue| issue.message.clone())
                .collect::<Vec<_>>()
                .join(" ")
        )
    } else {
        format!("{}：联脚上仄下平、节奏点相对，合律。", form_name)
    };

    Ok(ValidationReport {
        schema_version: SCHEMA_VERSION.to_string(),
        report_id: None,
        generated_at: None,
        input: ReportInput {
            text: text.to_string(),
            genre: Some(GENRE_DUILIAN.to_string()),
            profile: Some(profile.to_string()),
            rhyme_system: Some(data.rhyme_system.id.clone()),
            script: None,
            include_explain: Some(true),
        },
        status: status.to_string(),
        profile: profile.to_string(),
        recognized,
        candidates: Vec::new(),
        lines: report_lines,
        issues,
        reading_paths: vec![ReadingPath {
            path_id: "path_1".to_string(),
            label: Some("默认读音路径".to_string()),
            status: if has_error { "invalid" } else { "valid" }.to_string(),
            score,
            selection: Some("默认读音".to_string()),
            chars: Vec::new(),
            violations: Some(all_ids),
        }],
        sources: data.sources.clone(),
        dataset_version: data.dataset_version.clone(),
        explain: Some(explain),
    })
}
