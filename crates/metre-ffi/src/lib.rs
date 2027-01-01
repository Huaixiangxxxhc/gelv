//! # metre-ffi
//!
//! 共享核心的 C ABI（CX-005）。设计要点：
//!
//! - 句柄式数据包：`metre_pack_create` 一次性解析数据包 JSON，返回不透明句柄 `MetrePack`；
//!   句柄只读、可跨线程共享（`Send + Sync`），用 `metre_pack_destroy` 释放。
//! - 校验调用：`metre_validate(pack, request_json)` 返回 JSON 信封（`ffi-response` 契约）：
//!   - 成功：`{ "ok": true, "abi_version": 1, "report": <validation-report> }`
//!   - 失败：`{ "ok": false, "abi_version": 1, "error": { "code", "message", "retryable", "details"? } }`
//! - 内存所有权：所有返回的字符串由调用方用 `metre_string_free` 释放；返回的句柄由
//!   `metre_pack_destroy` 释放。`metre_ffi_last_error` 返回线程局部缓冲，不需要释放。
//! - 所有函数都不会 panic 越过 FFI 边界：内部错误一律映射为错误信封或空指针 + last_error。
//! - 数据包 JSON 可在近体诗字段之外携带可选的 `spectrum`（词谱）与
//!   `rhyme_groups`（紧凑韵表分组）；`genre=auto` 对非近体诗句式的输入使用词谱
//!   识别与校验，`genre=ci` 强制词校验，请求可另带可选的 `tune` 指定词牌。

use std::cell::RefCell;
use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr;

use data_format::{SpectrumBook, Tune};
use metre_core::{validate, DataPack, Reading, ReadingSpec, ValidateRequest};
use metre_ext::{has_ci_structure, validate_ci, ExtError};
use serde::Deserialize;
use serde_json::{json, Value};

/// 当前 C ABI 版本；不兼容变更必须递增。
pub const ABI_VERSION: u32 = 1;

/// 不透明数据包句柄（内部持有已解析的 `DataPack`，只读）。
pub struct MetrePack {
    pack: DataPack,
    /// 可选词谱。数据包 JSON 顶层出现 `spectrum` 字段时加载，供 `genre=ci/auto`
    /// 识别与校验词；旧数据包不含该字段时仍按近体诗校验。
    spectrum: Option<SpectrumBook>,
}

#[derive(Debug, Deserialize)]
struct FfiValidateRequest {
    #[serde(default)]
    text: Option<String>,
    #[serde(default)]
    genre: Option<String>,
    #[serde(default)]
    profile: Option<String>,
    #[serde(default)]
    rhyme_system: Option<String>,
    #[serde(default)]
    script: Option<String>,
    #[serde(default)]
    include_explain: Option<bool>,
    #[serde(default)]
    tune: Option<String>,
}

/// 紧凑韵表分组：`{ name, tone, chars }`，由客户端内置韵表适配而来。
#[derive(Debug, Deserialize)]
struct RhymeGroupInput {
    #[serde(default)]
    name: String,
    #[serde(default)]
    tone: String,
    #[serde(default)]
    system: Option<String>,
    #[serde(default)]
    chars: RhymeCharsInput,
}

#[derive(Debug, Deserialize)]
#[serde(untagged)]
enum RhymeCharsInput {
    Text(String),
    List(Vec<String>),
}

impl Default for RhymeCharsInput {
    fn default() -> Self {
        RhymeCharsInput::Text(String::new())
    }
}

fn normalize_group_tone(tone: &str) -> Option<&'static str> {
    let trimmed = tone.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.contains('平') {
        Some("平")
    } else if trimmed.contains('入') {
        Some("入")
    } else {
        Some("仄")
    }
}

/// 统一韵部显示名：内置词谱/韵表使用“上平声·十灰”“下平声·一先”等名称，
/// 近体诗字音夹具使用“上平十灰”“下平一先”等紧凑名称；合并读音前统一格式，
/// 避免同一韵部因名称写法不同被误判为不押韵。
fn normalize_rhyme_label(name: &str) -> String {
    name.trim()
        .replace('·', "")
        .replace("上平声", "上平")
        .replace("下平声", "下平")
}

