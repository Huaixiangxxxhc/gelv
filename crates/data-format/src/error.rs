//! 数据包加载错误：每个变体都带上下文，便于定位缺失字段或损坏组件。

use std::fmt;
use std::path::PathBuf;

#[derive(Debug)]
pub enum DataError {
    Io {
        path: PathBuf,
        source: std::io::Error,
    },
    Json {
        context: String,
        message: String,
    },
    MissingField {
        context: String,
        field: String,
    },
    InvalidField {
        context: String,
        field: String,
        value: String,
        reason: String,
    },
    ChecksumMismatch {
        component: String,
        expected: String,
        actual: String,
    },
    ComponentNotFound {
        kind: String,
        name: Option<String>,
    },
    CharNotFound {
        ch: char,
    },
    GroupNotFound {
        name: String,
    },
    TuneNotFound {
        name: String,
    },
    VariantNotFound {
        tune: String,
        name: String,
    },
    Inconsistent {
        context: String,
        field: String,
        expected: String,
        actual: String,
    },
}

impl fmt::Display for DataError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            DataError::Io { path, source } => {
                write!(f, "读取文件失败 {}：{}", path.display(), source)
            }
            DataError::Json { context, message } => {
                write!(f, "JSON 解析失败（{}）：{}", context, message)
            }
            DataError::MissingField { context, field } => {
                write!(f, "缺少必填字段：{} 中的 {}", context, field)
            }
            DataError::InvalidField {
                context,
                field,
                value,
                reason,
            } => write!(
                f,
                "字段值非法：{} 中的 {} = {:?}（{}）",
                context, field, value, reason
            ),
            DataError::ChecksumMismatch {
                component,
                expected,
                actual,
            } => write!(
                f,
                "组件 {} 校验和不匹配：期望 {}，实际 {}",
                component, expected, actual
            ),
            DataError::ComponentNotFound { kind, name } => match name {
                Some(n) => write!(f, "数据包中没有 kind={} 且 name={} 的组件", kind, n),
                None => write!(f, "数据包中没有 kind={} 的组件", kind),
            },
            DataError::CharNotFound { ch } => write!(f, "韵表中找不到字“{}”", ch),
            DataError::GroupNotFound { name } => write!(f, "韵表中找不到韵部“{}”", name),
            DataError::TuneNotFound { name } => write!(f, "谱库中找不到词牌/曲牌“{}”", name),
            DataError::VariantNotFound { tune, name } => {
                write!(f, "词牌/曲牌“{}”中找不到格体“{}”", tune, name)
            }
            DataError::Inconsistent {
                context,
                field,
                expected,
                actual,
            } => write!(
                f,
                "数据不一致（{}）：{} 应为 {}，实际为 {}",
                context, field, expected, actual
            ),
        }
    }
}

impl std::error::Error for DataError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            DataError::Io { source, .. } => Some(source),
            _ => None,
        }
    }
}
