//! CX-005：通过 C ABI 走通共享核心，验证成功/失败信封、错误码与确定性。

use std::ffi::{CStr, CString};

use metre_ffi::{
    metre_ffi_abi_version, metre_ffi_last_error, metre_pack_create, metre_pack_destroy,
    metre_string_free, metre_validate, MetrePack,
};
use serde_json::Value;

const DATAPACK: &str = include_str!("../../metre-core/tests/fixtures/poetry_fixture.json");
const CI_DATAPACK: &str = include_str!("../../metre-ext/tests/fixtures/ci_datapack.json");
const CI_SPECTRUM: &str = include_str!("../../metre-ext/tests/fixtures/ci_spectrum.json");
const YIJIANGNAN: &str = "江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？";

fn cstring(text: &str) -> CString {
    CString::new(text).expect("no NUL")
}

fn last_error() -> String {
    unsafe {
        let ptr = metre_ffi_last_error();
        assert!(!ptr.is_null());
        CStr::from_ptr(ptr).to_string_lossy().to_string()
    }
}

unsafe fn call_raw(pack: *const MetrePack, request: &str) -> String {
    let req = cstring(request);
    let out = metre_validate(pack, req.as_ptr());
    assert!(!out.is_null(), "metre_validate must always return a string");
    let text = CStr::from_ptr(out).to_str().expect("utf-8").to_string();
    metre_string_free(out);
    text
}

unsafe fn call(pack: *const MetrePack, request: &str) -> Value {
    serde_json::from_str(&call_raw(pack, request)).expect("envelope is JSON")
}

#[test]
fn abi_version_is_one() {
    assert_eq!(metre_ffi_abi_version(), 1);
}

#[test]
fn validate_pass_and_pending_reports_through_c_abi() {
    unsafe {
        let pack = metre_pack_create(cstring(DATAPACK).as_ptr());
        assert!(!pack.is_null(), "pack must load: {}", last_error());

        // 成功报告
        let pass = call(
            pack,
            r#"{"text":"白日依山尽，黄河入海流。欲穷千里目，更上一层楼。","profile":"strict"}"#,
        );
        assert_eq!(pass["ok"], Value::Bool(true));
        assert_eq!(pass["abi_version"], Value::from(1));
        assert_eq!(pass["report"]["status"], "pass");
        assert_eq!(pass["report"]["recognized"]["form"], "五言绝句");
        assert_eq!(pass["report"]["dataset_version"]["id"], "poetry-core");
        assert_eq!(pass["report"]["input"]["profile"], "strict");

        // 待确认报告（多音字路径冲突）
        let pending = call(
            pack,
            r#"{"text":"孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。"}"#,
        );
        assert_eq!(pending["ok"], Value::Bool(true));
        assert_eq!(pending["report"]["status"], "pending");
        let paths = pending["report"]["reading_paths"].as_array().unwrap();
        assert!(paths.len() >= 2);
        assert_eq!(paths[0]["status"], "valid");
        assert_eq!(paths[1]["status"], "invalid");

        // 失败报告
        let fail = call(
            pack,
            r#"{"text":"春风入画楼，夜雨打红舟。欲问归期事，夜光映晚秋。"}"#,
        );
        assert_eq!(fail["ok"], Value::Bool(true));
        assert_eq!(fail["report"]["status"], "fail");
        assert_eq!(fail["report"]["issues"][0]["rule_id"], "shi.guping");

        metre_pack_destroy(pack);
    }
}

