//! 近体诗校验引擎：识别 → 读音路径搜索 → 平仄/押韵/粘对/孤平/三平尾 → 报告。

use crate::datapack::{DataPack, Reading};
use crate::model::*;
use crate::parser::{line_chars, split_lines};
use crate::patterns::{
    base_pattern, guping_position, is_flexible, is_rhyme_line, LineType, PATTERN_SEQUENCES,
};
use std::collections::{BTreeMap, HashSet};

/// 每个组合最多保留的读音路径数。
const MAX_PATHS: usize = 6;
/// 每句最多保留的读音候选数（控制组合规模：3^8 = 6561）。
const LINE_CANDIDATES: usize = 3;
/// 低于该置信度的读音不参与路径搜索。
const MIN_CONFIDENCE: f64 = 0.5;

#[derive(Debug, Clone)]
pub struct ValidateRequest {
    pub text: String,
    pub genre: Option<String>,
    pub profile: Option<String>,
    pub rhyme_system: Option<String>,
    pub script: Option<String>,
    pub include_explain: bool,
}

impl ValidateRequest {
    pub fn new(text: impl Into<String>) -> Self {
        Self {
            text: text.into(),
            genre: None,
            profile: None,
            rhyme_system: None,
            script: None,
            include_explain: true,
        }
    }

    fn profile_or_default(&self) -> String {
        self.profile.clone().unwrap_or_else(|| "strict".to_string())
    }
}

#[derive(Debug, Clone)]
struct IssueDraft {
    rule_id: String,
    rule_type: String,
    severity: String,
    line: Option<u32>,
    char_index: Option<u32>,
    expected: Option<String>,
    actual: Option<String>,
    message: String,
    suggestion: Option<String>,
    status: Option<String>,
}

impl IssueDraft {
    fn is_error(&self) -> bool {
        self.severity == "error"
    }
}

#[derive(Debug, Clone)]
struct LineCandidate {
    tones: Vec<String>,
    pinyins: Vec<String>,
    rhymes: Vec<Option<String>>,
    reading_indices: Vec<usize>,
    local_issues: Vec<IssueDraft>,
    local_errors: usize,
    local_warnings: usize,
    signature: String,
}

#[derive(Debug, Clone)]
struct FullPath {
    lines: Vec<LineCandidate>,
    all_issues: Vec<IssueDraft>,
    errors: usize,
    #[allow(dead_code)]
    warnings: usize,
    score: f64,
    /// 未截断的原始分（可为负），仅用于不同候选格式之间排序。
    raw_score: f64,
    signature: String,
}

struct PatternOutcome {
    seq_index: usize,
    seq_name: &'static str,
    paths: Vec<FullPath>,
    valid_exists: bool,
    invalid_exists: bool,
    best_valid: Option<FullPath>,
    best_invalid: Option<FullPath>,
    best_overall: FullPath,
}

fn round4(x: f64) -> f64 {
    (x * 10000.0).round() / 10000.0
}

fn normalize_tone(tone: &str) -> &str {
    match tone {
        "入" => "仄",
        "中" => "?",
        other => other,
    }
}

fn opposite_tone(tone: &str) -> &'static str {
    match tone {
        "平" => "仄",
        "仄" => "平",
        _ => "?",
    }
}

/// 展开 4 句基础循环为实际句数对应的句型序列。
///
/// 律诗首句入韵时，第 1 句是韵句，因此第 5 句不能机械重复第 1 句的
/// 韵句型，而应回到“首句不入韵”循环的首句（如仄起由 Qb 回到 Qa）。
fn pattern_line_types(seq_name: &str, seq: &[LineType; 4], count: usize) -> Vec<LineType> {
    if count == 8 && seq_name.ends_with("_ruyun") {
        let fifth = match seq[0] {
            LineType::Qb => LineType::Qa,
            LineType::Pb => LineType::Pa,
            other => other,
        };
        return vec![
            seq[0], seq[1], seq[2], seq[3], fifth, seq[1], seq[2], seq[3],
        ];
    }
    (0..count).map(|index| seq[index % 4]).collect()
}

fn form_name(len: usize, lines: usize) -> &'static str {
    match (len, lines) {
        (5, 4) => "五言绝句",
        (7, 4) => "七言绝句",
        (5, 8) => "五言律诗",
        (7, 8) => "七言律诗",
        _ => "近体诗",
    }
}

fn form_slug(len: usize, lines: usize) -> &'static str {
    match (len, lines) {
        (5, 4) => "wuyan.jueju",
        (7, 4) => "qiyan.jueju",
        (5, 8) => "wuyan.lvshi",
        (7, 8) => "qiyan.lvshi",
        _ => "shi",
    }
}

fn pattern_label(seq_name: &str) -> &'static str {
    match seq_name {
        "zeqi_buruyun" => "仄起首句不入韵",
        "zeqi_ruyun" => "仄起首句入韵",
        "pingqi_buruyun" => "平起首句不入韵",
        "pingqi_ruyun" => "平起首句入韵",
        _ => "",
    }
}

