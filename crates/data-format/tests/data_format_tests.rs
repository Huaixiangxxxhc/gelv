//! CX-004 固定夹具测试：版本化数据包、韵表、谱库、校验和与缺失字段错误。

use data_format::{DataError, DataPackage, SpectrumBook};
use std::fs;
use std::path::{Path, PathBuf};

const PACK_DIR: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures/pack");

fn pack() -> DataPackage {
    DataPackage::load(PACK_DIR).expect("fixture pack loads")
}

fn temp_copy(tag: &str) -> PathBuf {
    let dst = std::env::temp_dir().join(format!("gelv-data-format-{}-{}", std::process::id(), tag));
    if dst.exists() {
        fs::remove_dir_all(&dst).unwrap();
    }
    copy_dir(Path::new(PACK_DIR), &dst);
    dst
}

fn copy_dir(src: &Path, dst: &Path) {
    fs::create_dir_all(dst).unwrap();
    for entry in fs::read_dir(src).unwrap() {
        let entry = entry.unwrap();
        let from = entry.path();
        let to = dst.join(entry.file_name());
        if entry.file_type().unwrap().is_dir() {
            copy_dir(&from, &to);
        } else {
            fs::copy(&from, &to).unwrap();
        }
    }
}

#[test]
fn loads_versioned_package_and_manifest() {
    let pkg = pack();
    let m = pkg.manifest();
    assert_eq!(m.dataset_id, "poetry-core");
    assert_eq!(m.version, "fixture-2026-12-30");
    assert_eq!(m.contract_version, "1.0.0");
    assert_eq!(m.components.len(), 2);
    assert_eq!(m.sources.len(), 2);
    assert_eq!(m.components[0].kind, "rhyme_table");
    assert_eq!(m.components[1].kind, "spectrum");
    assert!(m.components[0].checksum.starts_with("sha256:"));
}

#[test]
fn rhyme_table_supports_char_and_group_queries() {
    let pkg = pack();
    let table = pkg.load_rhyme_table().expect("rhyme table loads");
    assert_eq!(table.rhyme_system_id(), "ping_shui_106");
    assert_eq!(table.groups().len(), 7);

    let g = table.group_of('流').unwrap();
    assert_eq!(g.name, "下平十一尤");
    assert_eq!(table.group_of('楼').unwrap().name, "下平十一尤");

    // 多音多韵字“看”同时属于平、仄两个韵部。
    let kan_groups: Vec<&str> = table
        .groups_of('看')
        .iter()
        .map(|g| g.name.as_str())
        .collect();
    assert_eq!(kan_groups, vec!["上平十四寒", "去声十五翰"]);

    assert!(table.same_group('流', '楼').unwrap());
    assert!(!table.same_group('流', '山').unwrap());
    assert!(table.chars_in_group("上平十灰").unwrap().contains(&'杯'));

    match table.group_of('龘') {
        Err(DataError::CharNotFound { ch }) => assert_eq!(ch, '龘'),
        other => panic!("expected CharNotFound, got {:?}", other),
    }
    match table.chars_in_group("不存在的韵部") {
        Err(DataError::GroupNotFound { name }) => assert_eq!(name, "不存在的韵部"),
        other => panic!("expected GroupNotFound, got {:?}", other),
    }
}

