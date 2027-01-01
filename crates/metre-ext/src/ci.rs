//! 词校验（CX-006）：依据词谱数据包（`SpectrumBook`）核对逐字平仄与韵位，
//! 支持正体与变格候选，并输出与核心校验报告契约一致的结构。

use std::collections::BTreeMap;

use data_format::{SpectrumBook, SpectrumLine, Tune, Variant};
use metre_core::parser::{line_chars, split_lines};
use metre_core::{
    Candidate, DataPack, Issue, Reading, ReadingPath, Recognized, ReportChar, ReportInput,
    ReportLine, SourceRef, ValidationReport, SCHEMA_VERSION,
};

use crate::util::{first_tone, normalize_tone, round4};
use crate::ExtError;

const GENRE_CI: &str = "ci";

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

struct VariantEval<'a> {
    tune: &'a Tune,
    variant: &'a Variant,
    score: f64,
    structure_ok: bool,
    issues: Vec<DraftIssue>,
    conflicts: Vec<String>,
    matched: Vec<String>,
}

fn is_cilin_source(reading: &Reading) -> bool {
    reading
        .source_id
        .as_deref()
        .is_some_and(|source| source == "cilin" || source.starts_with("cilin"))
}

/// 返回该韵位可用读音的（词林正韵分部, 其他韵书分部）集合。
/// 词校验优先用词林正韵比较韵部，缺失时回退到平水韵等通用韵部。
fn rhyme_group_sets(reads: &[&Reading]) -> (Vec<String>, Vec<String>) {
    let mut cilin = Vec::new();
    let mut fallback = Vec::new();
    for reading in reads {
        let Some(group) = &reading.rhyme else {
            continue;
        };
        let target = if is_cilin_source(reading) {
            &mut cilin
        } else {
            &mut fallback
        };
        if !target.iter().any(|item| item == group) {
            target.push(group.clone());
        }
    }
    (cilin, fallback)
}