fn visible_readings<'a>(data: &'a DataPack, ch: &str) -> Vec<&'a Reading> {
    data.readings(ch)
        .into_iter()
        .filter(|r| r.confidence.unwrap_or(1.0) >= MIN_CONFIDENCE)
        .collect()
}

// ---------------------------------------------------------------------------
// 单句候选枚举
// ---------------------------------------------------------------------------

fn enumerate_line_candidates(
    line_no: u32,
    chars: &[char],
    kind: LineType,
    loose: bool,
    data: &DataPack,
) -> Vec<LineCandidate> {
    let len = chars.len();
    let base = base_pattern(kind, len);
    let base_chars: Vec<char> = base.chars().collect();
    let mut options: Vec<Vec<Reading>> = Vec::with_capacity(len);
    let mut missing: Vec<bool> = Vec::with_capacity(len);

    for &ch in chars {
        let key = ch.to_string();
        let reads: Vec<Reading> = visible_readings(data, &key).into_iter().cloned().collect();
        if reads.is_empty() {
            missing.push(true);
            options.push(vec![Reading {
                pinyin: "?".to_string(),
                tone: "?".to_string(),
                rhyme: None,
                confidence: Some(0.0),
                source_id: None,
            }]);
        } else {
            missing.push(false);
            options.push(reads);
        }
    }

    // 枚举该句读音组合（有上限保护）。
    let mut combos: Vec<Vec<usize>> = vec![Vec::new()];
    for opts in &options {
        let mut next = Vec::with_capacity(combos.len() * opts.len());
        for combo in &combos {
            for ri in 0..opts.len() {
                let mut c = combo.clone();
                c.push(ri);
                next.push(c);
            }
        }
        combos = next;
        if combos.len() > 4096 {
            combos.truncate(4096);
        }
    }

    let mut candidates: Vec<LineCandidate> = Vec::new();
    for combo in combos {
        let mut tones: Vec<String> = Vec::with_capacity(len);
        let mut pinyins: Vec<String> = Vec::with_capacity(len);
        let mut rhymes: Vec<Option<String>> = Vec::with_capacity(len);
        for (idx, &ri) in combo.iter().enumerate() {
            let r = &options[idx][ri];
            tones.push(normalize_tone(&r.tone).to_string());
            pinyins.push(r.pinyin.clone());
            rhymes.push(r.rhyme.clone());
        }

        let mut issues: Vec<IssueDraft> = Vec::new();

        // 未知字
        for idx in 0..len {
            if missing[idx] {
                issues.push(IssueDraft {
                    rule_id: "shi.unknown_char".to_string(),
                    rule_type: "other".to_string(),
                    severity: "error".to_string(),
                    line: Some(line_no),
                    char_index: Some(idx as u32),
                    expected: Some("已知字音".to_string()),
                    actual: Some(chars[idx].to_string()),
                    message: format!(
                        "第 {} 句第 {} 字“{}”不在当前字音数据包中，无法判定平仄与韵部。",
                        line_no,
                        idx + 1,
                        chars[idx]
                    ),
                    suggestion: None,
                    status: Some("confirmed".to_string()),
                });
            }
        }

        // 固定平仄
        for idx in 0..len {
            let t = tones[idx].as_str();
            if t == "?" {
                continue;
            }
            if is_flexible(kind, len, idx, loose) {
                continue;
            }
            let expected = base_chars.get(idx).copied().unwrap_or('?');
            if expected != '?' && t != expected.to_string() {
                issues.push(IssueDraft {
                    rule_id: "shi.fixed_tone".to_string(),
                    rule_type: "fixed_tone".to_string(),
                    severity: "error".to_string(),
                    line: Some(line_no),
                    char_index: Some(idx as u32),
                    expected: Some(expected.to_string()),
                    actual: Some(t.to_string()),
                    message: format!(
                        "第 {} 句第 {} 字“{}”应为{}声，实为{}声。",
                        line_no,
                        idx + 1,
                        chars[idx],
                        expected,
                        t
                    ),
                    suggestion: None,
                    status: Some("confirmed".to_string()),
                });
            }
        }

        // 三平尾
        if len >= 3 && tones[len - 3..].iter().all(|t| t == "平") {
            let tail: String = chars[len - 3..].iter().collect();
            issues.push(IssueDraft {
                rule_id: "shi.sanpingwei".to_string(),
                rule_type: "other".to_string(),
                severity: "error".to_string(),
                line: Some(line_no),
                char_index: Some((len - 3) as u32),
                expected: Some("非三平尾".to_string()),
                actual: Some("平平平".to_string()),
                message: format!("第 {} 句结尾三字“{}”连用三平，犯三平尾。", line_no, tail),
                suggestion: None,
                status: Some("confirmed".to_string()),
            });
        }

        // 三仄尾（提示级）
        if len >= 3 && tones[len - 3..].iter().all(|t| t == "仄") {
            let tail: String = chars[len - 3..].iter().collect();
            let severity = if loose { "info" } else { "warning" };
            issues.push(IssueDraft {
                rule_id: "shi.sanzewei".to_string(),
                rule_type: "other".to_string(),
                severity: severity.to_string(),
                line: Some(line_no),
                char_index: Some((len - 3) as u32),
                expected: Some("非三仄尾".to_string()),
                actual: Some("仄仄仄".to_string()),
                message: format!(
                    "第 {} 句结尾三字“{}”连用三仄，属三仄尾（{}）。",
                    line_no,
                    tail,
                    if loose {
                        "宽式提示"
                    } else {
                        "严格档提示"
                    }
                ),
                suggestion: None,
                status: Some("confirmed".to_string()),
            });
        }

        // 孤平
        if let Some(gp_idx) = guping_position(kind, len) {
            if tones.last().map(String::as_str) == Some("平") && tones[gp_idx] == "仄" {
                let flat_count = tones[..len - 1]
                    .iter()
                    .filter(|t| t.as_str() == "平")
                    .count();
                if flat_count == 1 {
                    issues.push(IssueDraft {
                        rule_id: "shi.guping".to_string(),
                        rule_type: "other".to_string(),
                        severity: "error".to_string(),
                        line: Some(line_no),
                        char_index: Some(gp_idx as u32),
                        expected: Some("平".to_string()),
                        actual: Some("仄".to_string()),
                        message: format!(
                            "第 {} 句第 {} 字“{}”作仄声，全句除韵脚外仅剩一个平声字，犯孤平。",
                            line_no,
                            gp_idx + 1,
                            chars[gp_idx]
                        ),
                        suggestion: None,
                        status: Some("confirmed".to_string()),
                    });
                }
            }
        }

        let local_errors = issues.iter().filter(|i| i.is_error()).count();
        let local_warnings = issues.len() - local_errors;
        let signature = format!(
            "{}|{}",
            tones.join(""),
            rhymes.last().cloned().flatten().unwrap_or_default()
        );
        candidates.push(LineCandidate {
            tones,
            pinyins,
            rhymes,
            reading_indices: combo,
            local_issues: issues,
            local_errors,
            local_warnings,
            signature,
        });
    }

    // 排序（少错优先、少提示优先、读数序靠前优先）并去重。
    candidates.sort_by(|a, b| {
        a.local_errors
            .cmp(&b.local_errors)
            .then(a.local_warnings.cmp(&b.local_warnings))
            .then_with(|| a.reading_indices.cmp(&b.reading_indices))
    });
    let mut seen: HashSet<String> = HashSet::new();
    let mut deduped = Vec::new();
    for c in candidates {
        if seen.insert(c.signature.clone()) {
            deduped.push(c);
        }
        if deduped.len() >= LINE_CANDIDATES {
            break;
        }
    }
    deduped
}

