//! CX-006 固定夹具测试：词正体/变格、曲/对联骨架、逆配词谱基础算法。

use data_format::SpectrumBook;
use metre_core::DataPack;
use metre_ext::{
    has_ci_structure, reverse_match, validate_ci, validate_duilian, validate_qu, ExtError,
    ReverseMatchResult,
};

const DATAPACK: &str = include_str!("fixtures/ci_datapack.json");
const SPECTRA: &str = include_str!("fixtures/ci_spectrum.json");

const YIJIANGNAN: &str = "江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？";

fn data() -> DataPack {
    DataPack::from_json_str(DATAPACK).expect("ci datapack parses")
}

fn spectra() -> SpectrumBook {
    SpectrumBook::from_json_str(SPECTRA).expect("ci spectrum parses")
}

#[test]
fn fixtures_parse() {
    let s = spectra();
    let tune = s.find_tune("忆江南").unwrap();
    assert_eq!(tune.variants.len(), 2);
    assert_eq!(tune.standard_variant().unwrap().line_count, 5);
    assert_eq!(tune.variants[1].line_count, 10);
    assert_eq!(tune.variants[1].char_count, 54);
}

#[test]
fn ci_zhengti_passes_and_is_recognized() {
    let report = validate_ci(YIJIANGNAN, &spectra(), &data(), "strict", None).unwrap();
    assert_eq!(report.status, "pass", "issues: {:?}", report.issues);
    assert!(report.issues.is_empty());
    let rec = report.recognized.as_ref().unwrap();
    assert_eq!(rec.genre, "ci");
    assert_eq!(rec.variant_id.as_deref(), Some("ci.yijiangnan.zhengti"));
    assert!(rec.form.contains("忆江南"));
    assert_eq!(report.lines.len(), 5);

    // 候选按得分排序：正体 1.0；双调变格句数不符（需 10 句、输入 5 句）记冲突、得分 0。
    assert_eq!(report.candidates.len(), 2);
    assert_eq!(
        report.candidates[0].variant_id.as_deref(),
        Some("ci.yijiangnan.zhengti")
    );
    assert_eq!(report.candidates[0].score, 1.0);
    assert_eq!(
        report.candidates[1].variant_id.as_deref(),
        Some("ci.yijiangnan.youyiti_shuangdiao")
    );
    assert_eq!(report.candidates[1].score, 0.0);
    assert!(report.candidates[1]
        .conflicts
        .as_ref()
        .unwrap()
        .iter()
        .any(|c| c.contains("句数不符")));

    // 数据版本与词谱来源都写入报告。
    assert_eq!(report.dataset_version.version, "fixture-ext-2026-12-30");
    assert!(report.sources.iter().any(|s| s.source_id == "qinding_cipu"));
    assert_eq!(report.lines[1].rhyme.as_deref(), Some("下平十三覃"));
}

#[test]
fn ci_shuangdiao_variant_matches() {
    let doubled = format!("{YIJIANGNAN}{YIJIANGNAN}");
    let report = validate_ci(&doubled, &spectra(), &data(), "strict", Some("忆江南")).unwrap();
    assert_eq!(report.status, "pass", "issues: {:?}", report.issues);
    assert_eq!(report.lines.len(), 10);
    let rec = report.recognized.as_ref().unwrap();
    assert_eq!(
        rec.variant_id.as_deref(),
        Some("ci.yijiangnan.youyiti_shuangdiao")
    );
    assert_eq!(report.candidates[0].score, 1.0);

    // 正体变体只有 5 句，面对 10 句输入应记“句数不符”冲突、得分 0。
    let zhengti = report
        .candidates
        .iter()
        .find(|c| c.variant_id.as_deref() == Some("ci.yijiangnan.zhengti"))
        .unwrap();
    assert_eq!(zhengti.score, 0.0);
    let conflicts = zhengti.conflicts.as_ref().unwrap();
    assert!(conflicts.iter().any(|c| c.contains("句数不符")));
}

#[test]
fn ci_reports_rhyme_group_mismatch() {
    // 末句韵脚改为“东”（平声但属上平一东），与“谙/蓝”（下平十三覃）不同韵部。
    let text = "江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江东？";
    let report = validate_ci(text, &spectra(), &data(), "strict", None).unwrap();
    assert_eq!(report.status, "fail");
    let rhyme = report
        .issues
        .iter()
        .find(|i| i.rule_id == "ci.rhyme")
        .expect("ci.rhyme issue");
    assert_eq!(rhyme.line, Some(5));
    assert_eq!(rhyme.char_index, Some(4));
    assert_eq!(rhyme.expected.as_deref(), Some("下平十三覃"));
    assert_eq!(rhyme.actual.as_deref(), Some("上平一东"));
}

