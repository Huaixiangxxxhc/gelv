# 词典、典故与诗句检索索引

本目录实现 DS-007 的可重建确定性索引。输入来自：

- DS-002：`data/manifests/poetry/normalized-works.json`
- DS-004：`data/fixtures/lexicon/lexicon_{original_layer,curated_layer,evidence}.json`
- DS-005：`data/fixtures/allusion/allusion_normalized.json`、`tongjiazi_normalized.json`

Python 实现只使用标准库，不访问网络。

## 1. 构建索引

```powershell
$python = "$env:LOCALAPPDATA\Python\bin\python.exe"
& $python -B tools/index/build_index.py --out data/fixtures/index/default
& $python -B tools/index/build_index.py --out data/fixtures/index/default --check
```

输出目录为自包含索引：

| 文件 | 内容 |
| --- | --- |
| `records_poetry.json` | 诗词记录 |
| `records_lexicon.json` | 词典原文层、整理释义、通假字记录 |
| `records_allusion.json` | 典故记录 |
| `inverted_index.json` | `char` / `word` / `rhyme` / `meaning` / `source` 倒排表 |
| `index_manifest.json` | 输入路径、版本、SHA-256、输出摘要、统计和查询语义 |

`package_digest` 由六个输入文件的 SHA-256 与 dataset 版本计算，`package_version` 为 `pkg-<16位摘要>`。同一数据包重复构建应产生逐字节相同的结果。

## 2. 查询

```powershell
& $python -B tools/index/query.py `
  --index data/fixtures/index/default `
  --kind poetry `
  --word 明月

& $python -B tools/index/query.py `
  --index data/fixtures/index/default `
  --kind lexicon `
  --meaning 太阳 `
  --source zh_wiktionary

& $python -B tools/index/query.py `
  --index data/fixtures/index/default `
  --kind allusion `
  --word 望梅止渴
```

参数：

- `--kind`：`poetry`、`lexicon` 或 `allusion`，必填。
- `--char`：单字符过滤，规范化后精确匹配（从标题、作者、正文、释义等可搜索文本提取）。
- `--word`：词/短语过滤，优先命中原词或 2–4 字 n-gram 倒排词项，长词回退为规范化子串匹配。
- `--rhyme`：按韵部字段做规范化子串匹配。
- `--meaning`：在 `definition`、`allusion_fact`、词性、人物、地点等义项/语义文本上过滤，长词可回退为子串匹配。
- `--source`：按 `source_id` 精确匹配。

多个过滤参数使用 **AND** 语义；不传过滤参数时返回该 `kind` 全部记录。输出固定按记录 `id` 排序。

每个查询结果必含：

- `source_id`
- `version`
- `confidence`（当前夹具可为 `null`，字段始终存在）
- `license`
- `review_status`
- `evidence_ids`

另保留 `work_id`（诗词跨来源作品关联）、`license_url`、`related_evidence_ids`、`citations` 等可追溯字段。

## 3. 过滤维度与韵部覆盖

- `char`：所有可搜索文本中的字符。
- `word`：标题、作者、正文、词头、释义、出处、人物、地点、异体等。
- `rhyme`：只读取源记录已有的 `rhyme_group`、`rhyme`、`rhyme_groups` 或 `lines[].rhyme`；没有韵部时不推断、不伪造。
- `meaning`：释义、典实、词性、读音、人物地点。
- `source`：来源登记表中的 `source_id`。

当前已提交的诗词/词典/典故夹具均未携带韵部字段，因此默认构建的 `rhyme_coverage.records_with_rhyme` 为 `0`，`--rhyme` 可正常查询但暂无默认数据命中。`test_index.py` 用带 `rhyme_groups` 的临时诗词输入验证该维度。

## 4. 测试

```powershell
& $python -B tools/index/test_index.py -v
```

测试覆盖：

- 两次构建输出逐字节一致和 `package_version` 稳定。
- 输入版本/摘要记录、输出摘要和记录来源字段完整性。
- `char` / `word` / `meaning` / `source` 默认过滤、无结果、多条件 AND。
- 临时韵部标注输入的 `rhyme` 过滤。
- 索引写入与 `--check` 一致性。

## 5. 后续接入

接入真实语料和规则数据后，可在 `normalized-works.json` 的 `lines` 中添加 `rhyme` / `rhyme_group`，或在记录中添加 `rhyme_groups`；索引器无需改代码即可建立韵部倒排。生产环境如需更大语料，可将当前 n-gram 方案替换为分词与压缩倒排，但应保持相同的查询语义和来源字段。