// ---------------------------------------------------------------------------
// 跨句校验：粘对 + 押韵
// ---------------------------------------------------------------------------

fn cross_issues(
    line_chars_all: &[Vec<char>],
    lines: &[LineCandidate],
    seq: &[LineType],
) -> Vec<IssueDraft> {
    let mut issues = Vec::new();
    let n = lines.len();

    // 粘对（看每句第二字的平仄）
    for i in 0..n.saturating_sub(1) {
        let a = lines[i].tones.get(1).map(String::as_str).unwrap_or("?");
        let b = lines[i + 1].tones.get(1).map(String::as_str).unwrap_or("?");
        if a == "?" || b == "?" {
            continue;
        }
        let is_pair = i % 2 == 0;
        if is_pair {
            if a == b {
                issues.push(IssueDraft {
                    rule_id: "shi.opposition".to_string(),
                    rule_type: "opposition".to_string(),
                    severity: "error".to_string(),
                    line: Some((i + 2) as u32),
                    char_index: Some(1),
                    expected: Some(opposite_tone(a).to_string()),
                    actual: Some(b.to_string()),
                    message: format!(
                        "第 {} 句与第 {} 句第二字失对（第 {} 句为{}声，第 {} 句也为{}声）。",
                        i + 1,
                        i + 2,
                        i + 1,
                        a,
                        i + 2,
                        b
                    ),
                    suggestion: None,
                    status: Some("confirmed".to_string()),
                });
            }
        } else if a != b {
            issues.push(IssueDraft {
                rule_id: "shi.adhesion".to_string(),
                rule_type: "adhesion".to_string(),
                severity: "error".to_string(),
                line: Some((i + 2) as u32),
                char_index: Some(1),
                expected: Some(a.to_string()),
                actual: Some(b.to_string()),
                message: format!(
                    "第 {} 句与第 {} 句第二字失粘（第 {} 句为{}声，第 {} 句为{}声）。",
                    i + 1,
                    i + 2,
                    i + 1,
                    a,
                    i + 2,
                    b
                ),
                suggestion: None,
                status: Some("confirmed".to_string()),
            });
        }
    }

    // 押韵：平收句（韵句）末字必须为平声，且韵部一致。
    let mut reference: Option<(usize, String, String)> = None;
    for i in 0..n {
        if !is_rhyme_line(seq[i]) {
            continue;
        }
        let len = line_chars_all[i].len();
        let t = lines[i].tones.last().map(String::as_str).unwrap_or("?");
        if t == "?" {
            continue;
        }
        let ch = line_chars_all[i].last().copied().unwrap_or('?');
        if t != "平" {
            issues.push(IssueDraft {
                rule_id: "shi.rhyme".to_string(),
                rule_type: "rhyme".to_string(),
                severity: "error".to_string(),
                line: Some((i + 1) as u32),
                char_index: Some(len.saturating_sub(1) as u32),
                expected: Some("平".to_string()),
                actual: Some(t.to_string()),
                message: format!("第 {} 句韵脚“{}”读{}声，近体诗韵脚应为平声。", i + 1, ch, t),
                suggestion: None,
                status: Some("confirmed".to_string()),
            });
            continue;
        }
        if let Some(group) = lines[i].rhymes.last().cloned().flatten() {
            if let Some((ref_line, ref_ch, ref_group)) = &reference {
                if &group != ref_group {
                    issues.push(IssueDraft {
                        rule_id: "shi.rhyme".to_string(),
                        rule_type: "rhyme".to_string(),
                        severity: "error".to_string(),
                        line: Some((i + 1) as u32),
                        char_index: Some(len.saturating_sub(1) as u32),
                        expected: Some(ref_group.clone()),
                        actual: Some(group.clone()),
                        message: format!(
                            "第 {} 句韵脚“{}”属{}，与第 {} 句韵脚“{}”（{}）不押韵。",
                            i + 1,
                            ch,
                            group,
                            ref_line,
                            ref_ch,
                            ref_group
                        ),
                        suggestion: None,
                        status: Some("confirmed".to_string()),
                    });
                }
            } else {
                reference = Some((i + 1, ch.to_string(), group));
            }
        }
    }

    issues
}