/// 把内置韵表的字音/韵部合并进字音表。
///
/// 已存在于近体诗夹具中的字，其追加读音置信度为 `0.4`（低于近体诗引擎的
/// `MIN_CONFIDENCE = 0.5`），不会改变既有严格度与多音字路径结果；夹具未收录
/// 的新字使用 `0.7`，让韵表 106 部覆盖的通用诗词字符能够正常参与近体诗校验。
/// 词校验读取全部读音，可借助韵表覆盖“胜/看/不”等不同语境下声调不同的字。
fn merge_rhyme_groups(pack: &mut DataPack, groups: Vec<RhymeGroupInput>) {
    let default_source = pack.rhyme_system.id.clone();
    let mut extra: HashMap<String, Vec<Reading>> = HashMap::new();
    for group in groups {
        let Some(tone) = normalize_group_tone(&group.tone) else {
            continue;
        };
        let name = normalize_rhyme_label(&group.name);
        if name.is_empty() {
            continue;
        }
        let group_source = group
            .system
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .map(str::to_string)
            .unwrap_or_else(|| default_source.clone());
        let chars = match group.chars {
            RhymeCharsInput::Text(text) => text,
            RhymeCharsInput::List(items) => items.concat(),
        };
        for ch in chars.chars() {
            let key = ch.to_string();
            let entry = extra.entry(key).or_default();
            if entry.iter().any(|reading| {
                reading.tone == tone && reading.rhyme.as_deref() == Some(name.as_str())
            }) {
                continue;
            }
            entry.push(Reading {
                pinyin: String::new(),
                tone: tone.to_string(),
                rhyme: Some(name.clone()),
                confidence: None,
                source_id: Some(group_source.clone()),
            });
        }
    }
    for (key, new_reads) in extra {
        let existing: Vec<Reading> = pack
            .chars
            .get(&key)
            .map(|spec| spec.as_slice().into_iter().cloned().collect())
            .unwrap_or_default();
        let is_new_char = existing.is_empty();
        let mut reads = existing;
        for mut reading in new_reads {
            reading.confidence = Some(if is_new_char { 0.7 } else { 0.4 });
            if reads
                .iter()
                .any(|existing| existing.tone == reading.tone && existing.rhyme == reading.rhyme)
            {
                continue;
            }
            reads.push(reading);
        }
        if reads.len() > 1 {
            pack.chars.insert(key, ReadingSpec::Many(reads));
        } else if let Some(reading) = reads.pop() {
            pack.chars.insert(key, ReadingSpec::One(reading));
        }
    }
}

fn parse_pack(text: &str) -> Result<MetrePack, String> {
    let mut raw: Value =
        serde_json::from_str(text).map_err(|error| format!("JSON 解析失败：{}", error))?;
    if !raw.is_object() {
        return Err("顶层必须是 JSON 对象".to_string());
    }
    let spectrum = match raw.get_mut("spectrum").map(Value::take) {
        None | Some(Value::Null) => None,
        Some(value) => Some(
            serde_json::from_value::<SpectrumBook>(value)
                .map_err(|error| format!("spectrum 无效：{}", error))?,
        ),
    };
    let rhyme_groups = match raw.get_mut("rhyme_groups").map(Value::take) {
        None | Some(Value::Null) => Vec::new(),
        Some(value) => serde_json::from_value::<Vec<RhymeGroupInput>>(value)
            .map_err(|error| format!("rhyme_groups 无效：{}", error))?,
    };
    let mut pack: DataPack =
        serde_json::from_value(raw).map_err(|error| format!("数据包字段无效：{}", error))?;
    if pack.dataset_version.id.trim().is_empty() || pack.dataset_version.version.trim().is_empty() {
        return Err("缺少 dataset_version.id 或 dataset_version.version".to_string());
    }
    merge_rhyme_groups(&mut pack, rhyme_groups);
    Ok(MetrePack { pack, spectrum })
}

thread_local! {
    static LAST_ERROR: RefCell<CString> = RefCell::new(CString::new("").expect("empty CString"));
}

fn set_last_error(message: &str) {
    let cleaned = message.replace('\0', " ");
    LAST_ERROR.with(|cell| {
        *cell.borrow_mut() =
            CString::new(cleaned).unwrap_or_else(|_| CString::new("ffi error").expect("static"));
    });
}

fn error_envelope(code: &str, message: String, retryable: bool, details: Option<Value>) -> String {
    let mut err = serde_json::Map::new();
    err.insert("code".to_string(), json!(code));
    err.insert("message".to_string(), json!(message));
    err.insert("retryable".to_string(), json!(retryable));
    if let Some(details) = details {
        err.insert("details".to_string(), details);
    }
    json!({
        "ok": false,
        "abi_version": ABI_VERSION,
        "error": Value::Object(err),
    })
    .to_string()
}

