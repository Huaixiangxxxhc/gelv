//! 版本化数据包（字音、韵部、数据版本与来源）。
//!
//! 引擎不硬编码具体韵书内容：所有字音/韵部均从数据包读取。

use crate::model::{DatasetRef, SourceRef};
use serde::Deserialize;
use std::collections::HashMap;

#[derive(Debug, Clone, Deserialize)]
pub struct DataPack {
    pub dataset_version: DatasetRef,
    pub rhyme_system: RhymeSystem,
    #[serde(default)]
    pub sources: Vec<SourceRef>,
    pub chars: HashMap<String, ReadingSpec>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct RhymeSystem {
    pub id: String,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub version: Option<String>,
}

/// 单字可以只有一条读音（对象简写），也可以有多条读音（数组）。
#[derive(Debug, Clone, Deserialize)]
#[serde(untagged)]
pub enum ReadingSpec {
    One(Reading),
    Many(Vec<Reading>),
}

impl ReadingSpec {
    pub fn as_slice(&self) -> Vec<&Reading> {
        match self {
            ReadingSpec::One(r) => vec![r],
            ReadingSpec::Many(v) => v.iter().collect(),
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct Reading {
    pub pinyin: String,
    /// 平 / 仄 / 入 / 中 / ?
    pub tone: String,
    #[serde(default)]
    pub rhyme: Option<String>,
    #[serde(default)]
    pub confidence: Option<f64>,
    #[serde(default)]
    pub source_id: Option<String>,
}

impl Reading {
    /// 把“入”归入仄类，其余原样返回。
    pub fn normalized_tone(&self) -> String {
        match self.tone.as_str() {
            "入" => "仄".to_string(),
            other => other.to_string(),
        }
    }
}

impl DataPack {
    pub fn from_json_str(text: &str) -> Result<Self, serde_json::Error> {
        serde_json::from_str(text)
    }

    pub fn readings(&self, ch: &str) -> Vec<&Reading> {
        match self.chars.get(ch) {
            Some(spec) => spec.as_slice(),
            None => Vec::new(),
        }
    }

    pub fn default_source_id(&self) -> String {
        self.sources
            .first()
            .map(|s| s.source_id.clone())
            .unwrap_or_else(|| self.rhyme_system.id.clone())
    }
}
