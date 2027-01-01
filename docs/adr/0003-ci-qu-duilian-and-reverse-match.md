# ADR-0003：词/曲/对联扩展骨架与逆配词谱基础算法

- 状态：已采纳
- 日期：2026-12-30
- 负责人：Codex（技术负责人）
- 关联任务：`CX-006`
- 依据：[功能矩阵](../release/functional-matrix.md)、[ADR-0001](0001-tech-selection-and-repo-layout.md)

## 1. 背景

`CX-003` 只覆盖近体诗。`CX-006` 需要把规则引擎扩展到词、曲、对联，并提供“依据任意诗句匹配词谱”的基础算法。曲的底本与授权尚未确定（见 `data/sources/registry.json`：`licensed_qu_spectra_candidate` 仍为隔离/待定），因此本任务对词与对联给出可运行实现，对曲只落扩展接口，不伪造判定。

## 2. 决策

新增 crate `crates/metre-ext`，依赖 `metre-core`（解析器与报告模型）与 `data-format`（`SpectrumBook` 谱库、`RhymeTable` 韵表）。

### 2.1 词校验（`validate_ci`）

- 输入文本按标点/换行切句（复用 `metre_core::parser`），逐句与 `SpectrumBook` 中的格体比对。
- **槽位语义**：`平`/`仄`/`入`（入归仄）为硬约束；`中` 为可平可仄，直接按满足处理。
- **结构硬过滤**：句数与每句字数必须与格体一致，否则该格体得 0 分并把原因写入 `candidates[].conflicts`（如“句数不符：又一体（双调）需要 10 句，输入 5 句”）。
- **平仄**：逐字比较首读音平仄；不符产生 `ci.fixed_tone`（error，定位到句/字），缺字音产生 `ci.unknown_char`。
- **韵位**：只检查格体显式给出 `rhyme.positions` 的韵位；平韵格体要求韵脚为平声，否则 `ci.rhyme`；多个韵脚必须同韵部，否则 `ci.rhyme` 并给出期望/实际韵部。
- **候选排序**：按得分降序（`score = clamp(1 - 0.15 × errors, 0, 1)`），再按 `variant.id` 升序保证确定性；`recognized` 取最高分格体。
- 输出直接使用 `validation-report` 契约（`genre = "ci"`，`recognized.form = "词牌名·格体名"`，`sources` 追加谱书来源，`dataset_version` 沿用数据包版本）。

### 2.2 对联校验（`validate_duilian`）

骨架实现覆盖：必须为上下两联（2 句）；上下联等长；**联脚上仄下平**（否则 `duilian.foot`）；**节奏点相对**——五言看第 2、4 字，七言看第 2、4、6 字（奇数索引处平仄必须相反，否则 `duilian.opposition`）。语义层面的合掌、隔景等不在 MVP 范围，不伪装成确定结论。

### 2.3 曲校验（`validate_qu`，骨架）

- 定义 `QuRuleProvider` trait 与 `QuVariantSpec`、`PaddingCharMark` 数据结构（宫调、正字/衬字分离、入派三声等扩展位）。
- 校验入口当前统一返回 `ExtError::UnsupportedGenre("qu")`：数据底本与授权确定后，实现 trait 并替换入口即可；在此之前不输出任何合律/出律结论。

### 2.4 逆配词谱基础算法（`reverse_match`）

1. **结构硬过滤**：输入句数多于格体句数 → 冲突“输入 N 句多于该格体 M 句”，得分 0；逐句比较字数，不符记入 `conflicts` 且该句不计平仄。
2. **平仄软匹配**：`中` 按命中计；其余逐字比较首读音平仄。`tone_ratio = tone_matches / tone_total`。
3. **韵位一致性**：仅统计输入中有证据的韵位（格体给出 `positions` 且该字在字音表中有韵部）。少于 2 个韵位 → `rhyme_consistent = null`（证据不足，不计满足）；全部一致 → `true`；否则 `false` 并记冲突。
4. **残句覆盖度**：`coverage = 输入句数 / 格体句数`，缺失句位**不计为满足**，以系数 `(0.6 + 0.4 × coverage)` 折减：

```text
score = round4( (0.8 × tone_ratio + 0.2 × rhyme_score) × (0.6 + 0.4 × coverage) )
```

   - 完整匹配（覆盖度 1、平仄全中、韵位一致）= 1.0；
   - 仅 1/5 句残句全中 = 0.8 × 0.68 = 0.544，且 `notes` 写明“残句：仅输入 1 句，格体共 5 句，缺失 4 句未按满足计分”。
5. **排序与输出**：候选按 `score` 降序、`variant_id` 升序排序，截取 `top_k`；返回 `ReverseMatchResult`（`input_lines`、`candidates[]`、`dataset_version`），可 `to_json()` 序列化。每条候选包含得分、命中句数、平仄命中数/总数、韵位一致性、`conflicts` 与 `notes`。

## 3. 夹具与验证

- `crates/metre-ext/tests/fixtures/ci_spectrum.json`：忆江南正体（5 句 27 字）+ 又一体双调（10 句 54 字）。
- `crates/metre-ext/tests/fixtures/ci_datapack.json`：覆盖夹具诗作用字的字音/韵部测试数据包。
- `crates/metre-ext/tests/ext_tests.rs`：15 项测试，覆盖正体合律、双调变格匹配、韵部不一致、平仄/平声韵错误、结构不符、未知词牌、对联正反例、曲骨架、逆配完整词/残句/错形/JSON 序列化。

```text
cargo test -p metre-ext   → 15 passed
cargo clippy --workspace --all-targets -- -D warnings → 通过
```

## 4. 已知边界与后续

- 词校验的读音消歧使用首读音（未做多音字路径搜索）；后续可把 `metre-core` 的路径搜索下沉到共享层，供诗/词共用。
- 对仗、领字、叠句、换韵/叶韵等词牌细则尚未在 `validate_ci` 中实现（谱库数据字段已预留 `leading`、`caesura`、`rhyme.type`）。
- 曲的语言与规则（入派三声、衬字、宫调）待获得授权底本后实现；当前明确返回不支持。
- 逆配当前按输入句序与格体句序前缀对齐（残句视为前 N 句）；任意句位缺失或乱序匹配可在后续扩展为带对齐的匹配算法。