// ---------------------------------------------------------------------------
// 单一组合（4 种平仄格式之一）的读音路径搜索
// ---------------------------------------------------------------------------

fn evaluate_pattern(
    seq_index: usize,
    seq_name: &'static str,
    seq: &[LineType; 4],
    line_chars_all: &[Vec<char>],
    loose: bool,
    data: &DataPack,
) -> PatternOutcome {
    let n = line_chars_all.len();
    let line_kinds = pattern_line_types(seq_name, seq, n);
    let per_line: Vec<Vec<LineCandidate>> = (0..n)
        .map(|i| {
            enumerate_line_candidates(
                (i + 1) as u32,
                &line_chars_all[i],
                line_kinds[i],
                loose,
                data,
            )
        })
        .collect();

    let mut paths: Vec<FullPath> = Vec::new();
    let mut indices = vec![0usize; n];
    loop {
        let picked: Vec<LineCandidate> = (0..n).map(|i| per_line[i][indices[i]].clone()).collect();
        let cross = cross_issues(line_chars_all, &picked, &line_kinds);
        let mut all: Vec<IssueDraft> = Vec::new();
        for c in &picked {
            all.extend(c.local_issues.iter().cloned());
        }
        all.extend(cross);
        let errors = all.iter().filter(|i| i.is_error()).count();
        let warnings = all.len() - errors;
        let raw_score = 1.0 - 0.15 * errors as f64 - 0.03 * warnings as f64;
        let score = round4(raw_score.clamp(0.0, 1.0));
        let signature = format!(
            "{}||{}",
            picked
                .iter()
                .map(|c| c.tones.concat())
                .collect::<Vec<_>>()
                .join("/"),
            (0..n)
                .filter(|i| is_rhyme_line(line_kinds[*i]))
                .map(|i| {
                    picked[i]
                        .rhymes
                        .last()
                        .cloned()
                        .flatten()
                        .unwrap_or_default()
                })
                .collect::<Vec<_>>()
                .join("/")
        );
        paths.push(FullPath {
            lines: picked,
            all_issues: all,
            errors,
            warnings,
            score,
            raw_score,
            signature,
        });

        // 递增进位，枚举全部组合。
        let mut pos = n;
        let mut done = false;
        while pos > 0 {
            pos -= 1;
            indices[pos] += 1;
            if indices[pos] < per_line[pos].len() {
                break;
            }
            indices[pos] = 0;
            if pos == 0 {
                done = true;
            }
        }
        if done || n == 0 {
            break;
        }
    }

    // 合律（0 error）优先，其次分数降序，再按签名升序保证确定性。
    paths.sort_by(|a, b| {
        let av = a.errors > 0;
        let bv = b.errors > 0;
        av.cmp(&bv)
            .then_with(|| b.raw_score.total_cmp(&a.raw_score))
            .then_with(|| a.signature.cmp(&b.signature))
    });
    let mut seen: HashSet<String> = HashSet::new();
    let mut unique: Vec<FullPath> = Vec::new();
    for p in paths {
        if seen.insert(p.signature.clone()) {
            unique.push(p);
        }
    }

    let valid_exists = unique.iter().any(|p| p.errors == 0);
    let invalid_exists = unique.iter().any(|p| p.errors > 0);
    let best_valid = unique.iter().find(|p| p.errors == 0).cloned();
    let best_invalid = unique.iter().find(|p| p.errors > 0).cloned();
    let best_overall = unique
        .first()
        .cloned()
        .expect("per_line always yields at least one candidate");
    let truncated: Vec<FullPath> = unique.into_iter().take(MAX_PATHS).collect();

    PatternOutcome {
        seq_index,
        seq_name,
        paths: truncated,
        valid_exists,
        invalid_exists,
        best_valid,
        best_invalid,
        best_overall,
    }
}