#[test]
fn error_envelopes_map_to_stable_codes() {
    unsafe {
        let pack = metre_pack_create(cstring(DATAPACK).as_ptr());
        assert!(!pack.is_null());

        // 空指针句柄
        let r = call(std::ptr::null(), r#"{"text":"白日依山尽"}"#);
        assert_eq!(r["ok"], Value::Bool(false));
        assert_eq!(r["abi_version"], Value::from(1));
        assert_eq!(r["error"]["code"], "NULL_POINTER");
        assert_eq!(r["error"]["retryable"], Value::Bool(false));
        assert_eq!(r["error"]["details"]["argument"], "pack");

        // 非法 JSON
        let r = call(pack, "{not json");
        assert_eq!(r["error"]["code"], "INVALID_REQUEST_JSON");
        assert_eq!(r["error"]["retryable"], Value::Bool(false));

        // 缺少 text
        let r = call(pack, "{}");
        assert_eq!(r["error"]["code"], "MISSING_FIELD");
        assert_eq!(r["error"]["details"]["field"], "text");

        // 空白 text
        let r = call(pack, r#"{"text":"   "}"#);
        assert_eq!(r["error"]["code"], "MISSING_FIELD");

        // 非法 profile
        let r = call(pack, r#"{"text":"白日依山尽","profile":"weird"}"#);
        assert_eq!(r["error"]["code"], "INVALID_ARGUMENT");
        assert_eq!(r["error"]["details"]["field"], "profile");

        // 非法 genre
        let r = call(pack, r#"{"text":"白日依山尽","genre":"unknown"}"#);
        assert_eq!(r["error"]["code"], "INVALID_ARGUMENT");
        assert_eq!(r["error"]["details"]["field"], "genre");

        // 非法 script
        let r = call(pack, r#"{"text":"白日依山尽","script":"latin"}"#);
        assert_eq!(r["error"]["code"], "INVALID_ARGUMENT");
        assert_eq!(r["error"]["details"]["field"], "script");

        metre_pack_destroy(pack);
    }
}

#[test]
fn invalid_datapack_returns_null_and_reports_last_error() {
    unsafe {
        let bad = metre_pack_create(cstring("{not valid json").as_ptr());
        assert!(bad.is_null());
        let msg = last_error();
        assert!(msg.starts_with("INVALID_DATAPACK"), "last_error: {}", msg);

        let null_pack = metre_pack_create(std::ptr::null());
        assert!(null_pack.is_null());
        assert!(last_error().starts_with("INVALID_DATAPACK"));

        // 缺少 dataset_version 的数据包也必须被拒绝。
        let no_version = r#"{"rhyme_system":{"id":"x"},"chars":{}}"#;
        let p = metre_pack_create(cstring(no_version).as_ptr());
        assert!(p.is_null());
        assert!(last_error().starts_with("INVALID_DATAPACK"));
    }
}

#[test]
fn output_is_deterministic_through_ffi() {
    unsafe {
        let pack = metre_pack_create(cstring(DATAPACK).as_ptr());
        assert!(!pack.is_null());
        let req = r#"{"text":"孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。"}"#;
        let a = call_raw(pack, req);
        let b = call_raw(pack, req);
        assert_eq!(a, b);
        metre_pack_destroy(pack);
    }
}

#[test]
fn null_pointers_are_safe_to_free_or_validate() {
    unsafe {
        // 释放空指针是安全的空操作。
        metre_pack_destroy(std::ptr::null_mut());
        metre_string_free(std::ptr::null_mut());

        let pack = metre_pack_create(cstring(DATAPACK).as_ptr());
        let r = call(pack, "");
        // 空字符串不是合法 JSON，应返回 INVALID_REQUEST_JSON 而不是崩溃。
        assert_eq!(r["error"]["code"], "INVALID_REQUEST_JSON");
        metre_pack_destroy(pack);
    }
}

fn build_pack(datapack: &str, spectrum: Option<&str>, rhyme_groups: Option<Value>) -> CString {
    let mut doc: Value = serde_json::from_str(datapack).expect("datapack json");
    if let Some(spectrum) = spectrum {
        doc["spectrum"] = serde_json::from_str(spectrum).expect("spectrum json");
    }
    if let Some(groups) = rhyme_groups {
        doc["rhyme_groups"] = groups;
    }
    cstring(&doc.to_string())
}

#[test]
fn auto_recognizes_and_validates_yijiangnan_zhengti_and_shuangdiao() {
    unsafe {
        let body = build_pack(CI_DATAPACK, Some(CI_SPECTRUM), None);
        let pack = metre_pack_create(body.as_ptr());
        assert!(!pack.is_null(), "pack must load: {}", last_error());

        let zheng = call(
            pack,
            &serde_json::json!({
                "text": YIJIANGNAN,
                "genre": "auto",
                "profile": "strict"
            })
            .to_string(),
        );
        assert_eq!(zheng["ok"], Value::Bool(true));
        assert_eq!(zheng["report"]["status"], "pass", "report={}", zheng);
        assert_eq!(zheng["report"]["recognized"]["genre"], "ci");
        assert!(zheng["report"]["recognized"]["form"]
            .as_str()
            .unwrap()
            .contains("忆江南"));
        assert_eq!(
            zheng["report"]["recognized"]["variant_id"],
            "ci.yijiangnan.zhengti"
        );
        assert_eq!(zheng["report"]["input"]["genre"], "auto");
        assert_eq!(zheng["report"]["lines"].as_array().unwrap().len(), 5);
        assert_eq!(zheng["report"]["lines"][1]["rhyme"], "下平十三覃");

        let doubled = format!("{YIJIANGNAN}{YIJIANGNAN}");
        let shuang = call(
            pack,
            &serde_json::json!({ "text": doubled, "genre": "auto" }).to_string(),
        );
        assert_eq!(shuang["report"]["status"], "pass", "report={}", shuang);
        assert_eq!(shuang["report"]["recognized"]["genre"], "ci");
        assert_eq!(
            shuang["report"]["recognized"]["variant_id"],
            "ci.yijiangnan.youyiti_shuangdiao"
        );
        assert_eq!(shuang["report"]["lines"].as_array().unwrap().len(), 10);

        metre_pack_destroy(pack);
    }
}

#[test]
fn ignores_title_tune_and_author_prefixes_and_validates_body_only() {
    unsafe {
        let pack = metre_pack_create(cstring(DATAPACK).as_ptr());
        assert!(!pack.is_null(), "pack must load: {}", last_error());
        let shi = call(
            pack,
            &serde_json::json!({
                "text": "登鹳雀楼\n作者：王之涣\n白日依山尽，黄河入海流。欲穷千里目，更上一层楼。",
                "genre": "shi",
                "profile": "strict"
            })
            .to_string(),
        );
        assert_eq!(shi["ok"], Value::Bool(true));
        assert_eq!(shi["report"]["status"], "pass", "report={}", shi);
        assert_eq!(shi["report"]["recognized"]["form"], "五言绝句");
        assert_eq!(shi["report"]["lines"].as_array().unwrap().len(), 4);
        assert!(
            !shi["report"]["input"]["text"]
                .as_str()
                .unwrap()
                .contains("登鹳雀楼"),
            "title should be stripped: {}",
            shi["report"]["input"]["text"]
        );
        metre_pack_destroy(pack);

        let body = build_pack(CI_DATAPACK, Some(CI_SPECTRUM), None);
        let pack = metre_pack_create(body.as_ptr());
        assert!(!pack.is_null(), "pack must load: {}", last_error());
        let ci = call(
            pack,
            &serde_json::json!({
                "text": "词牌：忆江南\n作者：白居易\n江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？",
                "genre": "ci",
                "profile": "strict"
            })
            .to_string(),
        );
        assert_eq!(ci["ok"], Value::Bool(true));
        assert_eq!(ci["report"]["status"], "pass", "report={}", ci);
        assert_eq!(ci["report"]["recognized"]["genre"], "ci");
        assert!(ci["report"]["recognized"]["form"]
            .as_str()
            .unwrap()
            .contains("忆江南"));
        assert_eq!(ci["report"]["lines"].as_array().unwrap().len(), 5);
        assert!(
            !ci["report"]["input"]["text"]
                .as_str()
                .unwrap()
                .starts_with("词牌"),
            "prefix should be stripped: {}",
            ci["report"]["input"]["text"]
        );
        metre_pack_destroy(pack);
    }
}

#[test]
fn ci_rhyme_mismatch_fails_with_ci_genre_through_ffi() {
    unsafe {
        let body = build_pack(CI_DATAPACK, Some(CI_SPECTRUM), None);
        let pack = metre_pack_create(body.as_ptr());
        assert!(!pack.is_null(), "pack must load: {}", last_error());

        let report = call(
            pack,
            &serde_json::json!({
                "text": "江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江东？",
                "genre": "auto"
            })
            .to_string(),
        );
        assert_eq!(report["report"]["status"], "fail", "report={}", report);
        assert_eq!(report["report"]["recognized"]["genre"], "ci");
        assert!(report["report"]["issues"]
            .as_array()
            .unwrap()
            .iter()
            .any(|issue| issue["rule_id"] == "ci.rhyme"));

        metre_pack_destroy(pack);
    }
}

#[test]
fn shi_keeps_priority_when_spectrum_is_present() {
    unsafe {
        let body = build_pack(DATAPACK, Some(CI_SPECTRUM), None);
        let pack = metre_pack_create(body.as_ptr());
        assert!(!pack.is_null(), "pack must load: {}", last_error());

        let report = call(
            pack,
            r#"{"text":"白日依山尽，黄河入海流。欲穷千里目，更上一层楼。","genre":"auto"}"#,
        );
        assert_eq!(report["report"]["status"], "pass", "report={}", report);
        assert_eq!(report["report"]["recognized"]["genre"], "shi");
        assert_eq!(report["report"]["recognized"]["form"], "五言绝句");

        metre_pack_destroy(pack);
    }
}

#[test]
fn auto_ci_uses_rhyme_groups_when_pack_chars_are_limited() {
    unsafe {
        // 使用只覆盖近体诗夹具字音的数据包，再通过 rhyme_groups 补足词中字音。
        // 其中“胜”在近体诗夹具里只有平声，韵表补入仄声读音后应可正常合律。
        let groups = serde_json::json!([
            { "name": "下平声·十三覃", "tone": "平", "chars": "南谙蓝" },
            { "name": "上平声·一东", "tone": "平", "chars": "风红" },
            { "name": "上平声·三江", "tone": "平", "chars": "江" },
            { "name": "上平声·十灰", "tone": "平", "chars": "来能" },
            { "name": "上平声·十一真", "tone": "平", "chars": "春" },
            { "name": "下平声·六麻", "tone": "平", "chars": "花" },
            { "name": "下平声·十蒸", "tone": "平", "chars": "曾" },
            { "name": "上平声·六鱼", "tone": "平", "chars": "如" },
            { "name": "上声·十九皓", "tone": "仄", "chars": "好" },
            { "name": "上声·二十三梗", "tone": "仄", "chars": "景" },
            { "name": "去声·二十六宥", "tone": "仄", "chars": "旧" },
            { "name": "入声·四质", "tone": "入", "chars": "日出" },
            { "name": "去声·二十五径", "tone": "仄", "chars": "胜" },
            { "name": "上声·二十哿", "tone": "仄", "chars": "火" },
            { "name": "上声·四纸", "tone": "仄", "chars": "水" },
            { "name": "入声·二沃", "tone": "入", "chars": "绿" },
            { "name": "入声·五物", "tone": "入", "chars": "不" },
            { "name": "入声·十三职", "tone": "入", "chars": "忆" }
        ]);
        let body = build_pack(DATAPACK, Some(CI_SPECTRUM), Some(groups));
        let pack = metre_pack_create(body.as_ptr());
        assert!(!pack.is_null(), "pack must load: {}", last_error());

        let report = call(
            pack,
            &serde_json::json!({ "text": YIJIANGNAN, "genre": "auto" }).to_string(),
        );
        assert_eq!(report["report"]["status"], "pass", "report={}", report);
        assert_eq!(report["report"]["recognized"]["genre"], "ci");
        assert_eq!(
            report["report"]["recognized"]["variant_id"],
            "ci.yijiangnan.zhengti"
        );

        metre_pack_destroy(pack);
    }
}

#[test]
fn ci_genre_without_spectrum_fails_closed() {
    unsafe {
        let body = cstring(DATAPACK);
        let pack = metre_pack_create(body.as_ptr());
        assert!(!pack.is_null());

        let explicit = call(
            pack,
            &serde_json::json!({ "text": YIJIANGNAN, "genre": "ci" }).to_string(),
        );
        assert_eq!(explicit["ok"], Value::Bool(false));
        assert_eq!(explicit["error"]["code"], "SPECTRUM_UNAVAILABLE");

        // 没有词谱时 auto 保持旧行为：不把词误判为近体诗，也不冒充已识别词牌。
        let auto = call(
            pack,
            &serde_json::json!({ "text": YIJIANGNAN, "genre": "auto" }).to_string(),
        );
        assert_eq!(auto["ok"], Value::Bool(true));
        assert!(auto["report"]["recognized"].is_null());
        assert_eq!(auto["report"]["status"], "fail");

        metre_pack_destroy(pack);
    }
}