#[test]
fn ci_reports_tone_and_rhyme_tone_error() {
    // 末句韵脚改为“北”（入声仄），既不合平仄槽位，也不是平声韵。
    let text = "江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江北？";
    let report = validate_ci(text, &spectra(), &data(), "strict", None).unwrap();
    assert_eq!(report.status, "fail");
    let tone = report
        .issues
        .iter()
        .find(|i| i.rule_id == "ci.fixed_tone")
        .expect("ci.fixed_tone issue");
    assert_eq!(tone.line, Some(5));
    assert_eq!(tone.char_index, Some(4));
    assert_eq!(tone.expected.as_deref(), Some("平"));
    assert_eq!(tone.actual.as_deref(), Some("仄"));
    assert!(report.issues.iter().any(|i| i.rule_id == "ci.rhyme"));
    // 每句都标出 issue_ids。
    assert!(report.lines[4]
        .issue_ids
        .as_ref()
        .map(|ids| !ids.is_empty())
        .unwrap_or(false));
}

#[test]
fn ci_structure_mismatch_fails_with_conflict() {
    let report = validate_ci("江南好，风景旧曾谙。", &spectra(), &data(), "strict", None).unwrap();
    assert_eq!(report.status, "fail");
    let structure = report
        .issues
        .iter()
        .find(|i| i.rule_id == "ci.structure")
        .expect("ci.structure issue");
    assert_eq!(structure.severity, "error");
    assert!(report.candidates.iter().all(|c| c
        .conflicts
        .as_ref()
        .map(|v| !v.is_empty())
        .unwrap_or(false)));
}

#[test]
fn ci_unknown_tune_returns_error() {
    let err = validate_ci(
        YIJIANGNAN,
        &spectra(),
        &data(),
        "strict",
        Some("不存在的词牌"),
    )
    .unwrap_err();
    assert_eq!(err, ExtError::TuneNotFound("不存在的词牌".to_string()));
    let empty = validate_ci("，。！", &spectra(), &data(), "strict", None).unwrap_err();
    assert_eq!(empty, ExtError::EmptyInput);
}

#[test]
fn ci_accepts_polyphonic_char_when_any_reading_matches_slot() {
    // “不”在《忆江南》末句应读入声（仄），若数据包把平声读音排在前面，
    // 旧逻辑会取首读音误判出律；现在只要任一读音与槽位相符即合律。
    let mut doc: serde_json::Value = serde_json::from_str(DATAPACK).expect("fixture json");
    doc["chars"]["不"] = serde_json::json!([
        { "pinyin": "fou", "tone": "平", "rhyme": "下平十一尤", "confidence": 0.4 },
        { "pinyin": "bu", "tone": "入", "rhyme": "入声五物", "confidence": 0.4 }
    ]);
    let data = DataPack::from_json_str(&doc.to_string()).expect("datapack parses");
    let report = validate_ci(YIJIANGNAN, &spectra(), &data, "strict", None).unwrap();
    assert_eq!(report.status, "pass", "issues: {:?}", report.issues);
    let line5 = &report.lines[4];
    assert_eq!(line5.chars.as_ref().unwrap()[1].tone, "仄");
}

#[test]
fn has_ci_structure_requires_exact_line_shape() {
    let s = spectra();
    assert!(has_ci_structure(YIJIANGNAN, &s));
    assert!(!has_ci_structure("江南好，风景旧曾谙。", &s));
    assert!(!has_ci_structure(
        "白日依山尽，黄河入海流。欲穷千里目，更上一层楼。",
        &s
    ));
}

#[test]
fn duilian_passes_when_foot_and_opposition_are_correct() {
    let report = validate_duilian("两个黄鹂鸣翠柳，一行白鹭上青天。", &data(), "strict").unwrap();
    assert_eq!(report.status, "pass", "issues: {:?}", report.issues);
    assert!(report.issues.is_empty());
    let rec = report.recognized.as_ref().unwrap();
    assert_eq!(rec.genre, "duilian");
    assert_eq!(rec.form, "七言联");
    assert_eq!(report.lines.len(), 2);
}