#[test]
fn spectrum_supports_tune_alias_and_variant_queries() {
    let pkg = pack();
    let book = pkg.load_spectrum().expect("spectrum loads");
    assert_eq!(book.book.id, "qinding_cipu");
    assert_eq!(book.genre, "ci");

    let tune = book.find_tune("忆江南").unwrap();
    assert_eq!(tune.id, "ci.tune.yijiangnan");
    // 别名也可命中。
    assert_eq!(book.find_tune("望江南").unwrap().id, "ci.tune.yijiangnan");
    assert_eq!(book.find_tune("ci.tune.yijiangnan").unwrap().name, "忆江南");

    let variant = tune.find_variant("正体").unwrap();
    assert_eq!(variant.id, "ci.yijiangnan.zhengti");
    assert!(variant.is_standard);
    assert_eq!(variant.line_count as usize, variant.lines.len());
    assert_eq!(variant.char_count as usize, variant.total_chars());
    assert_eq!(variant.total_chars(), 27);
    assert_eq!(variant.lines[1].index, 2);
    assert_eq!(variant.lines[1].slots.len(), 5);
    assert!(tune.standard_variant().unwrap().is_standard);

    match book.find_tune("不存在的词牌") {
        Err(DataError::TuneNotFound { name }) => assert_eq!(name, "不存在的词牌"),
        other => panic!("expected TuneNotFound, got {:?}", other),
    }
    match tune.find_variant("又一体九") {
        Err(DataError::VariantNotFound { tune, name }) => {
            assert_eq!(tune, "忆江南");
            assert_eq!(name, "又一体九");
        }
        other => panic!("expected VariantNotFound, got {:?}", other),
    }
}

#[test]
fn checksum_mismatch_is_reported() {
    let dir = temp_copy("checksum");
    let component = dir.join("components/rhyme_ping_shui_106.json");
    let mut text = fs::read_to_string(&component).unwrap();
    text.push('\n');
    fs::write(&component, text).unwrap();

    match DataPackage::load(&dir) {
        Err(DataError::ChecksumMismatch {
            component,
            expected,
            ..
        }) => {
            assert_eq!(component, "ping_shui_106");
            assert!(expected.starts_with("sha256:"));
        }
        other => panic!("expected ChecksumMismatch, got {:?}", other),
    }
}

#[test]
fn missing_manifest_field_is_reported_with_field_name() {
    let dir = temp_copy("missing-field");
    let manifest_path = dir.join("manifest.json");
    let mut doc: serde_json::Value =
        serde_json::from_str(&fs::read_to_string(&manifest_path).unwrap()).unwrap();
    doc.as_object_mut().unwrap().remove("name");
    fs::write(&manifest_path, serde_json::to_string_pretty(&doc).unwrap()).unwrap();

    match DataPackage::load(&dir) {
        Err(DataError::MissingField { field, .. }) => assert_eq!(field, "name"),
        other => panic!("expected MissingField, got {:?}", other),
    }
}

#[test]
fn missing_component_is_reported_with_kind_and_name() {
    let dir = temp_copy("missing-component");
    let manifest_path = dir.join("manifest.json");
    let mut doc: serde_json::Value =
        serde_json::from_str(&fs::read_to_string(&manifest_path).unwrap()).unwrap();
    let components = doc.as_object_mut().unwrap().get_mut("components").unwrap();
    let arr = components.as_array_mut().unwrap();
    arr.retain(|c| c.get("kind").and_then(|v| v.as_str()) != Some("spectrum"));
    fs::write(&manifest_path, serde_json::to_string_pretty(&doc).unwrap()).unwrap();

    let pkg = DataPackage::load(&dir).expect("pack without spectrum still loads");
    match pkg.load_spectrum() {
        Err(DataError::ComponentNotFound { kind, name }) => {
            assert_eq!(kind, "spectrum");
            assert_eq!(name, None);
        }
        other => panic!("expected ComponentNotFound, got {:?}", other),
    }
}

#[test]
fn inconsistent_spectrum_is_reported() {
    let text = include_str!("fixtures/pack/components/spectrum_ci_fixture.json");
    let mut doc: serde_json::Value = serde_json::from_str(text).unwrap();
    doc["tunes"][0]["variants"][0]["char_count"] = serde_json::json!(26);
    let bad = serde_json::to_string(&doc).unwrap();
    match SpectrumBook::from_json_str(&bad) {
        Err(DataError::Inconsistent {
            field, expected, ..
        }) => {
            assert_eq!(field, "char_count");
            assert_eq!(expected, "27");
        }
        other => panic!("expected Inconsistent, got {:?}", other),
    }
}
