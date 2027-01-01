//! CX-007 固定一致性测试集：在核心层直接运行 `tests/consistency/cases.json`，
//! 断言与期望结论一致（与 `scripts/check-consistency.mjs` 的快照/客户端层比对互补）。

use metre_core::{validate, DataPack, ValidateRequest};
use serde::Deserialize;

const DATAPACK: &str = include_str!("fixtures/poetry_fixture.json");
const CASES: &str = include_str!("../../../tests/consistency/cases.json");

#[derive(Debug, Deserialize)]
struct CasesDoc {
    cases: Vec<Case>,
}

#[derive(Debug, Deserialize)]
struct Case {
    id: String,
    text: String,
    profile: String,
    expected: Expected,
}

#[derive(Debug, Deserialize)]
struct Expected {
    status: String,
    variant_id: String,
    form: String,
    lines: usize,
    issues: Vec<ExpectedIssue>,
    reading_paths: Vec<ExpectedPath>,
    sources: Vec<String>,
}

#[derive(Debug, Deserialize, PartialEq)]
struct ExpectedIssue {
    rule_id: String,
    line: Option<u32>,
    char_index: Option<u32>,
}

#[derive(Debug, Deserialize)]
struct ExpectedPath {
    status: String,
    score: f64,
}

#[test]
fn fixed_consistency_cases_match_core_engine() {
    let doc: CasesDoc = serde_json::from_str(CASES).expect("cases.json parses");
    assert!(doc.cases.len() >= 7, "固定测试集至少包含 7 条用例");
    let pack = DataPack::from_json_str(DATAPACK).expect("fixture datapack parses");

    for case in &doc.cases {
        let mut req = ValidateRequest::new(case.text.clone());
        req.profile = Some(case.profile.clone());
        let report = validate(&req, &pack);
        let exp = &case.expected;

        assert_eq!(report.status, exp.status, "[{}] status", case.id);
        let rec = report
            .recognized
            .as_ref()
            .unwrap_or_else(|| panic!("[{}] recognized", case.id));
        assert_eq!(
            rec.variant_id.as_deref(),
            Some(exp.variant_id.as_str()),
            "[{}] variant_id",
            case.id
        );
        assert_eq!(rec.form, exp.form, "[{}] form", case.id);
        assert_eq!(report.lines.len(), exp.lines, "[{}] lines", case.id);

        let actual_issues: Vec<ExpectedIssue> = report
            .issues
            .iter()
            .map(|i| ExpectedIssue {
                rule_id: i.rule_id.clone(),
                line: i.line,
                char_index: i.char_index,
            })
            .collect();
        assert_eq!(actual_issues, exp.issues, "[{}] issues", case.id);

        assert_eq!(
            report.reading_paths.len(),
            exp.reading_paths.len(),
            "[{}] paths",
            case.id
        );
        for (i, (actual, expected)) in report
            .reading_paths
            .iter()
            .zip(exp.reading_paths.iter())
            .enumerate()
        {
            assert_eq!(
                actual.status, expected.status,
                "[{}] path[{}].status",
                case.id, i
            );
            assert!(
                (actual.score - expected.score).abs() < 1e-9,
                "[{}] path[{}].score: {} != {}",
                case.id,
                i,
                actual.score,
                expected.score
            );
        }

        let actual_sources: Vec<String> =
            report.sources.iter().map(|s| s.source_id.clone()).collect();
        assert_eq!(actual_sources, exp.sources, "[{}] sources", case.id);

        // 相同输入再跑一次必须逐字节一致。
        let a = serde_json::to_string(&report).unwrap();
        let b = serde_json::to_string(&validate(&req, &pack)).unwrap();
        assert_eq!(a, b, "[{}] deterministic", case.id);
    }
}
