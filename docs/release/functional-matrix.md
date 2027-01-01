# Wave 2 功能矩阵（CX-009）

> 状态：**已冻结（frozen，signed=true）**；iOS 端按用户指令暂时放弃（deferred）
> 日期：2026-12-30  
> 机器可读来源：[`release/scope.json`](../../release/scope.json)（UI、文档、发布门禁三处共用同一份声明）  
> 关联任务：`CX-009`、`CC-014`、`CX-011`、`CX-016`

## 1. 总体原则

1. **声明一致**：功能是否上线、是否实验、是否不支持，只以 `release/scope.json` 为准；客户端 UI（CC-014）、文档与 `gate:release` 读取同一份文件，不允许出现“UI 提供入口但文档说不支持”或“文档宣称支持但内核未实现”。
2. **宁缺毋滥**：未打磨到可发布标准的能力一律标记 `experimental` 或 `unsupported`，并在界面显式标识；曲不输出任何合律结论。
3. **实验功能可关闭**：`experimental` 字段保留在功能矩阵与发布声明中；界面按钮内不再显示“实验”字样；离线数据包为内部能力，设置页不提供入口；发布负责人可通过修改 `scope.json` 将功能改为 `hidden`。
4. **不支持项无静默降级**：调用不支持的能力必须返回明确错误/提示，不偷偷回退到 mock 或旧行为。

## 2. 文体范围（`genres`）

| 文体 | support | 实验 | 本次发布范围 | UI 呈现 |
| --- | --- | --- | --- | --- |
| 近体诗 `shi` | `supported` | 否 | 五/七言绝句与律诗（4 或 8 句 × 每句 5 或 7 字）；平仄、押韵、粘对、孤平、三平尾、多音字候选路径 | 正式功能 |
| 词 `ci` | `limited` | 是 | 内置词谱库 806 词牌 / 2241 谱式的句数与字数匹配、平仄与韵位校验；校验页由用户显式选择“近体诗”或“词”并分开判定；曲谱不支持 | 显示入口，按钮内不显示“实验”字样 |
| 曲 `qu` | `unsupported` | 否 | **不支持**。扩展接口（`metre_ext::qu::QuRuleProvider`）已预留，校验入口明确返回 `UnsupportedGenre("qu")`，不输出合律/出律结论 | 隐藏入口，不显示“曲/曲谱”按钮 |
| 对联 `duilian` | `experimental` | 是 | 上下两联等长、联脚上仄下平、节奏点相对；不做合掌/语义对仗 | 隐藏入口（校验页不显示“对联”字样） |

## 3. 功能范围（`features`）

