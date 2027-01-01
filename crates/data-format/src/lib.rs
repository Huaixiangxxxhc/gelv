//! # data-format
//!
//! 版本化数据包读取接口（CX-004）：
//!
//! - `DataPackage::load(root)` 读取 `manifest.json`（对应 `dataset-version.schema.json`），
//!   校验必填字段与每个组件的 `sha256` 校验和；
//! - `load_rhyme_table` / `load_rhyme_table_by_name` 加载韵表（字 → 韵部）；
//! - `load_spectrum` / `load_spectrum_by_name` 加载谱库（词牌 → 格体 → 谱句），并做结构一致性校验；
//! - 缺失字段、非法字段、校验和不匹配、找不到字/韵部/词牌/格体时返回带上下文的 `DataError`。
//!
//! 所有具体韵书、词谱内容都来自数据包 JSON，本 crate 不硬编码任何韵部或谱字。

pub mod error;
pub mod manifest;
pub mod rhyme;
pub mod spectrum;

pub use error::DataError;
pub use manifest::{
    parse_sha256, sha256_hex, Compatibility, Component, DatasetManifest, SourceRef,
    SUPPORTED_CONTRACT_VERSION,
};
pub use rhyme::{RhymeGroup, RhymeSystemInfo, RhymeTable};
pub use spectrum::{RhymeSpec, SpectrumBook, SpectrumBookMeta, SpectrumLine, Tune, Variant};

use sha2::Digest;
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone)]
pub struct DataPackage {
    root: PathBuf,
    manifest: DatasetManifest,
}

impl DataPackage {
    /// 从目录加载数据包：读取 `manifest.json`，校验清单，并逐个校验组件校验和。
    pub fn load(root: impl AsRef<Path>) -> Result<Self, DataError> {
        let root = root.as_ref().to_path_buf();
        let manifest_path = root.join("manifest.json");
        let text = fs::read_to_string(&manifest_path).map_err(|e| DataError::Io {
            path: manifest_path.clone(),
            source: e,
        })?;
        let manifest: DatasetManifest =
            serde_json::from_str(&text).map_err(|e| DataError::Json {
                context: manifest_path.display().to_string(),
                message: e.to_string(),
            })?;
        manifest.validate()?;
        let pkg = DataPackage { root, manifest };
        for component in &pkg.manifest.components {
            pkg.read_component(component)?;
        }
        Ok(pkg)
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn manifest(&self) -> &DatasetManifest {
        &self.manifest
    }

    fn component(&self, kind: &str, name: Option<&str>) -> Result<&Component, DataError> {
        self.manifest
            .components
            .iter()
            .find(|c| c.kind == kind && name.map(|n| c.name == n).unwrap_or(true))
            .ok_or_else(|| DataError::ComponentNotFound {
                kind: kind.to_string(),
                name: name.map(str::to_string),
            })
    }

    fn read_component(&self, component: &Component) -> Result<Vec<u8>, DataError> {
        let path = self.root.join(&component.path);
        let bytes = fs::read(&path).map_err(|e| DataError::Io {
            path: path.clone(),
            source: e,
        })?;
        let ctx = format!("component({})", component.name);
        let expected = parse_sha256(&component.checksum, &ctx, "checksum")?;
        let actual = sha2::Sha256::digest(&bytes);
        if actual.as_slice() != expected.as_slice() {
            return Err(DataError::ChecksumMismatch {
                component: component.name.clone(),
                expected: component.checksum.clone(),
                actual: sha256_hex(&bytes),
            });
        }
        Ok(bytes)
    }

    fn component_text(&self, kind: &str, name: Option<&str>) -> Result<String, DataError> {
        let component = self.component(kind, name)?;
        let bytes = self.read_component(component)?;
        String::from_utf8(bytes).map_err(|e| DataError::InvalidField {
            context: format!("component({})", component.name),
            field: "encoding".to_string(),
            value: "<binary>".to_string(),
            reason: format!("组件不是合法 UTF-8：{}", e),
        })
    }

    pub fn load_rhyme_table(&self) -> Result<RhymeTable, DataError> {
        let text = self.component_text("rhyme_table", None)?;
        RhymeTable::from_json_str(&text)
    }

    pub fn load_rhyme_table_by_name(&self, name: &str) -> Result<RhymeTable, DataError> {
        let text = self.component_text("rhyme_table", Some(name))?;
        RhymeTable::from_json_str(&text)
    }

    pub fn load_spectrum(&self) -> Result<SpectrumBook, DataError> {
        let text = self.component_text("spectrum", None)?;
        SpectrumBook::from_json_str(&text)
    }

    pub fn load_spectrum_by_name(&self, name: &str) -> Result<SpectrumBook, DataError> {
        let text = self.component_text("spectrum", Some(name))?;
        SpectrumBook::from_json_str(&text)
    }
}
