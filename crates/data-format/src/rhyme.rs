//! 韵表：字 → 韵部 的多值索引。

use crate::error::DataError;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

fn is_cjk(ch: char) -> bool {
    matches!(
        ch as u32,
        0x3400..=0x4DBF | 0x4E00..=0x9FFF | 0xF900..=0xFAFF | 0x20000..=0x2A6DF
    )
}

#[derive(Debug, Clone, Deserialize)]
pub struct RhymeTable {
    pub schema_version: String,
    pub rhyme_system: RhymeSystemInfo,
    pub groups: Vec<RhymeGroup>,
    #[serde(skip)]
    index: BTreeMap<char, Vec<usize>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RhymeSystemInfo {
    pub id: String,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub version: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RhymeGroup {
    pub name: String,
    /// 平 / 仄 / 入
    pub tone: String,
    #[serde(default)]
    pub order: Option<u32>,
    /// 该韵部包含的汉字（按原表顺序）。
    pub chars: String,
    #[serde(default)]
    pub notes: Option<String>,
}

impl RhymeGroup {
    pub fn char_list(&self) -> Vec<char> {
        self.chars.chars().filter(|c| is_cjk(*c)).collect()
    }
}

impl RhymeTable {
    pub fn from_json_str(text: &str) -> Result<Self, DataError> {
        let mut table: RhymeTable = serde_json::from_str(text).map_err(|e| DataError::Json {
            context: "rhyme_table".to_string(),
            message: e.to_string(),
        })?;
        table.validate()?;
        table.build_index();
        Ok(table)
    }

    fn validate(&self) -> Result<(), DataError> {
        let ctx = "rhyme_table";
        if self.schema_version.trim().is_empty() {
            return Err(DataError::MissingField {
                context: ctx.to_string(),
                field: "schema_version".to_string(),
            });
        }
        if self.rhyme_system.id.trim().is_empty() {
            return Err(DataError::MissingField {
                context: ctx.to_string(),
                field: "rhyme_system.id".to_string(),
            });
        }
        if self.groups.is_empty() {
            return Err(DataError::MissingField {
                context: ctx.to_string(),
                field: "groups".to_string(),
            });
        }
        for (i, g) in self.groups.iter().enumerate() {
            let gctx = format!("rhyme_table groups[{}]", i);
            if g.name.trim().is_empty() {
                return Err(DataError::MissingField {
                    context: gctx,
                    field: "name".to_string(),
                });
            }
            if !matches!(g.tone.as_str(), "平" | "仄" | "入") {
                return Err(DataError::InvalidField {
                    context: gctx,
                    field: "tone".to_string(),
                    value: g.tone.clone(),
                    reason: "只能是 平 / 仄 / 入".to_string(),
                });
            }
            let list = g.char_list();
            if list.is_empty() {
                return Err(DataError::MissingField {
                    context: gctx,
                    field: "chars".to_string(),
                });
            }
            if list.len() != g.chars.chars().count() {
                return Err(DataError::InvalidField {
                    context: gctx,
                    field: "chars".to_string(),
                    value: g.chars.clone(),
                    reason: "chars 中含非汉字字符".to_string(),
                });
            }
        }
        Ok(())
    }

    fn build_index(&mut self) {
        self.index.clear();
        for (i, g) in self.groups.iter().enumerate() {
            for ch in g.char_list() {
                self.index.entry(ch).or_default().push(i);
            }
        }
    }

    pub fn rhyme_system_id(&self) -> &str {
        &self.rhyme_system.id
    }

    pub fn groups(&self) -> &[RhymeGroup] {
        &self.groups
    }

    /// 返回包含该字的全部韵部（多音字可能跨韵部）。
    pub fn groups_of(&self, ch: char) -> Vec<&RhymeGroup> {
        match self.index.get(&ch) {
            Some(list) => list.iter().map(|&i| &self.groups[i]).collect(),
            None => Vec::new(),
        }
    }

    /// 返回该字的首个韵部；找不到时返回 `CharNotFound`。
    pub fn group_of(&self, ch: char) -> Result<&RhymeGroup, DataError> {
        self.groups_of(ch)
            .into_iter()
            .next()
            .ok_or(DataError::CharNotFound { ch })
    }

    pub fn chars_in_group(&self, name: &str) -> Result<Vec<char>, DataError> {
        self.groups
            .iter()
            .find(|g| g.name == name)
            .map(|g| g.char_list())
            .ok_or_else(|| DataError::GroupNotFound {
                name: name.to_string(),
            })
    }

    pub fn same_group(&self, a: char, b: char) -> Result<bool, DataError> {
        let ga = self.group_of(a)?;
        let gb = self.group_of(b)?;
        Ok(ga.name == gb.name)
    }
}