fn evaluate_variant<'a>(
    tune: &'a Tune,
    variant: &'a Variant,
    line_chars_all: &[Vec<char>],
    data: &DataPack,
) -> VariantEval<'a> {
    let mut conflicts: Vec<String> = Vec::new();
    let mut matched: Vec<String> = Vec::new();

    if variant.line_count as usize != line_chars_all.len() {
        conflicts.push(format!(
            "句数不符：{} 需要 {} 句，输入 {} 句",
            variant.name,
            variant.line_count,
            line_chars_all.len()
        ));
    }
    for (i, line) in line_chars_all.iter().enumerate() {
        if let Some(spec_line) = variant.lines.get(i) {
            if spec_line.slots.len() != line.len() {
                conflicts.push(format!(
                    "第 {} 句字数不符：{} 需要 {} 字，输入 {} 字",
                    i + 1,
                    variant.name,
                    spec_line.slots.len(),
                    line.len()
                ));
            }
        }
    }
    if !conflicts.is_empty() {
        return VariantEval {
            tune,
            variant,
            score: 0.0,
            structure_ok: false,
            issues: Vec::new(),
            conflicts,
            matched,
        };
    }

    matched.push(format!("句数={}", variant.line_count));
    matched.push("每句字数与格体一致".to_string());

    let mut issues: Vec<DraftIssue> = Vec::new();

    // 1) 逐字平仄：“中”为可平可仄。
    // 多音字只要存在一条读音与槽位相符即视为合律，避免“不/看”等字因首读音
    // 顺序不同被误判。
    for (i, line) in line_chars_all.iter().enumerate() {
        let spec_line = &variant.lines[i];
        for (j, ch) in line.iter().enumerate() {
            let slot = spec_line.slots.get(j).map(String::as_str).unwrap_or("中");
            if slot == "中" {
                continue;
            }
            let expected = normalize_tone(slot).to_string();
            let reads = data.readings(&ch.to_string());
            if reads.is_empty() {
                issues.push(DraftIssue {
                    rule_id: "ci.unknown_char",
                    rule_type: "other",
                    severity: "error",
                    line: Some((i + 1) as u32),
                    char_index: Some(j as u32),
                    expected: Some("已知字音".to_string()),
                    actual: Some(ch.to_string()),
                    message: format!(
                        "第 {} 句第 {} 字“{}”不在当前字音数据包中，无法判定平仄与韵部。",
                        i + 1,
                        j + 1,
                        ch
                    ),
                });
                continue;
            }
            let matched = reads
                .iter()
                .any(|reading| normalize_tone(&reading.tone) == expected);
            if !matched {
                let actual = first_tone(data, *ch).unwrap_or_else(|| "?".to_string());
                issues.push(DraftIssue {
                    rule_id: "ci.fixed_tone",
                    rule_type: "fixed_tone",
                    severity: "error",
                    line: Some((i + 1) as u32),
                    char_index: Some(j as u32),
                    expected: Some(expected.clone()),
                    actual: Some(actual.clone()),
                    message: format!(
                        "第 {} 句第 {} 字“{}”应为{}声，实为{}声（《{}》{}）。",
                        i + 1,
                        j + 1,
                        ch,
                        expected,
                        actual,
                        tune.name,
                        variant.name
                    ),
                });
            }
        }
    }

    // 2) 韵位核对：只检查格体显式给出 positions 的韵位。
    // “换韵”格体只要求该处押韵，不与前文韵部比较；平/仄韵位则先挑选
    // 符合声调要求的读音，再检查韵部一致性。
    let mut reference: Option<(usize, char, Vec<String>, Vec<String>)> = None;
    for (i, line) in line_chars_all.iter().enumerate() {
        let spec_line = &variant.lines[i];
        let Some(rhyme) = &spec_line.rhyme else {
            continue;
        };
        if rhyme.positions.is_empty() || !matches!(rhyme.kind.as_str(), "平" | "仄") {
            continue;
        }
        let expected_tone = normalize_tone(&rhyme.kind).to_string();
        for &pos in &rhyme.positions {
            let j = pos as usize;
            if j >= line.len() {
                continue;
            }
            let ch = line[j];
            let reads = data.readings(&ch.to_string());
            if reads.is_empty() {
                continue;
            }
            let matching: Vec<&Reading> = reads
                .iter()
                .copied()
                .filter(|reading| normalize_tone(&reading.tone) == expected_tone)
                .collect();
            if matching.is_empty() {
                let actual = first_tone(data, ch).unwrap_or_else(|| "?".to_string());
                issues.push(DraftIssue {
                    rule_id: "ci.rhyme",
                    rule_type: "rhyme",
                    severity: "error",
                    line: Some((i + 1) as u32),
                    char_index: Some(j as u32),
                    expected: Some(expected_tone.clone()),
                    actual: Some(actual.clone()),
                    message: format!(
                        "第 {} 句韵脚“{}”读{}声，格体要求{}声韵。",
                        i + 1,
                        ch,
                        actual,
                        expected_tone
                    ),
                });
                continue;
            }
            match &reference {
                None => {
                    let (cilin, fallback) = rhyme_group_sets(&matching);
                    if let Some(group) = cilin.first().or_else(|| fallback.first()).cloned() {
                        matched.push(format!("首韵“{}”属{}", ch, group));
                        reference = Some((i, ch, cilin, fallback));
                    }
                }
                Some((ref_line, ref_ch, ref_cilin, ref_fallback)) => {
                    // 多音字可能分属多个韵部：只要存在与首韵一致的读音即可。
                    let (cilin, fallback) = rhyme_group_sets(&matching);
                    let group_ok = if !ref_cilin.is_empty() && !cilin.is_empty() {
                        cilin.iter().any(|group| ref_cilin.contains(group))
                    } else if !ref_fallback.is_empty() && !fallback.is_empty() {
                        fallback.iter().any(|group| ref_fallback.contains(group))
                    } else {
                        true
                    };
                    if group_ok {
                        continue;
                    }
                    let expected = ref_cilin
                        .first()
                        .or_else(|| ref_fallback.first())
                        .cloned()
                        .unwrap_or_default();
                    if let Some(group) = cilin.first().or_else(|| fallback.first()).cloned() {
                        issues.push(DraftIssue {
                            rule_id: "ci.rhyme",
                            rule_type: "rhyme",
                            severity: "error",
                            line: Some((i + 1) as u32),
                            char_index: Some(j as u32),
                            expected: Some(expected.clone()),
                            actual: Some(group.clone()),
                            message: format!(
                                "第 {} 句韵脚“{}”属{}，与第 {} 句韵脚“{}”（{}）不同韵部。",
                                i + 1,
                                ch,
                                group,
                                ref_line + 1,
                                ref_ch,
                                expected
                            ),
                        });
                    }
                }
            }
        }
    }
    if reference.is_some() {
        matched.push("韵位已核对".to_string());
    }

    let errors = issues
        .iter()
        .filter(|issue| issue.severity == "error")
        .count();
    let score = round4((1.0 - 0.15 * errors as f64).clamp(0.0, 1.0));

    VariantEval {
        tune,
        variant,
        score,
        structure_ok: true,
        issues,
        conflicts,
        matched,
    }
}