fn into_c_string_ptr(text: String) -> *mut c_char {
    match CString::new(text) {
        Ok(c) => c.into_raw(),
        Err(_) => CString::new(error_envelope(
            "INTERNAL",
            "响应包含 NUL 字节".to_string(),
            true,
            None,
        ))
        .expect("static json")
        .into_raw(),
    }
}

/// 返回 ABI 版本号（当前为 1）。
#[no_mangle]
pub extern "C" fn metre_ffi_abi_version() -> u32 {
    ABI_VERSION
}

/// 返回当前线程最近一次错误信息；无错误时返回空字符串。指针在下次错误写入前有效，不需释放。
#[no_mangle]
pub extern "C" fn metre_ffi_last_error() -> *const c_char {
    LAST_ERROR.with(|cell| cell.borrow().as_ptr())
}

/// 由数据包 JSON 创建句柄。失败返回空指针，错误信息见 `metre_ffi_last_error`。
///
/// # Safety
///
/// `datapack_json` 必须是有效的以 NUL 结尾的 C 字符串（或空指针）；
/// 返回的句柄必须且只能由 `metre_pack_destroy` 释放一次。
#[no_mangle]
pub unsafe extern "C" fn metre_pack_create(datapack_json: *const c_char) -> *mut MetrePack {
    if datapack_json.is_null() {
        set_last_error("INVALID_DATAPACK: datapack_json 为空指针");
        return ptr::null_mut();
    }
    let text = match CStr::from_ptr(datapack_json).to_str() {
        Ok(text) => text,
        Err(error) => {
            set_last_error(&format!("INVALID_DATAPACK: 非 UTF-8 字符串：{}", error));
            return ptr::null_mut();
        }
    };
    match parse_pack(text) {
        Ok(pack) => {
            set_last_error("");
            Box::into_raw(Box::new(pack))
        }
        Err(error) => {
            set_last_error(&format!("INVALID_DATAPACK: {}", error));
            ptr::null_mut()
        }
    }
}

/// 释放数据包句柄；传入空指针是安全的空操作。
///
/// # Safety
///
/// `pack` 必须是由 `metre_pack_create` 返回且尚未释放的指针，或空指针。
#[no_mangle]
pub unsafe extern "C" fn metre_pack_destroy(pack: *mut MetrePack) {
    if !pack.is_null() {
        drop(Box::from_raw(pack));
    }
}

/// 释放由本库返回的字符串（`metre_validate` 的返回值）；传入空指针是安全的空操作。
///
/// # Safety
///
/// `ptr` 必须是由本库返回且尚未释放的 C 字符串指针，或空指针；同一指针不得重复释放。
#[no_mangle]
pub unsafe extern "C" fn metre_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

/// 校验入口：返回 JSON 信封字符串（`ffi-response` 契约），调用方需 `metre_string_free`。
///
/// # Safety
///
/// `pack` 必须是有效且尚未释放的句柄（或空指针，此时返回 `NULL_POINTER` 错误信封）；
/// `request_json` 必须是有效的以 NUL 结尾的 C 字符串（或空指针，同样返回错误信封）。
/// 返回的字符串必须用 `metre_string_free` 释放。
#[no_mangle]
pub unsafe extern "C" fn metre_validate(
    pack: *const MetrePack,
    request_json: *const c_char,
) -> *mut c_char {
    into_c_string_ptr(validate_envelope(pack, request_json))
}