// ---------------------------------------------------------------------------
// 报告组装
// ---------------------------------------------------------------------------

fn build_issues(drafts: &[IssueDraft]) -> (Vec<Issue>, BTreeMap<u32, Vec<String>>) {
    let mut sorted: Vec<IssueDraft> = drafts.to_vec();
    sorted.sort_by(|a, b| {
        a.line
            .unwrap_or(0)
            .cmp(&b.line.unwrap_or(0))
            .then(
                a.char_index
                    .unwrap_or(u32::MAX)
                    .cmp(&b.char_index.unwrap_or(u32::MAX)),
            )
            .then_with(|| a.rule_id.cmp(&b.rule_id))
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
            rule_id: d.rule_id,
            rule_type: d.rule_type,
            severity: d.severity,
            line: d.line,
            char_index: d.char_index,
            expected: d.expected,
            actual: d.actual,
            message: d.message,
            suggestion: d.suggestion,
            status: d.status,
            source: None,
        });
    }
    (issues, by_line)
}

fn char_ok(kind: LineType, len: usize, idx: usize, tone: &str, loose: bool) -> Option<bool> {
    if tone == "?" {
        return None;
    }
    if is_flexible(kind, len, idx, loose) {
        return Some(true);
    }
    let base = base_pattern(kind, len);
    let expected = base.chars().nth(idx)?;
    Some(tone == expected.to_string())
}

#[allow(clippy::too_many_arguments)]
fn make_report_lines(
    line_chars_all: &[Vec<char>],
    path: &FullPath,
    seq: &[LineType],
    data: &DataPack,
    loose: bool,
    ambiguous: &[Vec<bool>],
    by_line: &BTreeMap<u32, Vec<String>>,
) -> Vec<ReportLine> {
    let mut out = Vec::new();
    for (i, chars) in line_chars_all.iter().enumerate() {
        let len = chars.len();
        let kind = seq[i];
        let mut tones: Vec<String> = Vec::with_capacity(len);
        let mut report_chars: Vec<ReportChar> = Vec::with_capacity(len);
        let mut last_rhyme: Option<String> = None;

        for j in 0..len {
            let ch = chars[j];
            let key = ch.to_string();
            let reads = visible_readings(data, &key);
            let is_amb = ambiguous
                .get(i)
                .and_then(|v| v.get(j))
                .copied()
                .unwrap_or(false);
            if is_amb {
                let mut pinyins: Vec<String> = Vec::new();
                let mut cands: Vec<CharCandidate> = Vec::new();
                for r in &reads {
                    if !pinyins.contains(&r.pinyin) {
                        pinyins.push(r.pinyin.clone());
                    }
                    cands.push(CharCandidate {
                        tone: normalize_tone(&r.tone).to_string(),
                        pinyin: r.pinyin.clone(),
                        rhyme: r.rhyme.clone(),
                        source_id: r
                            .source_id
                            .clone()
                            .unwrap_or_else(|| data.default_source_id()),
                        confidence: r.confidence,
                    });
                }
                tones.push("?".to_string());
                report_chars.push(ReportChar {
                    index: j as u32,
                    ch: key,
                    tone: "?".to_string(),
                    pinyin: Some(pinyins.join(" / ")),
                    rhyme: None,
                    ok: None,
                    candidates: Some(cands),
                });
            } else {
                let tone = path.lines[i].tones[j].clone();
                let pinyin = path.lines[i].pinyins[j].clone();
                let rhyme = path.lines[i].rhymes[j].clone();
                let ok = char_ok(kind, len, j, &tone, loose);
                let candidates = if reads.len() > 1 {
                    Some(
                        reads
                            .iter()
                            .map(|r| CharCandidate {
                                tone: normalize_tone(&r.tone).to_string(),
                                pinyin: r.pinyin.clone(),
                                rhyme: r.rhyme.clone(),
                                source_id: r
                                    .source_id
                                    .clone()
                                    .unwrap_or_else(|| data.default_source_id()),
                                confidence: r.confidence,
                            })
                            .collect(),
                    )
                } else {
                    None
                };
                if j == len - 1 {
                    last_rhyme = rhyme.clone();
                }
                tones.push(tone.clone());
                report_chars.push(ReportChar {
                    index: j as u32,
                    ch: key,
                    tone,
                    pinyin: Some(pinyin),
                    rhyme,
                    ok,
                    candidates,
                });
            }
        }

        let rhyme_field = if is_rhyme_line(kind) {
            last_rhyme
        } else {
            None
        };
        out.push(ReportLine {
            index: (i + 1) as u32,
            text: chars.iter().collect(),
            tones,
            rhyme: rhyme_field,
            chars: Some(report_chars),
            issue_ids: by_line.get(&((i + 1) as u32)).cloned(),
        });
    }
    out
}

