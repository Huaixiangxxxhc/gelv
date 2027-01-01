# Unihan 字音与异体字导入说明（DS-003）

> 实现日期：2026-12-29  
> 来源登记：`unicode_unihan`  
> 契约：`packages/contracts/core/schemas/char-reading.schema.json`  
> 默认 Unicode 版本：`15.1.0`（仅用于本地夹具；真实文件导入时必须显式指定）

## 1. 范围与文件

本导入器只读取本地 Unihan 格式文件，不访问网络，不依赖第三方 Python 包：

| 文件 | 作用 |
| --- | --- |
| `tools/import/unihan/unihan_importer.py` | 解析 Unihan 行、生成契约记录与导入清单 |
| `tools/import/unihan/pinyin_utils.py` | 拼音重音/数字调号归一化、声调类别和平仄推导 |
| `tools/import/unihan/validate_contract.mjs` | 使用仓库已安装的 ajv 按 `char-reading.schema.json` 逐条校验输出 |
| `tools/import/unihan/test_unihan_importer.py` | Python 标准库测试 |
| `data/fixtures/chars/unihan_fixture_readings.txt` | 本地字音夹具 |
| `data/fixtures/chars/unihan_fixture_variants.txt` | 本地繁简/异体关联夹具 |
| `data/fixtures/chars/unihan_normalized.json` | 符合核心契约的规范化记录数组 |
| `data/fixtures/chars/unihan_import_manifest.json` | 版本、许可证、输入输出摘要、字段映射与局限说明 |

两份文本夹具是自拟的小型格式样例，不是 Unicode 官方完整快照。其中 `kHanyuPinlu` 的括号内频次仅用于验证解析逻辑，不代表官方统计。

## 2. 输入格式与字段映射

每行格式固定为：

```text
U+XXXX<TAB>kField<TAB>value
```

空行和 `#` 开头的注释行忽略；非制表符三列、非法码位或非法字段会使导入失败并报告文件名与行号。

| Unihan 字段 | 规范化位置 | 处理规则 |
| --- | --- | --- |
| `kMandarin` | `readings[]` | 主要普通话读音；空格分隔的多读音均保留，重音符号与末尾数字调号统一为 `pinyin` 和 `pinyin_numeric` |
| `kHanyuPinlu` | `readings[]` | 多音候选；去除 `读音(频次)` 中括号内容，按 `pinyin_numeric` 与 `kMandarin` 合并去重 |
| `kTraditionalVariant` | `variants[]` | 提取 `U+XXXX` 并映射为实际字符，排除自身、去重并按码位排序 |
| `kSimplifiedVariant` | `variants[]` | 同上 |
| `kSemanticVariant` | `variants[]` | 提取码位，忽略 `<k...>` 等来源注记后合并到同一 `variants` |
| `kSpecializedSemanticVariant` | `variants[]` | 同上 |
| `kZVariant` | `variants[]` | 同上 |

其他 Unihan 字段不进入当前字音记录，只计入清单中的忽略行数。

契约要求每条记录至少有一条读音，因此只有异体关联、没有 `kMandarin` 或 `kHanyuPinlu` 读音的字符不会输出；该数量记录在清单 `stats.variant_only_codepoints_skipped`。

## 3. 声调、平仄与审核状态

Unihan 只提供现代普通话读音，不能据此确定中古音或入声。当前转换规则为：

| 数字调号 | `tone_class` | 临时 `tone` |
| --- | --- | --- |
| `1` | 阴平 | 平 |
| `2` | 阳平 | 平 |
| `3` | 上声 | 仄 |
| `4` | 去声 | 仄 |
| `0` / `5` | 轻声 | `?` |
| 无调号 | 未定 | `?` |

具体约束：

- 输入既支持声调符号，如 `kān`、`kàn`、`nǚ`，也支持末尾数字，如 `kan1`、`lv4`。
- `pinyin_numeric` 对 `ü` 使用字符本身，例如 `nǚ` → `nü3`、`lv4` → `lǜ` / `lü4`。
- 每条读音固定写入 `source_id: "unicode_unihan"` 与 `review_status: "pending"`。
- 每条读音的 `meaning_tags` 均包含：

  > 平仄为今音推导，入声与平水韵韵部待韵表数据接入后复核

- `rhyme_group` 和 `rhyme_system` 均不输出，避免在韵表数据接入前伪造韵部。

## 4. 输出结构与版本

`unihan_normalized.json` 顶层是记录数组，每条记录可独立通过 `char-reading.schema.json`：

- `schema_version`：契约版本 `1.0.0`。
- `char` / `unicode`：字符与 `U+XXXX` 码位。
- `variants`：合并去重后的异体/繁简关联字符。
- `readings`：拼音、普通话声调类别、临时平仄、复核说明、来源与 `pending` 状态。
- `sources`：包含 `source_id: "unicode_unihan"`、Unicode 版本、官方下载地址、`Unicode-3.0` 和输入快照 SHA-256。
- `dataset_version`：夹具输出为 `chars-unihan-fixture` / `<版本>-fixture`。

默认夹具清单记录：

- Unicode 版本：`15.1.0`
- 许可证：`Unicode-3.0`（Unicode License v3）
- 许可链接：`https://www.unicode.org/license.txt`
- 归属说明：Unicode, Inc.；保留 Unicode License v3 声明与许可链接
- 夹具状态：`fixture_only: true`、`publication_status: fixture_only_not_for_release`

`unihan_import_manifest.json` 另含字段映射、输入/输出 SHA-256、忽略行数、统计、声调策略和局限，不写入当前时间，确保重复运行逐字节稳定。

## 5. 运行与验证

Windows PowerShell 中使用实际 Python 解释器：

```powershell
$python = "$env:LOCALAPPDATA\Python\bin\python.exe"

# 默认读取夹具并生成规范化 JSON 与清单
& $python -B tools/import/unihan/unihan_importer.py

# 不写文件，检查现有输出与确定性重建逐字节一致
& $python -B tools/import/unihan/unihan_importer.py --check

# Python 标准库测试
& $python -B tools/import/unihan/test_unihan_importer.py -v

# ajv 按核心契约逐条校验
node tools/import/unihan/validate_contract.mjs
```

接入本地保存的官方文件时，必须显式指定版本和输出路径：

```powershell
& $python -B tools/import/unihan/unihan_importer.py `
  --readings .\upstream\Unihan_Readings.txt `
  --variants .\upstream\Unihan_Variants.txt `
  --unicode-version 15.1.0 `
  --output .\upstream\unihan_normalized.json `
  --manifest .\upstream\unihan_import_manifest.json
```

正式导入前还应核对官方压缩包发布日期和 SHA-256，把真实文件快照信息补入数据包发布清单；本轮只产出夹具范围结果，不创建或修改 `data/release/`。

## 6. 已知局限

1. 现代普通话读音不能替代中古音、入声和平水韵韵部判断。
2. 当前平仄全部是临时今音推导，审核状态均为 `pending`。
3. `kMandarin`、`kHanyuPinlu` 之外的读音体系尚未接入。
4. 异体、繁简和语义关联合并到一个 `variants` 数组，未保留各关联字段类型；若后续需要区分关系类型，须先扩展核心契约。
5. 夹具不是官方完整文件，版本字段仅标识测试基线，不表示已下载该版本官方数据。