#[test]
fn duilian_foot_inversion_fails() {
    // 上联末字“楼”为平声 → 联脚倒置。
    let report = validate_duilian("春风入小楼，夜雨打红舟。", &data(), "strict").unwrap();
    assert_eq!(report.status, "fail");
    let foot = report
        .issues
        .iter()
        .find(|i| i.rule_id == "duilian.foot")
        .expect("duilian.foot");
    assert_eq!(foot.line, Some(1));
    assert_eq!(foot.expected.as_deref(), Some("仄"));
    assert_eq!(foot.actual.as_deref(), Some("平"));
}

#[test]
fn duilian_opposition_violation_fails() {
    // 上下联第 2、4 字同为平/仄，未相对。
    let report = validate_duilian("春风吹绿柳，春风入小楼。", &data(), "strict").unwrap();
    assert_eq!(report.status, "fail");
    let opposition: Vec<_> = report
        .issues
        .iter()
        .filter(|i| i.rule_id == "duilian.opposition")
        .collect();
    assert_eq!(opposition.len(), 2);
    assert_eq!(opposition[0].line, Some(2));
    assert_eq!(opposition[0].char_index, Some(1));
}

#[test]
fn qu_skeleton_is_explicitly_unsupported() {
    let err = validate_qu("枯藤老树昏鸦", &spectra(), &data(), "strict", None).unwrap_err();
    assert_eq!(err, ExtError::UnsupportedGenre("qu".to_string()));
    assert!(err.to_string().contains("曲"));
}

#[test]
fn reverse_match_full_poem_returns_ranked_candidates() {
    let result = reverse_match(YIJIANGNAN, &spectra(), &data(), 5);
    assert_eq!(result.input_lines.len(), 5);
    assert_eq!(result.candidates.len(), 2);

    let top = &result.candidates[0];
    assert_eq!(top.tune_name, "忆江南");
    assert_eq!(top.variant_id, "ci.yijiangnan.zhengti");
    assert_eq!(top.score, 1.0);
    assert_eq!(top.matched_lines, 5);
    assert_eq!(top.total_input_lines, 5);
    assert_eq!(top.tone_matches, top.tone_total);
    assert_eq!(top.tone_total, 27);
    assert_eq!(top.rhyme_consistent, Some(true));
    assert!(top.conflicts.is_empty());

    // 变格得分低于正体，并说明残句覆盖度扣分。
    let second = &result.candidates[1];
    assert_eq!(second.variant_id, "ci.yijiangnan.youyiti_shuangdiao");
    assert!(second.score < top.score);
    assert!(second.notes.iter().any(|n| n.contains("残句")));
}

#[test]
fn reverse_match_fragment_only_counts_evidence() {
    // 残句：只有第一句“江南好”（3 字，全中），其余句位缺失不计为满足。
    let result = reverse_match("江南好", &spectra(), &data(), 5);
    let top = &result.candidates[0];
    assert_eq!(top.variant_id, "ci.yijiangnan.zhengti");
    assert_eq!(top.matched_lines, 1);
    assert_eq!(top.total_input_lines, 1);
    assert_eq!(top.tone_matches, 3);
    assert_eq!(top.tone_total, 3);
    assert_eq!(top.rhyme_consistent, None);
    // 句 1 无韵位证据：base = 0.8*1.0 + 0.2*0 = 0.8；
    // 覆盖度 = 1/5 → 因子 (0.6+0.4*0.2)=0.68 → 0.8*0.68 = 0.544。
    assert_eq!(top.score, 0.544);
    assert!(top.score < 1.0);
    assert!(top
        .notes
        .iter()
        .any(|n| n.contains("残句") && n.contains("未按满足计分")));
}

#[test]
fn reverse_match_reports_conflicts_for_wrong_shape() {
    let result = reverse_match(
        "白日依山尽，黄河入海流。欲穷千里目，更上一层楼。",
        &spectra(),
        &data(),
        5,
    );
    assert_eq!(result.candidates.len(), 2);
    let top = &result.candidates[0];
    assert!(top.score < 0.5, "score={}", top.score);
    assert!(!top.conflicts.is_empty());
    assert!(top.conflicts.iter().any(|c| c.contains("字数不符")));
}

#[test]
fn reverse_match_result_serializes_to_json() {
    let result = reverse_match("江南好", &spectra(), &data(), 5);
    let json = result.to_json();
    let parsed: ReverseMatchResult = serde_json::from_str(&json).unwrap();
    assert_eq!(parsed, result);
    assert!(json.contains("ci.yijiangnan.zhengti"));
}