fn make_reading_path(
    path_id: &str,
    path: &FullPath,
    line_chars_all: &[Vec<char>],
    data: &DataPack,
    label: &str,
    violations: Vec<String>,
) -> ReadingPath {
    let mut chars_out = Vec::new();
    let mut parts = Vec::new();
    for (i, line) in line_chars_all.iter().enumerate() {
        for (j, ch) in line.iter().enumerate() {
            let key = ch.to_string();
            let reads = visible_readings(data, &key);
            if reads.len() > 1 {
                let tone = path.lines[i].tones[j].clone();
                let pinyin = path.lines[i].pinyins[j].clone();
                let rhyme = path.lines[i].rhymes[j].clone();
                parts.push(format!("{}={}（{}）", ch, pinyin, tone));
                chars_out.push(PathChar {
                    line: (i + 1) as u32,
                    char_index: j as u32,
                    ch: key,
                    tone,
                    pinyin,
                    rhyme,
                });
            }
        }
    }
    ReadingPath {
        path_id: path_id.to_string(),
        label: Some(label.to_string()),
        status: if path.errors == 0 {
            "valid".to_string()
        } else {
            "invalid".to_string()
        },
        score: path.score,
        selection: Some(if parts.is_empty() {
            "默认读音".to_string()
        } else {
            parts.join("；")
        }),
        chars: chars_out,
        violations: Some(violations),
    }
}

fn build_candidates(
    outcomes: &[PatternOutcome],
    form: &str,
    slug: &str,
    len: usize,
    n: usize,
) -> Vec<Candidate> {
    let mut out = Vec::new();
    for o in outcomes {
        let path = if o.valid_exists {
            o.best_valid.as_ref().unwrap_or(&o.best_overall)
        } else {
            &o.best_overall
        };
        let mut matched = vec![format!("句数={}", n), format!("每句{}字", len)];
        if path.errors == 0 {
            matched.push("平仄、押韵、粘对合律".to_string());
        }
        let conflicts: Vec<String> = path
            .all_issues
            .iter()
            .filter(|i| i.is_error())
            .take(3)
            .map(|i| i.message.clone())
            .collect();
        out.push(Candidate {
            genre: Some("shi".to_string()),
            form: form.to_string(),
            variant_id: Some(format!("shi.{}.{}", slug, o.seq_name)),
            score: path.score,
            matched: Some(matched),
            conflicts: if conflicts.is_empty() {
                None
            } else {
                Some(conflicts)
            },
        });
    }
    out
}

// ---------------------------------------------------------------------------
// 入口
// ---------------------------------------------------------------------------

