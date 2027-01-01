//! 谱库：词牌/曲牌 → 格体 → 谱句，结构与
//! `packages/contracts/core/schemas/spectrum.schema.json` 对齐。

use crate::error::DataError;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Deserialize)]
pub struct SpectrumBook {
    pub schema_version: String,
    pub book: SpectrumBookMeta,
    pub genre: String,
    pub tunes: Vec<Tune>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpectrumBookMeta {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub dynasty: Option<String>,
    #[serde(default)]
    pub year: Option<i32>,
    #[serde(default)]
    pub edition: Option<String>,
    pub source_id: String,
    #[serde(default)]
    pub license: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Tune {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub aliases: Vec<String>,
    #[serde(default)]
    pub gongdiao: Option<String>,
    #[serde(default)]
    pub category: Option<String>,
    pub variants: Vec<Variant>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Variant {
    pub id: String,
    pub name: String,
    pub is_standard: bool,
    pub sections: u32,
    pub line_count: u32,
    pub char_count: u32,
    #[serde(default)]
    pub rhyme_type: Option<String>,
    pub lines: Vec<SpectrumLine>,
    #[serde(default)]
    pub source_ids: Vec<String>,
    #[serde(default)]
    pub example_works: Vec<String>,
    #[serde(default)]
    pub notes: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpectrumLine {
    pub index: u32,
    #[serde(default)]
    pub section: Option<u32>,
    #[serde(default)]
    pub caesura: Vec<u32>,
    pub pattern: String,
    pub slots: Vec<String>,
    #[serde(default)]
    pub rhyme: Option<RhymeSpec>,
    #[serde(default)]
    pub leading: Option<String>,
}

fn is_cjk(ch: char) -> bool {
    matches!(
        ch as u32,
        0x3400..=0x4DBF | 0x4E00..=0x9FFF | 0xF900..=0xFAFF | 0x20000..=0x2A6DF
    )
}

impl SpectrumBook {
    pub fn from_json_str(text: &str) -> Result<Self, DataError> {
        let book: SpectrumBook = serde_json::from_str(text).map_err(|e| DataError::Json {
            context: "spectrum".to_string(),
            message: e.to_string(),
        })?;
        book.validate()?;
        Ok(book)
    }

    pub fn validate(&self) -> Result<(), DataError> {
        if self.schema_version.trim().is_empty() {
            return Err(DataError::MissingField {
                context: "spectrum".to_string(),
                field: "schema_version".to_string(),
            });
        }
        if self.book.id.trim().is_empty() {
            return Err(DataError::MissingField {
                context: "spectrum.book".to_string(),
                field: "id".to_string(),
            });
        }
        if self.book.name.trim().is_empty() {
            return Err(DataError::MissingField {
                context: "spectrum.book".to_string(),
                field: "name".to_string(),
            });
        }
        if self.book.source_id.trim().is_empty() {
            return Err(DataError::MissingField {
                context: "spectrum.book".to_string(),
                field: "source_id".to_string(),
            });
        }
        if self.tunes.is_empty() {
            return Err(DataError::MissingField {
                context: "spectrum".to_string(),
                field: "tunes".to_string(),
            });
        }
        for tune in &self.tunes {
            if tune.id.trim().is_empty() {
                return Err(DataError::MissingField {
                    context: "spectrum.tune".to_string(),
                    field: "id".to_string(),
                });
            }
            if tune.variants.is_empty() {
                return Err(DataError::MissingField {
                    context: format!("tune({})", tune.id),
                    field: "variants".to_string(),
                });
            }
            for v in &tune.variants {
                v.validate(tune)?;
            }
        }
        Ok(())
    }

    pub fn find_tune(&self, name_or_id: &str) -> Result<&Tune, DataError> {
        self.tunes
            .iter()
            .find(|t| {
                t.id == name_or_id
                    || t.name == name_or_id
                    || t.aliases.iter().any(|a| a == name_or_id)
            })
            .ok_or_else(|| DataError::TuneNotFound {
                name: name_or_id.to_string(),
            })
    }
}

impl Tune {
    pub fn find_variant(&self, name_or_id: &str) -> Result<&Variant, DataError> {
        self.variants
            .iter()
            .find(|v| v.id == name_or_id || v.name == name_or_id)
            .ok_or_else(|| DataError::VariantNotFound {
                tune: self.name.clone(),
                name: name_or_id.to_string(),
            })
    }

    pub fn standard_variant(&self) -> Option<&Variant> {
        self.variants.iter().find(|v| v.is_standard)
    }
}

impl Variant {
    fn validate(&self, tune: &Tune) -> Result<(), DataError> {
        let ctx = format!("tune={} variant={}", tune.id, self.id);
        if self.id.trim().is_empty() {
            return Err(DataError::MissingField {
                context: ctx,
                field: "id".to_string(),
            });
        }
        if self.lines.is_empty() {
            return Err(DataError::MissingField {
                context: ctx,
                field: "lines".to_string(),
            });
        }
        if self.line_count as usize != self.lines.len() {
            return Err(DataError::Inconsistent {
                context: ctx,
                field: "line_count".to_string(),
                expected: self.lines.len().to_string(),
                actual: self.line_count.to_string(),
            });
        }
        let total: usize = self.lines.iter().map(|l| l.slots.len()).sum();
        if self.char_count as usize != total {
            return Err(DataError::Inconsistent {
                context: ctx,
                field: "char_count".to_string(),
                expected: total.to_string(),
                actual: self.char_count.to_string(),
            });
        }
        for (i, line) in self.lines.iter().enumerate() {
            let lctx = format!("{} lines[{}]", ctx, i);
            if line.index as usize != i + 1 {
                return Err(DataError::Inconsistent {
                    context: lctx,
                    field: "index".to_string(),
                    expected: (i + 1).to_string(),
                    actual: line.index.to_string(),
                });
            }
            let pat_len = line.pattern.chars().count();
            if pat_len != line.slots.len() {
                return Err(DataError::Inconsistent {
                    context: lctx,
                    field: "pattern/slots length".to_string(),
                    expected: pat_len.to_string(),
                    actual: line.slots.len().to_string(),
                });
            }
            for ch in line.pattern.chars() {
                if !matches!(ch, '平' | '仄' | '中' | '入' | '?') {
                    return Err(DataError::InvalidField {
                        context: lctx,
                        field: "pattern".to_string(),
                        value: line.pattern.clone(),
                        reason: format!("非法平仄符号 {:?}", ch),
                    });
                }
            }
            for slot in &line.slots {
                if !matches!(slot.as_str(), "平" | "仄" | "中" | "入" | "?") {
                    return Err(DataError::InvalidField {
                        context: lctx,
                        field: "slots".to_string(),
                        value: slot.clone(),
                        reason: "槽位只能是 平/仄/中/入/?".to_string(),
                    });
                }
            }
            if let Some(sec) = line.section {
                if sec == 0 || sec > self.sections {
                    return Err(DataError::Inconsistent {
                        context: lctx,
                        field: "section".to_string(),
                        expected: format!("1..={}", self.sections),
                        actual: sec.to_string(),
                    });
                }
            }
            if let Some(readings) = &line.leading {
                if !readings.chars().any(is_cjk) {
                    return Err(DataError::InvalidField {
                        context: lctx,
                        field: "leading".to_string(),
                        value: readings.clone(),
                        reason: "领字应包含汉字".to_string(),
                    });
                }
            }
        }
        Ok(())
    }

    pub fn total_chars(&self) -> usize {
        self.lines.iter().map(|l| l.slots.len()).sum()
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RhymeSpec {
    #[serde(rename = "type")]
    pub kind: String,
    #[serde(default)]
    pub system: Option<String>,
    #[serde(default)]
    pub group: Option<String>,
    #[serde(default)]
    pub positions: Vec<u32>,
}
