# 数据治理与导入文档

本目录说明数据源登记、许可证边界、导入/校勘流程与发布数据包规范。任何未通过许可审查的数据都不得进入 `data/release/` 或安装包。

## 文档索引

| 文档 | 用途 |
| --- | --- |
| [数据源与许可证登记说明](数据源与许可证登记说明.md) | 说明 `data/sources/registry.json` 的字段、状态、许可分层、禁用项和来源覆盖映射 |
| [许可逐条审查与底本清单](许可逐条审查与底本清单.md) | 30 条来源的许可审查快照与底本固定要求 |
| [真实数据源接入与许可审计](真实数据源接入与许可审计.md) | 35 条真实来源接入后的许可审计口径 |
| [诗词语料导入规范](诗词语料导入规范.md) | 诗词语料适配器、夹具格式、稳定 ID、规范化字段与验证命令 |
| [典故与通假字导入说明](典故与通假字导入说明.md) | 典故与通假字数据导入、证据字段与来源门禁 |
| [开放词典导入说明](开放词典导入说明.md) | 原文层/整理释义层分层、证据与许可字段 |
| [unihan导入说明](unihan导入说明.md) | Unihan 字音与异体字导入流程 |
| [人工校勘复核流程](人工校勘复核流程.md) | `fixture_only/pending/reviewed/rejected` 状态流转与复核记录要求 |
| [数据包发布与迁移说明](数据包发布与迁移说明.md) | `data/release/` manifest、sha256、版本与迁移说明 |
| [繁简映射范围说明](繁简映射范围说明.md) | OpenCC 官方词典的接入范围与转换边界 |
| [逆配精度与降级声明](逆配精度与降级声明.md) | 逆配算法当前精度声明与降级边界 |

第三方许可全文：[OpenCC-LICENSE.txt](OpenCC-LICENSE.txt)。

## 机器文件

| 路径 | 用途 |
| --- | --- |
| `data/sources/registry.json` | 数据源与许可证机器登记表 |
| `data/sources/review.json` | 逐条许可审查结论与签字状态 |
| `data/release/` | 发布数据包 manifest、组件与回滚演练数据（需通过许可门禁） |
| `data/fixtures/` | 测试夹具（含 poetry / index / real 等子目录） |
| `data/manifests/` | 夹具规范化输出与导入清单 |
| `evals/` | 词库与 AI 助手评测集 |

## 快速验证

```powershell
node scripts/check.mjs --only data
python tools/release/validate_release.py --allow-candidate
python tools/release/test_release.py
python tools/import/real/test_import_real.py
```

真实数据导入脚本通过 `--upstream-root`（或环境变量 `GELV_UPSTREAM_ROOT`）定位上游本地 clone，默认使用相对目录 `upstream/`，不会写入本机绝对路径。