pub fn validate(req: &ValidateRequest, data: &DataPack) -> ValidationReport {
    let profile = req.profile_or_default();
    let loose = profile == "loose";
    let input = ReportInput {
        text: req.text.clone(),
        genre: Some(req.genre.clone().unwrap_or_else(|| "auto".to_string())),
        profile: Some(profile.clone()),
        rhyme_system: Some(
            req.rhyme_system
                .clone()
                .unwrap_or_else(|| "auto".to_string()),
        ),
        script: req.script.clone(),
        include_explain: Some(req.include_explain),
    };

    let line_texts = split_lines(&req.text);
    let line_chars_all: Vec<Vec<char>> = line_texts.iter().map(|l| line_chars(l)).collect();
    let n = line_chars_all.len();
    let len = line_chars_all.first().map(|l| l.len()).unwrap_or(0);
    let form_ok = (len == 5 || len == 7)
        && (n == 4 || n == 8)
        && line_chars_all.iter().all(|l| l.len() == len);

    if !form_ok {
        return unrecognized_report(input, &req.text, &line_chars_all, data, profile);
    }

    let form = form_name(len, n);
    let slug = form_slug(len, n);
    let first_line_flat = line_chars_all
        .first()
        .and_then(|line| line.last())
        .map(|ch| {
            visible_readings(data, &ch.to_string())
                .iter()
                .any(|reading| normalize_tone(&reading.tone) == "平")
        })
        .unwrap_or(false);

    // 4 种格式（仄起/平起 × 首句入韵/不入韵）逐一评估，按最优路径排序。
    let mut outcomes: Vec<PatternOutcome> = PATTERN_SEQUENCES
        .iter()
        .enumerate()
        .map(|(idx, entry)| evaluate_pattern(idx, entry.0, &entry.1, &line_chars_all, loose, data))
        .collect();
    outcomes.sort_by(|a, b| {
        let ar = if a.valid_exists { 0u8 } else { 1u8 };
        let br = if b.valid_exists { 0u8 } else { 1u8 };
        ar.cmp(&br)
            .then_with(|| {
                b.best_overall
                    .raw_score
                    .total_cmp(&a.best_overall.raw_score)
            })
            // 首句末字为平声时必须优先“首句入韵”格体，避免同分时误选
            // “首句不入韵”并把合律的韵脚报成平仄错误。
            .then_with(|| {
                let a_ruyun = PATTERN_SEQUENCES[a.seq_index].0.ends_with("_ruyun");
                let b_ruyun = PATTERN_SEQUENCES[b.seq_index].0.ends_with("_ruyun");
                (a_ruyun != first_line_flat).cmp(&(b_ruyun != first_line_flat))
            })
            .then_with(|| a.seq_index.cmp(&b.seq_index))
    });

    let chosen = &outcomes[0];
    let seq = PATTERN_SEQUENCES[chosen.seq_index].1;
    let line_kinds = pattern_line_types(chosen.seq_name, &seq, n);
    let candidates = build_candidates(&outcomes, form, slug, len, n);
    let variant_id = format!("shi.{}.{}", slug, chosen.seq_name);
    let pattern_cn = pattern_label(chosen.seq_name);

    let status = if chosen.valid_exists && chosen.invalid_exists {
        "pending"
    } else if chosen.valid_exists {
        "pass"
    } else {
        "fail"
    };

    let no_ambiguity: Vec<Vec<bool>> = vec![vec![false; len]; n];
    let (report_lines, issues, reading_paths, recognized, explain) = match status {
        "pass" => {
            let path = chosen.best_valid.as_ref().unwrap_or(&chosen.best_overall);
            let (issues, by_line) = build_issues(&path.all_issues);
            let lines = make_report_lines(
                &line_chars_all,
                path,
                &line_kinds,
                data,
                loose,
                &no_ambiguity,
                &by_line,
            );
            let mut paths = Vec::new();
            for (k, p) in chosen
                .paths
                .iter()
                .filter(|p| p.errors == 0)
                .take(3)
                .enumerate()
            {
                let label = if k == 0 {
                    "读音路径（合律）"
                } else {
                    "读音路径（合律，备选）"
                };
                paths.push(make_reading_path(
                    &format!("path_{}", k + 1),
                    p,
                    &line_chars_all,
                    data,
                    label,
                    Vec::new(),
                ));
            }
            let recognized = Recognized {
                genre: "shi".to_string(),
                form: form.to_string(),
                variant_id: Some(variant_id),
                standard: Some(data.rhyme_system.id.clone()),
                confidence: Some(path.score),
            };
            let explain = if path.all_issues.is_empty() {
                format!("{}（{}）：平仄、押韵、粘对全部合律。", form, pattern_cn)
            } else {
                format!(
                    "{}（{}）：合律，共有 {} 条提示。",
                    form,
                    pattern_cn,
                    path.all_issues.len()
                )
            };
            (lines, issues, paths, Some(recognized), explain)
        }
        "fail" => {
            let path = &chosen.best_overall;
            let (issues, by_line) = build_issues(&path.all_issues);
            let lines = make_report_lines(
                &line_chars_all,
                path,
                &line_kinds,
                data,
                loose,
                &no_ambiguity,
                &by_line,
            );
            let all_ids: Vec<String> = issues.iter().map(|i| i.issue_id.clone()).collect();
            let paths = vec![make_reading_path(
                "path_1",
                path,
                &line_chars_all,
                data,
                "读音路径（出律）",
                all_ids,
            )];
            let recognized = Recognized {
                genre: "shi".to_string(),
                form: form.to_string(),
                variant_id: Some(variant_id),
                standard: Some(data.rhyme_system.id.clone()),
                confidence: Some(path.score),
            };
            let explain = format!(
                "{}（{}）：共 {} 处错误、{} 条提示。{}",
                form,
                pattern_cn,
                path.errors,
                path.warnings,
                path.all_issues
                    .iter()
                    .filter(|i| i.is_error())
                    .take(3)
                    .map(|i| i.message.clone())
                    .collect::<Vec<_>>()
                    .join(" ")
            );
            (lines, issues, paths, Some(recognized), explain)
        }
        _ => {
            // pending：存在有效路径与无效路径相互冲突。
            let valid = chosen.best_valid.as_ref().unwrap_or(&chosen.best_overall);
            let invalid = chosen.best_invalid.as_ref().unwrap_or(&chosen.best_overall);

            let mut ambiguous: Vec<Vec<bool>> = vec![vec![false; len]; n];
            for i in 0..n {
                for j in 0..len {
                    let tv = valid.lines[i].tones[j].as_str();
                    let ti = invalid.lines[i].tones[j].as_str();
                    let rv = &valid.lines[i].rhymes[j];
                    let ri = &invalid.lines[i].rhymes[j];
                    if tv != ti || rv != ri {
                        ambiguous[i][j] = true;
                    }
                }
            }

            let mut drafts: Vec<IssueDraft> = invalid
                .all_issues
                .iter()
                .map(|d| {
                    let mut x = d.clone();
                    x.status = Some("pending".to_string());
                    x
                })
                .collect();
            for i in 0..n {
                for j in 0..len {
                    if !ambiguous[i][j] {
                        continue;
                    }
                    let ch = line_chars_all[i][j];
                    let reads = visible_readings(data, &ch.to_string());
                    let labels: Vec<String> = reads
                        .iter()
                        .map(|r| format!("{}（{}）", r.pinyin, normalize_tone(&r.tone)))
                        .collect();
                    drafts.push(IssueDraft {
                        rule_id: "shi.duoyin".to_string(),
                        rule_type: "other".to_string(),
                        severity: "warning".to_string(),
                        line: Some((i + 1) as u32),
                        char_index: Some(j as u32),
                        expected: Some("唯一读音".to_string()),
                        actual: Some("多音字".to_string()),
                        message: format!(
                            "第 {} 句第 {} 字“{}”有 {} 种读音：{}；不同读音导致相反结论，需结合语义确认。",
                            i + 1,
                            j + 1,
                            ch,
                            reads.len(),
                            labels.join("、")
                        ),
                        suggestion: None,
                        status: Some("pending".to_string()),
                    });
                }
            }
            let (issues, by_line) = build_issues(&drafts);
            let invalid_violations: Vec<String> = issues
                .iter()
                .filter(|iss| iss.rule_id != "shi.duoyin")
                .map(|i| i.issue_id.clone())
                .collect();
            let lines = make_report_lines(
                &line_chars_all,
                valid,
                &line_kinds,
                data,
                loose,
                &ambiguous,
                &by_line,
            );

            let mut paths = vec![
                make_reading_path(
                    "path_1",
                    valid,
                    &line_chars_all,
                    data,
                    "读音路径（合律）",
                    Vec::new(),
                ),
                make_reading_path(
                    "path_2",
                    invalid,
                    &line_chars_all,
                    data,
                    "读音路径（出律）",
                    invalid_violations,
                ),
            ];
            for (k, p) in chosen
                .paths
                .iter()
                .filter(|p| p.errors == 0)
                .skip(1)
                .take(MAX_PATHS.saturating_sub(paths.len()))
                .enumerate()
            {
                paths.push(make_reading_path(
                    &format!("path_{}", k + 3),
                    p,
                    &line_chars_all,
                    data,
                    "读音路径（合律，备选）",
                    Vec::new(),
                ));
            }

            let recognized = Recognized {
                genre: "shi".to_string(),
                form: form.to_string(),
                variant_id: Some(variant_id),
                standard: Some(data.rhyme_system.id.clone()),
                confidence: Some(valid.score),
            };
            let explain = format!(
                "{}（{}）：存在多音字歧义（{}），不同读音结论相反，标记为待确认，已保留 {} 条读音路径。",
                form,
                pattern_cn,
                issues
                    .iter()
                    .filter(|i| i.rule_id == "shi.duoyin")
                    .map(|i| i.message.clone())
                    .collect::<Vec<_>>()
                    .join(" "),
                paths.len()
            );
            (lines, issues, paths, Some(recognized), explain)
        }
    };

    ValidationReport {
        schema_version: SCHEMA_VERSION.to_string(),
        report_id: None,
        generated_at: None,
        input,
        status: status.to_string(),
        profile,
        recognized,
        candidates,
        lines: report_lines,
        issues,
        reading_paths,
        sources: data.sources.clone(),
        dataset_version: data.dataset_version.clone(),
        explain: if req.include_explain {
            Some(explain)
        } else {
            None
        },
    }
}