unsafe fn validate_envelope(pack: *const MetrePack, request_json: *const c_char) -> String {
    if pack.is_null() {
        return error_envelope(
            "NULL_POINTER",
            "数据包句柄 pack 为空；请先调用 metre_pack_create。".to_string(),
            false,
            Some(json!({ "argument": "pack" })),
        );
    }
    if request_json.is_null() {
        return error_envelope(
            "NULL_POINTER",
            "请求 JSON 为空指针。".to_string(),
            false,
            Some(json!({ "argument": "request_json" })),
        );
    }
    let request_text = match CStr::from_ptr(request_json).to_str() {
        Ok(text) => text,
        Err(error) => {
            return error_envelope(
                "INVALID_REQUEST_JSON",
                format!("请求不是合法 UTF-8：{}", error),
                false,
                None,
            );
        }
    };
    let request: FfiValidateRequest = match serde_json::from_str(request_text) {
        Ok(request) => request,
        Err(error) => {
            return error_envelope(
                "INVALID_REQUEST_JSON",
                format!("请求 JSON 解析失败：{}", error),
                false,
                None,
            );
        }
    };
    let text = match request.text {
        Some(text) if !text.trim().is_empty() => text,
        Some(_) => {
            return error_envelope(
                "MISSING_FIELD",
                "字段 text 不能为空字符串。".to_string(),
                false,
                Some(json!({ "field": "text" })),
            );
        }
        None => {
            return error_envelope(
                "MISSING_FIELD",
                "缺少必填字段 text。".to_string(),
                false,
                Some(json!({ "field": "text" })),
            );
        }
    };
    let profile = request.profile.unwrap_or_else(|| "strict".to_string());
    if profile != "strict" && profile != "loose" {
        return error_envelope(
            "INVALID_ARGUMENT",
            format!("profile 只能是 strict 或 loose，收到：{}", profile),
            false,
            Some(json!({ "field": "profile", "value": profile })),
        );
    }
    let genre = request.genre.unwrap_or_else(|| "auto".to_string());
    if !matches!(genre.as_str(), "auto" | "shi" | "ci" | "qu" | "duilian") {
        return error_envelope(
            "INVALID_ARGUMENT",
            format!("genre 非法：{}", genre),
            false,
            Some(json!({ "field": "genre", "value": genre })),
        );
    }
    if let Some(script) = &request.script {
        if !matches!(script.as_str(), "auto" | "simplified" | "traditional") {
            return error_envelope(
                "INVALID_ARGUMENT",
                format!("script 非法：{}", script),
                false,
                Some(json!({ "field": "script", "value": script })),
            );
        }
    }

    let loaded = &*pack;
    let (text, detected_tune) = strip_leading_title(&text, &genre, loaded.spectrum.as_ref());
    let tune_hint = request.tune.clone().or(detected_tune);
    let vreq = ValidateRequest {
        text: text.clone(),
        genre: Some(genre.clone()),
        profile: Some(profile.clone()),
        rhyme_system: request.rhyme_system.clone(),
        script: request.script.clone(),
        include_explain: request.include_explain.unwrap_or(true),
    };
    let report = match genre.as_str() {
        "ci" => {
            let Some(spectra) = loaded.spectrum.as_ref() else {
                return error_envelope(
                    "SPECTRUM_UNAVAILABLE",
                    "数据包未包含词谱（spectrum），无法执行词校验。".to_string(),
                    false,
                    None,
                );
            };
            match validate_ci(&text, spectra, &loaded.pack, &profile, tune_hint.as_deref()) {
                Ok(report) => report,
                Err(error) => return ci_error_envelope(error),
            }
        }
        "auto" if !is_shi_shape(&text) || tune_hint.is_some() => {
            let ci_report = loaded
                .spectrum
                .as_ref()
                .filter(|spectra| tune_hint.is_some() || has_ci_structure(&text, spectra))
                .and_then(|spectra| {
                    validate_ci(&text, spectra, &loaded.pack, &profile, tune_hint.as_deref()).ok()
                });
            match ci_report {
                Some(mut report) => {
                    report.input.genre = Some(genre.clone());
                    report
                }
                None => validate(&vreq, &loaded.pack),
            }
        }
        _ => validate(&vreq, &loaded.pack),
    };
    match serde_json::to_value(&report) {
        Ok(report_value) => json!({
            "ok": true,
            "abi_version": ABI_VERSION,
            "report": report_value,
        })
        .to_string(),
        Err(error) => error_envelope("INTERNAL", format!("报告序列化失败：{}", error), true, None),
    }
}

fn is_shi_shape(text: &str) -> bool {
    let lines = metre_core::parser::split_lines(text);
    let char_lines: Vec<Vec<char>> = lines
        .iter()
        .map(|line| metre_core::parser::line_chars(line))
        .collect();
    let count = char_lines.len();
    let len = char_lines.first().map(Vec::len).unwrap_or(0);
    (len == 5 || len == 7)
        && (count == 4 || count == 8)
        && char_lines.iter().all(|line| line.len() == len)
}

fn is_shi_segments(segments: &[String]) -> bool {
    let count = segments.len();
    if count != 4 && count != 8 {
        return false;
    }
    let len = segments
        .first()
        .map(|line| {
            line.chars()
                .filter(|ch| metre_core::parser::is_cjk(*ch))
                .count()
        })
        .unwrap_or(0);
    (len == 5 || len == 7)
        && segments.iter().all(|line| {
            line.chars()
                .filter(|ch| metre_core::parser::is_cjk(*ch))
                .count()
                == len
        })
}

