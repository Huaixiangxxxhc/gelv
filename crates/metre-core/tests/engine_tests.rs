//! CX-003 固定夹具测试：五/七言绝句与律诗、失败定位、多音字待确认与可复现性。

use metre_core::{validate, DataPack, ValidateRequest, ValidationReport};

const DATAPACK: &str = include_str!("fixtures/poetry_fixture.json");

fn pack() -> DataPack {
    DataPack::from_json_str(DATAPACK).expect("fixture datapack parses")
}

fn run(text: &str) -> ValidationReport {
    validate(&ValidateRequest::new(text), &pack())
}

fn rule_ids(report: &ValidationReport) -> Vec<&str> {
    report.issues.iter().map(|i| i.rule_id.as_str()).collect()
}

#[test]
fn datapack_fixture_loads() {
    let p = pack();
    assert_eq!(p.rhyme_system.id, "ping_shui_106");
    assert_eq!(p.dataset_version.id, "poetry-core");
    assert_eq!(p.readings("看").len(), 2);
    assert_eq!(p.readings("白").len(), 1);
}

#[test]
fn wuyan_jueju_zeqi_buruyun_passes() {
    // 王之涣《登鹳雀楼》：仄仄平平仄 / 平平仄仄平 / 平平平仄仄 / 仄仄仄平平
    let r = run("白日依山尽，黄河入海流。欲穷千里目，更上一层楼。");
    assert_eq!(r.status, "pass", "issues: {:?}", r.issues);
    assert_eq!(r.lines.len(), 4);
    assert!(r.issues.is_empty());
    let rec = r.recognized.as_ref().expect("recognized");
    assert_eq!(rec.form, "五言绝句");
    assert_eq!(
        rec.variant_id.as_deref(),
        Some("shi.wuyan.jueju.zeqi_buruyun")
    );
    assert_eq!(rec.standard.as_deref(), Some("ping_shui_106"));
    assert_eq!(r.lines[1].rhyme.as_deref(), Some("下平十一尤"));
    assert_eq!(r.lines[3].rhyme.as_deref(), Some("下平十一尤"));
    assert_eq!(r.dataset_version.version, "fixture-2026-12-30");
}

#[test]
fn qiyan_jueju_pingqi_ruyun_passes() {
    // 李白《早发白帝城》：平起首句入韵，押上平十五删。
    let r = run("朝辞白帝彩云间，千里江陵一日还。两岸猿声啼不住，轻舟已过万重山。");
    assert_eq!(r.status, "pass", "issues: {:?}", r.issues);
    let rec = r.recognized.as_ref().expect("recognized");
    assert_eq!(rec.form, "七言绝句");
    assert_eq!(
        rec.variant_id.as_deref(),
        Some("shi.qiyan.jueju.pingqi_ruyun")
    );
    assert_eq!(r.lines[0].rhyme.as_deref(), Some("上平十五删"));
    assert_eq!(r.lines[1].rhyme.as_deref(), Some("上平十五删"));
    assert_eq!(r.lines[3].rhyme.as_deref(), Some("上平十五删"));
    // 多音字“朝”保留两条候选读音（zhāo / cháo），但平仄与韵部一致，结论仍为合律。
    let zhao = &r.lines[0].chars.as_ref().unwrap()[0];
    assert_eq!(zhao.ch, "朝");
    assert_eq!(zhao.candidates.as_ref().unwrap().len(), 2);
    assert_eq!(zhao.ok, Some(true));
}

#[test]
fn wuyan_lvshi_zeqi_buruyun_passes() {
    // 杜甫《春望》：五言律诗，仄起首句不入韵，押下平十二侵。
    let r = run("国破山河在，城春草木深。感时花溅泪，恨别鸟惊心。烽火连三月，家书抵万金。白头搔更短，浑欲不胜簪。");
    assert_eq!(r.status, "pass", "issues: {:?}", r.issues);
    assert_eq!(r.lines.len(), 8);
    let rec = r.recognized.as_ref().expect("recognized");
    assert_eq!(rec.form, "五言律诗");
    assert_eq!(
        rec.variant_id.as_deref(),
        Some("shi.wuyan.lvshi.zeqi_buruyun")
    );
    assert_eq!(r.lines[1].rhyme.as_deref(), Some("下平十二侵"));
    assert_eq!(r.lines[7].rhyme.as_deref(), Some("下平十二侵"));
}

#[test]
fn qiyan_lvshi_pingqi_buruyun_passes() {
    // 杜甫《客至》：七言律诗，平起首句不入韵，押上平十灰。
    let r = run("舍南舍北皆春水，但见群鸥日日来。花径不曾缘客扫，蓬门今始为君开。盘飧市远无兼味，樽酒家贫只旧醅。肯与邻翁相对饮，隔篱呼取尽余杯。");
    assert_eq!(r.status, "pass", "issues: {:?}", r.issues);
    assert_eq!(r.lines.len(), 8);
    let rec = r.recognized.as_ref().expect("recognized");
    assert_eq!(rec.form, "七言律诗");
    assert_eq!(
        rec.variant_id.as_deref(),
        Some("shi.qiyan.lvshi.pingqi_buruyun")
    );
    assert_eq!(r.lines[1].rhyme.as_deref(), Some("上平十灰"));
    assert_eq!(r.lines[7].rhyme.as_deref(), Some("上平十灰"));
}