fn unrecognized_report(
    input: ReportInput,
    raw_text: &str,
    line_chars_all: &[Vec<char>],
    data: &DataPack,
    profile: String,
) -> ValidationReport {
    let lengths: Vec<String> = line_chars_all.iter().map(|l| l.len().to_string()).collect();
    let draft = IssueDraft {
        rule_id: "shi.form".to_string(),
        rule_type: "other".to_string(),
        severity: "error".to_string(),
        line: None,
        char_index: None,
        expected: Some("4 或 8 句、每句 5 或 7 字".to_string()),
        actual: Some(format!(
            "{} 句（每句字数：{}）",
            line_chars_all.len(),
            if lengths.is_empty() {
                "无".to_string()
            } else {
                lengths.join("/")
            }
        )),
        message: format!(
            "无法识别为近体诗：识别到 {} 句，每句字数分别为 {}；近体诗要求 4 句或 8 句且每句 5 字或 7 字。",
            line_chars_all.len(),
            if lengths.is_empty() {
                "无".to_string()
            } else {
                lengths.join("/")
            }
        ),
        suggestion: None,
        status: Some("confirmed".to_string()),
    };
    let (issues, _) = build_issues(&[draft]);

    let lines: Vec<ReportLine> = if line_chars_all.is_empty() {
        vec![ReportLine {
            index: 1,
            text: raw_text.trim().to_string(),
            tones: vec!["?".to_string()],
            rhyme: None,
            chars: None,
            issue_ids: None,
        }]
    } else {
        line_chars_all
            .iter()
            .enumerate()
            .map(|(i, chars)| {
                let tones: Vec<String> = chars
                    .iter()
                    .map(|ch| {
                        data.readings(&ch.to_string())
                            .first()
                            .map(|r| normalize_tone(&r.tone).to_string())
                            .unwrap_or_else(|| "?".to_string())
                    })
                    .collect();
                ReportLine {
                    index: (i + 1) as u32,
                    text: chars.iter().collect(),
                    tones,
                    rhyme: None,
                    chars: None,
                    issue_ids: None,
                }
            })
            .collect()
    };

    ValidationReport {
        schema_version: SCHEMA_VERSION.to_string(),
        report_id: None,
        generated_at: None,
        input,
        status: "fail".to_string(),
        profile,
        recognized: None,
        candidates: Vec::new(),
        lines,
        issues,
        reading_paths: Vec::new(),
        sources: data.sources.clone(),
        dataset_version: data.dataset_version.clone(),
        explain: Some("输入不满足近体诗句式（4/8 句 × 5/7 字），未进行格律判定。".to_string()),
    }
}