fn has_tune_structure(text: &str, tune: &Tune) -> bool {
    let line_texts = metre_core::parser::split_lines(text);
    let lengths: Vec<usize> = line_texts
        .iter()
        .map(|line| metre_core::parser::line_chars(line).len())
        .collect();
    tune.variants.iter().any(|variant| {
        variant.line_count as usize == lengths.len()
            && variant
                .lines
                .iter()
                .zip(&lengths)
                .all(|(spec_line, len)| spec_line.slots.len() == *len)
    })
}

fn find_tune_in_prefix<'a>(
    segments: &[String],
    book: &'a SpectrumBook,
) -> Option<(usize, &'a Tune)> {
    for (index, segment) in segments.iter().take(5).enumerate() {
        for tune in &book.tunes {
            let matched = segment == &tune.name
                || tune.aliases.iter().any(|alias| segment == alias)
                || segment.starts_with(&tune.name);
            if matched {
                return Some((index, tune));
            }
        }
    }
    None
}

fn strip_ci_prefix(segments: &[String], book: &SpectrumBook) -> (usize, Option<String>) {
    // 正文本身已匹配任一完整词谱时不得裁剪；例如“江南好”既是词牌别名，
    // 也可能是《忆江南》双调正文的首句，必须优先保留完整 10 句结构。
    if has_ci_structure(&segments.join("\n"), book) {
        return (0, None);
    }
    if let Some((tune_index, tune)) = find_tune_in_prefix(segments, book) {
        for index in (tune_index + 1)..segments.len() {
            if has_tune_structure(&segments[index..].join("\n"), tune) {
                return (index, Some(tune.name.clone()));
            }
        }
    }
    for index in 1..segments.len() {
        if has_ci_structure(&segments[index..].join("\n"), book) {
            return (index, None);
        }
    }
    (0, None)
}

/// 用户粘贴作品时常带题目、词牌、作者或朝代前缀；校验只从正文开始。
///
/// `split_lines` 会把标题、作者与正文按标点/空白切成 CJK 片段，因此这里
/// 通过“正文结构后缀”定位正文：近体诗匹配 4/8 句 × 5/7 字后缀；词优先
/// 识别前置词牌名及该词牌格体，其次匹配任意内置词牌结构后缀；匹配不到时
/// 原样返回，绝不改写用户文本。
fn strip_leading_title(
    text: &str,
    genre: &str,
    spectrum: Option<&SpectrumBook>,
) -> (String, Option<String>) {
    let segments = metre_core::parser::split_lines(text);
    if segments.is_empty() {
        return (text.to_string(), None);
    }
    let mut start = 0usize;
    let mut tune = None;
    match genre {
        "shi" => {
            if !is_shi_segments(&segments) {
                for body_len in [8usize, 4] {
                    if segments.len() > body_len {
                        let tail = &segments[segments.len() - body_len..];
                        if is_shi_segments(tail) {
                            start = segments.len() - body_len;
                            break;
                        }
                    }
                }
            }
        }
        "ci" => {
            if let Some(book) = spectrum {
                let (ci_start, ci_tune) = strip_ci_prefix(&segments, book);
                start = ci_start;
                tune = ci_tune;
            }
        }
        "auto" => {
            if !is_shi_segments(&segments) {
                for body_len in [8usize, 4] {
                    if segments.len() > body_len {
                        let tail = &segments[segments.len() - body_len..];
                        if is_shi_segments(tail) {
                            start = segments.len() - body_len;
                            break;
                        }
                    }
                }
                if start == 0 {
                    if let Some(book) = spectrum {
                        let (ci_start, ci_tune) = strip_ci_prefix(&segments, book);
                        start = ci_start;
                        tune = ci_tune;
                    }
                }
            }
        }
        _ => {}
    }
    if start == 0 {
        return (text.to_string(), tune);
    }
    (segments[start..].join("，"), tune)
}

fn ci_error_envelope(error: ExtError) -> String {
    let code = match error {
        ExtError::EmptyInput => "EMPTY_INPUT",
        ExtError::TuneNotFound(_) => "TUNE_NOT_FOUND",
        ExtError::UnsupportedGenre(_) => "UNSUPPORTED_GENRE",
    };
    error_envelope(code, error.to_string(), false, None)
}