fn assigned_issue_ids(drafts: &[DraftIssue]) -> (Vec<Issue>, BTreeMap<u32, Vec<String>>) {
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
            .then_with(|| a.message.cmp(&b.message))
    });
    let mut issues = Vec::new();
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
    (issues, by_line)
}

/// 校验词：`tune_hint` 为 `None` 时在全部词牌/格体中自动匹配最高分者。
pub fn validate_ci(
    text: &str,
    spectra: &SpectrumBook,
    data: &DataPack,
    profile: &str,
    tune_hint: Option<&str>,
) -> Result<ValidationReport, ExtError> {
    let line_texts = split_lines(text);
    if line_texts.is_empty() {
        return Err(ExtError::EmptyInput);
    }
    let line_chars_all: Vec<Vec<char>> = line_texts.iter().map(|l| line_chars(l)).collect();

    let tunes: Vec<&Tune> = match tune_hint {
        Some(name) => vec![spectra
            .find_tune(name)
            .map_err(|_| ExtError::TuneNotFound(name.to_string()))?],
        None => spectra.tunes.iter().collect(),
    };
    let mut evals: Vec<VariantEval> = Vec::new();
    for tune in &tunes {
        for variant in &tune.variants {
            evals.push(evaluate_variant(tune, variant, &line_chars_all, data));
        }
    }
    evals.sort_by(|a, b| {
        b.structure_ok
            .cmp(&a.structure_ok)
            .then_with(|| b.score.total_cmp(&a.score))
            .then_with(|| a.variant.id.cmp(&b.variant.id))
    });
    let chosen = &evals[0];

    let mut drafts: Vec<DraftIssue> = chosen.issues.clone();
    if !chosen.structure_ok {
        drafts.push(DraftIssue {
            rule_id: "ci.structure",
            rule_type: "other",
            severity: "error",
            line: None,
            char_index: None,
            expected: Some(format!("《{}》任一格体的句数与字数", chosen.tune.name)),
            actual: Some(format!("{} 句", line_chars_all.len())),
            message: format!(
                "无法匹配词牌《{}》任何格体：{}",
                chosen.tune.name,
                chosen.conflicts.join("；")
            ),
        });
    }
    let has_error = drafts.iter().any(|d| d.severity == "error");
    let status = if has_error { "fail" } else { "pass" };
    let (issues, by_line) = assigned_issue_ids(&drafts);
    let all_ids: Vec<String> = issues.iter().map(|i| i.issue_id.clone()).collect();

    // 逐句逐字明细
    let mut report_lines: Vec<ReportLine> = Vec::new();
    for (i, chars) in line_chars_all.iter().enumerate() {
        let spec_line: Option<&SpectrumLine> = chosen.variant.lines.get(i);
        let mut tones: Vec<String> = Vec::new();
        let mut report_chars: Vec<ReportChar> = Vec::new();
        let mut last_rhyme: Option<String> = None;
        for (j, ch) in chars.iter().enumerate() {
            let slot = spec_line
                .and_then(|line| line.slots.get(j))
                .map(String::as_str);
            let rhyme_kind = spec_line
                .and_then(|line| line.rhyme.as_ref())
                .filter(|rhyme| rhyme.kind != "换韵" && rhyme.positions.contains(&(j as u32)))
                .map(|rhyme| rhyme.kind.as_str());
            let reads = data.readings(&ch.to_string());
            let expected_slot = slot.filter(|slot| *slot != "中").map(normalize_tone);
            let picked = expected_slot
                .and_then(|expected| {
                    reads
                        .iter()
                        .copied()
                        .find(|reading| normalize_tone(&reading.tone) == expected)
                })
                .or_else(|| {
                    rhyme_kind.and_then(|kind| {
                        let expected = normalize_tone(kind);
                        reads
                            .iter()
                            .copied()
                            .find(|reading| normalize_tone(&reading.tone) == expected)
                    })
                })
                .or_else(|| reads.first().copied());
            let (pinyin, tone, rhyme) = match picked {
                Some(reading) => (
                    if reading.pinyin.is_empty() {
                        None
                    } else {
                        Some(reading.pinyin.clone())
                    },
                    normalize_tone(&reading.tone).to_string(),
                    reading.rhyme.clone(),
                ),
                None => (None, "?".to_string(), None),
            };
            let ok = slot.and_then(|slot| {
                if slot == "中" {
                    Some(true)
                } else if tone == "?" {
                    None
                } else {
                    Some(tone == normalize_tone(slot))
                }
            });
            if j + 1 == chars.len() {
                last_rhyme = rhyme.clone();
            }
            tones.push(tone.clone());
            report_chars.push(ReportChar {
                index: j as u32,
                ch: ch.to_string(),
                tone,
                pinyin,
                rhyme,
                ok,
                candidates: None,
            });
        }
        let line_has_rhyme = spec_line.and_then(|line| line.rhyme.as_ref()).is_some();
        report_lines.push(ReportLine {
            index: (i + 1) as u32,
            text: chars.iter().collect(),
            tones,
            rhyme: if line_has_rhyme { last_rhyme } else { None },
            chars: Some(report_chars),
            issue_ids: by_line.get(&((i + 1) as u32)).cloned(),
        });
    }

    let reading_paths = vec![ReadingPath {
        path_id: "path_1".to_string(),
        label: Some("默认读音路径".to_string()),
        status: if has_error { "invalid" } else { "valid" }.to_string(),
        score: chosen.score,
        selection: Some("默认读音".to_string()),
        chars: Vec::new(),
        violations: Some(all_ids),
    }];

    let mut sources: Vec<SourceRef> = data.sources.clone();
    sources.push(SourceRef {
        source_id: spectra.book.source_id.clone(),
        title: Some(spectra.book.name.clone()),
        version: spectra
            .book
            .edition
            .clone()
            .or_else(|| spectra.book.year.map(|year| year.to_string())),
        url: None,
        license: spectra.book.license.clone(),
        snapshot: None,
    });

    let candidates: Vec<Candidate> = evals
        .iter()
        .take(8)
        .map(|eval| Candidate {
            genre: Some(GENRE_CI.to_string()),
            form: format!("{}·{}", eval.tune.name, eval.variant.name),
            variant_id: Some(eval.variant.id.clone()),
            score: eval.score,
            matched: Some(eval.matched.clone()),
            conflicts: if eval.conflicts.is_empty() {
                None
            } else {
                Some(eval.conflicts.clone())
            },
        })
        .collect();

    let recognized = if chosen.structure_ok {
        Some(Recognized {
            genre: GENRE_CI.to_string(),
            form: format!("{}·{}", chosen.tune.name, chosen.variant.name),
            variant_id: Some(chosen.variant.id.clone()),
            standard: Some(data.rhyme_system.id.clone()),
            confidence: Some(chosen.score),
        })
    } else {
        None
    };

    let explain = if !chosen.structure_ok {
        format!(
            "无法匹配词牌《{}》任何格体：{}",
            chosen.tune.name,
            chosen.conflicts.join("；")
        )
    } else if has_error {
        format!(
            "《{}》{}：共 {} 处错误。{}",
            chosen.tune.name,
            chosen.variant.name,
            issues.len(),
            issues
                .iter()
                .take(3)
                .map(|issue| issue.message.clone())
                .collect::<Vec<_>>()
                .join(" ")
        )
    } else {
        format!(
            "《{}》{}：平仄与韵位合律。",
            chosen.tune.name, chosen.variant.name
        )
    };

    Ok(ValidationReport {
        schema_version: SCHEMA_VERSION.to_string(),
        report_id: None,
        generated_at: None,
        input: ReportInput {
            text: text.to_string(),
            genre: Some(GENRE_CI.to_string()),
            profile: Some(profile.to_string()),
            rhyme_system: Some(data.rhyme_system.id.clone()),
            script: None,
            include_explain: Some(true),
        },
        status: status.to_string(),
        profile: profile.to_string(),
        recognized,
        candidates,
        lines: report_lines,
        issues,
        reading_paths,
        sources,
        dataset_version: data.dataset_version.clone(),
        explain: Some(explain),
    })
}

/// 判断输入句式是否与词谱中任一格体一致（句数与每句字数完全匹配）。
///
/// `auto` 识别用它区分“确实命中某词牌结构”与“只是无法识别为近体诗”的
/// 普通文本，避免把任意多句文本硬套成词牌。
pub fn has_ci_structure(text: &str, spectra: &SpectrumBook) -> bool {
    let line_texts = split_lines(text);
    if line_texts.is_empty() {
        return false;
    }
    let line_lengths: Vec<usize> = line_texts.iter().map(|l| line_chars(l).len()).collect();
    spectra.tunes.iter().any(|tune| {
        tune.variants.iter().any(|variant| {
            variant.line_count as usize == line_lengths.len()
                && variant
                    .lines
                    .iter()
                    .zip(&line_lengths)
                    .all(|(spec_line, len)| spec_line.slots.len() == *len)
        })
    })
}
