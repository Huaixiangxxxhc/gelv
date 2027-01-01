//! 数据集版本清单（对应 `packages/contracts/core/schemas/dataset-version.schema.json`）。

use crate::error::DataError;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const SUPPORTED_CONTRACT_VERSION: &str = "1.0.0";

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DatasetManifest {
    #[serde(default)]
    pub schema_version: String,
    #[serde(default)]
    pub dataset_id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub version: String,
    #[serde(default)]
    pub release_channel: String,
    #[serde(default)]
    pub created_at: String,
    #[serde(default)]
    pub contract_version: String,
    #[serde(default)]
    pub components: Vec<Component>,
    #[serde(default)]
    pub checksum: Option<String>,
    #[serde(default)]
    pub sources: Vec<SourceRef>,
    #[serde(default)]
    pub compatibility: Option<Compatibility>,
    #[serde(default)]
    pub notes: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Component {
    pub name: String,
    pub kind: String,
    pub version: String,
    pub path: String,
    pub checksum: String,
    pub source_ids: Vec<String>,
    #[serde(default)]
    pub license: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SourceRef {
    pub source_id: String,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub version: Option<String>,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub license: Option<String>,
    #[serde(default)]
    pub snapshot: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Compatibility {
    #[serde(default)]
    pub min_core_version: Option<String>,
    #[serde(default)]
    pub min_app_version: Option<String>,
}

impl DatasetManifest {
    pub fn validate(&self) -> Result<(), DataError> {
        let ctx = format!("dataset_manifest(dataset_id={})", self.dataset_id);
        require_non_empty(&ctx, "schema_version", &self.schema_version)?;
        require_non_empty(&ctx, "dataset_id", &self.dataset_id)?;
        require_non_empty(&ctx, "name", &self.name)?;
        require_non_empty(&ctx, "version", &self.version)?;
        require_non_empty(&ctx, "contract_version", &self.contract_version)?;
        if self.contract_version != SUPPORTED_CONTRACT_VERSION {
            return Err(DataError::InvalidField {
                context: ctx,
                field: "contract_version".to_string(),
                value: self.contract_version.clone(),
                reason: format!("当前仅支持契约版本 {}", SUPPORTED_CONTRACT_VERSION),
            });
        }
        if !matches!(self.release_channel.as_str(), "stable" | "beta" | "nightly") {
            return Err(DataError::InvalidField {
                context: ctx,
                field: "release_channel".to_string(),
                value: self.release_channel.clone(),
                reason: "只能是 stable / beta / nightly".to_string(),
            });
        }
        if self.created_at.len() != 10 {
            return Err(DataError::InvalidField {
                context: ctx,
                field: "created_at".to_string(),
                value: self.created_at.clone(),
                reason: "应为 YYYY-MM-DD".to_string(),
            });
        }
        if self.components.is_empty() {
            return Err(DataError::MissingField {
                context: ctx,
                field: "components".to_string(),
            });
        }
        for (i, c) in self.components.iter().enumerate() {
            let cctx = format!("{} components[{}]({})", ctx, i, c.name);
            require_non_empty(&cctx, "name", &c.name)?;
            require_non_empty(&cctx, "kind", &c.kind)?;
            require_non_empty(&cctx, "version", &c.version)?;
            require_non_empty(&cctx, "path", &c.path)?;
            require_non_empty(&cctx, "checksum", &c.checksum)?;
            parse_sha256(&c.checksum, &cctx, "checksum")?;
            if c.source_ids.is_empty() {
                return Err(DataError::MissingField {
                    context: cctx,
                    field: "source_ids".to_string(),
                });
            }
        }
        if self.sources.is_empty() {
            return Err(DataError::MissingField {
                context: ctx,
                field: "sources".to_string(),
            });
        }
        for (i, s) in self.sources.iter().enumerate() {
            if s.source_id.is_empty() {
                return Err(DataError::MissingField {
                    context: format!("{} sources[{}]", ctx, i),
                    field: "source_id".to_string(),
                });
            }
        }
        if let Some(checksum) = &self.checksum {
            parse_sha256(checksum, &ctx, "checksum")?;
        }
        Ok(())
    }
}

pub fn require_non_empty(ctx: &str, field: &str, value: &str) -> Result<(), DataError> {
    if value.trim().is_empty() {
        Err(DataError::MissingField {
            context: ctx.to_string(),
            field: field.to_string(),
        })
    } else {
        Ok(())
    }
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(7 + 64);
    out.push_str("sha256:");
    for b in digest.iter() {
        out.push_str(&format!("{:02x}", b));
    }
    out
}

pub fn parse_sha256(value: &str, ctx: &str, field: &str) -> Result<[u8; 32], DataError> {
    let hex = value
        .strip_prefix("sha256:")
        .ok_or_else(|| DataError::InvalidField {
            context: ctx.to_string(),
            field: field.to_string(),
            value: value.to_string(),
            reason: "校验和必须以 sha256: 开头".to_string(),
        })?;
    if hex.len() != 64 || !hex.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(DataError::InvalidField {
            context: ctx.to_string(),
            field: field.to_string(),
            value: value.to_string(),
            reason: "校验和应为 64 位十六进制".to_string(),
        });
    }
    let mut out = [0u8; 32];
    for i in 0..32 {
        out[i] = u8::from_str_radix(&hex[i * 2..i * 2 + 2], 16).map_err(|_| {
            DataError::InvalidField {
                context: ctx.to_string(),
                field: field.to_string(),
                value: value.to_string(),
                reason: "校验和不是合法十六进制".to_string(),
            }
        })?;
    }
    Ok(out)
}