#[test]
fn fail_reports_sanpingwei_rhyme_opposition_and_tone() {
    // 自拟反例：第三句平仄不合，第四句三平尾、出韵、失对。
    let r = run("春风入小楼，夜雨打红舟。举目望明月，夜雨连江清。");
    assert_eq!(r.status, "fail");
    let ids = rule_ids(&r);
    assert!(ids.contains(&"shi.sanpingwei"), "ids: {:?}", ids);
    assert!(ids.contains(&"shi.rhyme"), "ids: {:?}", ids);
    assert!(ids.contains(&"shi.opposition"), "ids: {:?}", ids);
    assert!(ids.contains(&"shi.fixed_tone"), "ids: {:?}", ids);

    let sanping = r
        .issues
        .iter()
        .find(|i| i.rule_id == "shi.sanpingwei")
        .unwrap();
    assert_eq!(sanping.line, Some(4));
    assert_eq!(sanping.severity, "error");

    let rhyme = r.issues.iter().find(|i| i.rule_id == "shi.rhyme").unwrap();
    assert_eq!(rhyme.line, Some(4));
    assert_eq!(rhyme.char_index, Some(4));
    assert_eq!(rhyme.expected.as_deref(), Some("下平十一尤"));
    assert_eq!(rhyme.actual.as_deref(), Some("下平八庚"));

    let fixed = r
        .issues
        .iter()
        .find(|i| i.rule_id == "shi.fixed_tone" && i.line == Some(3))
        .unwrap();
    assert_eq!(fixed.char_index, Some(2));

    // 每个问题都可以定位到句、字范围之内。
    for issue in &r.issues {
        if let Some(line) = issue.line {
            let idx = (line - 1) as usize;
            assert!(idx < r.lines.len(), "line out of range: {}", line);
            if let Some(char_index) = issue.char_index {
                let len = r.lines[idx].tones.len();
                assert!((char_index as usize) < len, "char_index out of range");
            }
        }
    }
}

#[test]
fn fail_reports_guping() {
    // 自拟反例：第四句“夜光映晚秋”= 仄平仄仄平，犯孤平。
    let r = run("春风入画楼，夜雨打红舟。欲问归期事，夜光映晚秋。");
    assert_eq!(r.status, "fail");
    let gp = r
        .issues
        .iter()
        .find(|i| i.rule_id == "shi.guping")
        .expect("guping issue");
    assert_eq!(gp.line, Some(4));
    assert_eq!(gp.char_index, Some(0));
    assert_eq!(gp.expected.as_deref(), Some("平"));
    assert_eq!(gp.actual.as_deref(), Some("仄"));
    assert_eq!(r.issues.len(), 1, "issues: {:?}", r.issues);
}

#[test]
fn pending_on_conflicting_duoyin_paths() {
    // 自拟夹具：第四句末字“看”读 kān（平，寒韵）合律；读 kàn（仄，翰韵）出律。
    let r = run("孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。");
    assert_eq!(r.status, "pending", "issues: {:?}", r.issues);
    assert!(r.reading_paths.len() >= 2);
    assert_eq!(r.reading_paths[0].status, "valid");
    assert_eq!(r.reading_paths[1].status, "invalid");
    assert_eq!(r.reading_paths[0].score, 1.0);
    assert!(r.reading_paths[1].score < 1.0);

    let duoyin = r
        .issues
        .iter()
        .find(|i| i.rule_id == "shi.duoyin")
        .expect("duoyin issue");
    assert_eq!(duoyin.severity, "warning");
    assert_eq!(duoyin.status.as_deref(), Some("pending"));
    assert_eq!(duoyin.line, Some(4));
    assert_eq!(duoyin.char_index, Some(4));

    // 歧义字用 “?” 标出，并带两条候选读音。
    let last_line = &r.lines[3];
    assert_eq!(last_line.tones[4], "?");
    let kan = &last_line.chars.as_ref().unwrap()[4];
    assert_eq!(kan.ch, "看");
    assert_eq!(kan.tone, "?");
    assert_eq!(kan.candidates.as_ref().unwrap().len(), 2);
    assert_eq!(kan.pinyin.as_deref(), Some("kān / kàn"));
}

#[test]
fn unrecognized_form_reports_form_issue() {
    let r = run("白日依山尽");
    assert_eq!(r.status, "fail");
    assert!(r.recognized.is_none());
    assert_eq!(r.issues.len(), 1);
    assert_eq!(r.issues[0].rule_id, "shi.form");
    assert_eq!(r.issues[0].severity, "error");
}

#[test]
fn output_is_deterministic() {
    let text = "白日依山尽，黄河入海流。欲穷千里目，更上一层楼。";
    let a = serde_json::to_string(&run(text)).unwrap();
    let b = serde_json::to_string(&run(text)).unwrap();
    assert_eq!(a, b);

    let pending = "孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。";
    let c = serde_json::to_string(&run(pending)).unwrap();
    let d = serde_json::to_string(&run(pending)).unwrap();
    assert_eq!(c, d);
}

#[test]
fn profile_is_echoed_and_loose_relaxes_flexible_positions() {
    let mut req = ValidateRequest::new("国破山河在，城春草木深。感时花溅泪，恨别鸟惊心。");
    req.profile = Some("loose".to_string());
    let r = validate(&req, &pack());
    assert_eq!(r.profile, "loose");
    assert_eq!(r.input.profile.as_deref(), Some("loose"));
    assert_eq!(r.status, "pass");
}

#[test]
fn missing_char_produces_unknown_char_issue() {
    // “龘”不在夹具字音表中。
    let r = run("龘日依山尽，黄河入海流。欲穷千里目，更上一层楼。");
    assert_eq!(r.status, "fail");
    assert!(r.issues.iter().any(|i| i.rule_id == "shi.unknown_char"));
}