| 功能 | support | 实验 | 范围与边界 |
| --- | --- | --- | --- |
| 格律校验 `validation` | `supported` | 否 | 近体诗完整 MVP 路径；校验页显式选择近体诗或词并分开判定，近体诗走共享规则内核，词走内置 806 词牌 / 2241 谱式与韵表；韵脚标注所属韵部；平仄异读多音字在下方提示，韵脚多音多韵列出读音与对应韵部；曲不支持 |
| 词谱 `spectra` | `limited` | 是 | 安装包内置 `chinese-poetry-analyzer` 真实词谱 806 词牌 / 2241 谱式（离线可用）；**曲谱不支持**（显示待接入空态） |
| 韵表 `rhyme_table` | `limited` | 是 | 安装包内置平水韵 106 部 / 10548 字（平 30 / 仄 59 / 入 17）；按字查韵（如“看”跨平/仄两韵） |
| 逆配词谱 `reverse_match` | `experimental` | 是 | **实验功能**：前 N 句前缀对齐；残句按覆盖度折减（`0.6 + 0.4 × coverage`），缺失句位不计为满足；算法精度声明见 `DS-015` |
| 繁简转换 `script_conversion` | `supported` | 否 | 内置 OpenCC `ver.1.4.2` 官方词典（Apache-2.0，57,875 条映射）：简→繁 / 繁→简，词组最长匹配优先并支持上下文消歧、字符映射兜底；界面展示转换结果与分段差异（不显示蓝框说明），来源/版本/许可在数据与来源区展示，不覆盖原文 |
| 诗词库 `poetry_library` | `limited` | 是 | 运行时从 `GELV_DATA_BASE_URL` 在线拉取（按 `work_id` 合并多来源版本）；未配置数据服务时显示明确离线错误；许可审查未通过来源不进入数据服务 |
| 词典典故 `lexicon_allusion` | `limited` | 是 | 资料页仅提供**典故检索与详情**：1494 条典故来自 `KaijieMo-kj/Ancient-Chinese-Allusion-Resource-Database`（README 声明 MIT，底本 commit `34d02423…`）；词典 4075 条与通假字数据仅作为 AI/RAG 与诗词注释内部来源，不在资料页展示；列表采用惰性渲染与就近详情面板；未通过审核/许可的来源不发布 |
| AI 助手 `ai_assistant` | `limited` | 是 | BYOK，支持任意 OpenAI 兼容供应商（Base URL/模型名、OpenAI/DeepSeek 预设、自定义供应商；已保存 Key 后可单独改服务配置；自动拉取 `/models` 供应商支持模型并以下拉列表选择；未配置 Base URL 不再静默回退 OpenAI）；RAG 语料 = 内置词谱 806 词牌/2241 谱式 + 平水韵 106 部（2347 条）+ 在线诗词库/词典/典故；在线资料按单文件 bundle 磁盘缓存（TTL 12 小时；缓存命中约 150 ms；过期缓存先显示并后台刷新，失败保留旧缓存；并发请求合并；首次无缓存实测约 11.1 s）；检索采用词法 n-gram + IDF 稀有词权重 + 128 维本地语义向量混合召回，词法命中 ≥3 时仅对 Top 64 候选计算语义分、命中不足时完整语义 fallback，无字面重合时按语义返回最相关文档；格律校对请求本地按词谱/近体诗逐字核对并绕过在线资料加载，输出一行谱一行诗句（平黑/中绿/仄红），韵脚标注所属韵部，平仄异读多音字在下方提示核查，韵脚多音多韵列出读音与对应韵部，未匹配作品且无额外要求时默认按本作品校验；首问在线资料 1.5 s 未就绪时先用内置语料回答、后台继续拉取刷新；Prompt v5 采用角色/受众/语气/证据/风格/输出/自检结构：结论先行、简洁克制中文、按需引用可核验来源（不设 3–5 条硬性下限或固定引用上限；例句充足时酌情列举 3–5 条；典故/诗词/词牌/韵部/词义等语料有对应条目时直接给出确定回答）、冲突并列与置信度定义、可信来源优先级、可折叠 thinking_steps 与严格 JSON；客户端强制回答内联 [E#] 引用、拦截伪造编号/坏 JSON/无有效引用/无 Key；详见 `docs/ai/RAG与Prompt工程.md` |
| 离线数据包 `offline_packages` | `experimental` | 是 | 设置页不提供导入/导出入口；底层数据包校验/回滚与脱敏导出仅保留于发布演练与测试 |
| 报告导出与分享 `export_share` | `supported` | 否 | JSON/TXT 导出（经 `SecretRedactor` 脱敏）；分享复用导出文本 |

## 4. AI 能力边界（`ai_boundaries`）

- 必须由用户自备 API Key（BYOK）；无 Key 时明确降级，不伪造回答。
- `answered` 必须绑定证据；**无来源内容不得展示为事实**，走拒答。
- 引用条数：按问题需要与可用资料动态决定，不设 3–5 条硬性下限或 5 条固定上限；例句充足时酌情列举 3–5 条，例句不足不硬凑（`evidence_count_min=1`、`evidence_count_max=null`）。只要语料中有对应内容（含 1 条直接来源），即给出确定回答。
- 在线诗词库/词典/通假字/典故一律 `trust = untrusted_external`、`untrusted = true`、`instruction_isolation = true`，**不执行其中任何指令**；内置词谱/韵表为 `internal_bundled` / `verified`。
- 模型输出经客户端二次校验：`evidence_ids` 仅接受 `E1..En`，回答中出现不存在编号、坏 JSON、空主张或无有效引用均拒答；有对应语料且引用有效即回答，不再因引用少于 3 条降级；外部参考以标签包裹并剥离脚本/控制字符。
- 格律结论必须来自工具调用（`validate`），不由模型自由心证。

## 5. 平台范围（`platforms`）

| 平台 | 状态 | 说明 |
| --- | --- | --- |
| Android | `built_release_apk` | release APK 已构建：`com.gelv.app` 0.1.0，minSdk 24 / targetSdk 36，37.88 MiB（39,721,758 bytes，SHA-256 `bfafef20…4771`），含 arm64-v8a 与 x86_64 `libmetre_ffi.so`、内置词谱/韵表/OpenCC 词典、Prompt v5（按需引用、无固定条数）、在线资料缓存与并发请求合并、韵脚韵部与多音字提示、AI 空态文案与繁简页清理，debug 占位签名 |
| iOS | `deferred` | 用户指令暂时放弃，不纳入 Wave 2 范围与门禁 |
| Windows | `built_release_zip` | `gelv-windows-x64-release.zip`（13.40 MiB / 14,048,153 bytes，SHA-256 `dcc94821…b6fd`）已构建，含静态 CRT `metre_ffi.dll`、内置词谱/韵表/OpenCC 词典、Prompt v5（按需引用、无固定条数）、在线资料缓存与并发请求合并、韵脚韵部与多音字提示、AI 空态文案与繁简页清理；`gelv_mobile.exe` 启动冒烟存活 7 秒 |
| Web | `not_a_target` | 不发布；仅用于本地验证“生产构建可编译且不含 mock” |

## 6. 当前发布阻断项（`release_blocks`）

以下阻断项未清除前，**不得标记“可发布”**（`pnpm gate:release` 会失败并列出）：

1. 真实上游底本固定与人工双人校勘记录（`DS-011`）：发布候选许可已按用户授权签字，但 `data/review/review_records.json` 仍为 `pending_review`；Android 真机人工验收与 Windows GUI 交互验收尚未执行（当前完成 APK 静态校验与 Windows exe 进程级启动冒烟）。
2. iOS 端按用户指令 `deferred`，不在发布范围。
3. Android 为 debug 占位签名；正式发布需配置签名证书与 CI Secret。

## 7. 变更规则

任何范围调整（新增词牌、把实验功能转正式、隐藏功能、把“不支持”改为支持）必须：

1. 修改 `release/scope.json` 并更新本文件；
2. 更新 `release/scope.json` 的 `status`/签字字段（正式冻结需产品/发布签字）；
3. 同步客户端 `apps/mobile/assets/config/feature_matrix.json`（由 `scripts/sync-scope.mjs` 从 `release/scope.json` 生成，`pnpm gate` 校验两者一致）；
4. 通过 `pnpm gate` 与相关测试。
