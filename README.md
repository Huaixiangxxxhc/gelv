# 格律（Gelv）

面向 Android 与 Windows 的诗词格律校验与古汉语资料检索工具。项目采用 Rust 共享规则内核 + Flutter 多端客户端 + 版本化数据包的 monorepo 结构：

- **离线优先**：格律校验、词谱检索、韵表查询、本地格律校对不依赖 AI 或网络；
- **多端一致**：Android 与 Windows 复用同一套 `crates/metre-core` 规则内核与数据格式；
- **AI 可选增强**：AI 助手采用 BYOK（用户自备 OpenAI 兼容供应商 Key）与 RAG 来源校验，不是事实来源的替代品；
- **数据可追溯**：数据源登记、许可审查与发布包校验均由仓库内脚本与门禁管理。

## 主要功能

- **格律校验**：用户可选择近体诗或词。近体诗覆盖五/七言绝句、律诗与平起/仄起、首句入韵/不入韵；词校验基于内置 806 词牌 / 2241 谱式。校验包含逐字平仄、押韵、粘对、孤平、三平尾与多音字路径。
- **韵脚与多音字**：校验页与 AI 本地格律校对均在韵脚处标注所属韵部；平仄异读的多音字给出“是多音字，请自行核查”提示，韵脚多音多韵时列出全部读音及对应韵部。
- **谱韵工具**：词谱检索、近体格律查看（五/七言 × 绝句/律诗 × 平起/仄起 × 首句入韵/不入韵）、平水韵 106 部查询、逆配候选、OpenCC 繁简转换。
- **资料检索**：诗词作品与典故检索；在线数据包带本地磁盘缓存（TTL 12 小时），过期缓存先返回并后台刷新，并发请求自动合并。
- **AI 助手**：RAG 检索内置词谱/韵表与在线诗词库/词典/典故；Prompt v5 按需引用可核验来源（不设固定引用条数），支持任意 OpenAI 兼容供应商、`/models` 模型列表拉取、可折叠思考过程与严格引用校验；本地格律校对不调用模型。
- **明确边界**：曲暂不支持（预留扩展接口，不输出合律判断）；iOS 当前不在发布范围（`deferred`）；AI 需用户自备 API Key；在线资料首次无缓存时需联网下载。

## 仓库结构

```text
.
├─ crates/                 # Rust 规则内核、扩展、FFI（metre-core / metre-ext / metre-ffi）
├─ packages/
│  ├─ contracts/           # core / ai JSON Schema 与样例
│  └─ secure-store/        # 平台安全存储抽象与实现
├─ apps/mobile/            # Flutter 客户端（Android / Windows / Web 验证；iOS 暂缓）
├─ data/                   # 数据源登记、许可审查、夹具与发布数据包
├─ tools/                  # 数据导入、索引、发布构建与校验脚本
├─ evals/                  # 词库与 AI 助手评测集
├─ release/scope.json      # 冻结的功能范围与不支持项（机器可读）
├─ scripts/                # 统一检查、一致性、无 mock 与发布门禁
├─ tests/                  # 跨端一致性测试集
├─ docs/                   # 架构、数据、AI、UX、安全与发布文档
└─ .github/workflows/      # CI 与平台构建矩阵
```

## 快速开始

环境要求：Node.js 24 + pnpm 10、Python 3.12+；核心与客户端开发另需 Rust stable、Flutter stable（客户端详见 `apps/README.md`）。完整安装与镜像配置见 [开发环境初始化](docs/dev-setup.md)。

```powershell
pnpm install
pnpm check          # structure / contracts / reports / data / secrets
pnpm check:toolchain
```

核心与客户端测试：

```powershell
cargo test --manifest-path crates/Cargo.toml

cd apps/mobile
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub --dart-define=GELV_PRODUCTION=true
```

Android / Windows / Web 构建示例（在 `apps/mobile` 下运行；需按目标平台准备工具链与 FFI 动态库）：

```powershell
flutter build apk --release --no-pub --target-platform android-arm64,android-x64 --dart-define=GELV_PRODUCTION=true --dart-define=GELV_FFI_LIB=libmetre_ffi.so
flutter build windows --release --no-pub --dart-define=GELV_PRODUCTION=true
flutter build web --release --no-pub --dart-define=GELV_PRODUCTION=true
```

发布与检查命令：

```powershell
pnpm check:production     # FFI 符号、mock 哨兵、生产构建无 mock 断言
node scripts/sync-scope.mjs --check
pnpm gate                 # 开发门禁
pnpm gate:release         # 发布门禁（需 dist/wave2 产物与校验和）
```

## 项目文档

| 文档 | 说明 |
| --- | --- |
| [功能矩阵](docs/release/functional-matrix.md) | 发布范围、支持/不支持项、AI 能力边界与平台状态 |
| [发布与回滚 Runbook](docs/release/runbook.md) | 发布步骤、灰度策略与回滚流程 |
| [回滚演练记录](docs/release/rollback-drill.md) | 回滚演练步骤与失败关闭验证 |
| [RAG 与 Prompt 工程](docs/ai/RAG与Prompt工程.md) | 语料构成、检索、Prompt v5、证据校验与多音字/韵脚输出 |
| [AI 协议文档](docs/ai/README.md) | 工具协议、证据引用、提示注入隔离与错误码 |
| [数据治理文档](docs/data/README.md) | 数据源登记、许可审查、导入与数据包发布规范 |
| [开发环境初始化](docs/dev-setup.md) | 新机器工具链安装、镜像与检查命令 |
| [安全隐私基线](docs/security/privacy-baseline.md) | API Key、日志脱敏、数据边界与权限说明 |
| [架构决策记录](docs/adr/0001-tech-selection-and-repo-layout.md) | 技术选型、FFI 契约与词/曲/逆配设计（ADR-0001～0003） |
| [UX 设计文档](docs/ux/core-flows.md) | 核心流程、信息架构与可访问性说明 |
| [集成记录说明](docs/integration/README.md) | 历史测试报告与验收流水账的归档说明 |

历史开发过程中的详细测试报告、真实模型评测证据与任务流水账已移至独立归档目录，不随仓库分发；当前仓库只保留产品源码、契约、治理文档与可自动执行的门禁。

## 数据来源与许可

- **内置数据**：词谱（`flystar233/chinese-poetry-analyzer`，README MIT，806 词牌 / 2241 谱式）、平水韵 106 部（10548 字）、OpenCC `ver.1.4.2` 官方简繁词典（Apache-2.0，57,875 条映射）。
- **在线数据**：诗词库（`michaelliao/shici.puppylab.org`，Apache-2.0）、典故库（`KaijieMo-kj/Ancient-Chinese-Allusion-Resource-Database`，README MIT）、词典（`yiyi-dictionary`，MIT）等；逐条登记与签字记录见 `data/sources/registry.json`、`data/sources/review.json` 及 [数据源与许可证登记说明](docs/data/数据源与许可证登记说明.md)。
- 在线数据源默认使用 jsDelivr 上的单文件 bundle，可用 `--dart-define=GELV_DATA_BASE_URL=<地址>` 覆盖；内置词谱/韵表离线可用。
- 第三方数据与词典的权利归原作者，使用与分发须遵守各自许可证；未通过许可审查的数据不得进入 `data/release/` 或安装包。代码仓库自身尚未声明开源许可证（`package.json` 为 `UNLICENSED`），对外开源发布前请由项目负责人确定代码 LICENSE。

## 贡献与安全

- 变更应通过 `pnpm check`、相关测试与 `pnpm gate`；发布相关变更需通过 `pnpm gate:release`。
- 不要在仓库、脚本或日志中写入 API Key、Cookie、私钥或本机绝对路径；AI Key 仅保存在系统安全存储中。
- 数据源或 Schema 变更先更新契约与测试，再修改实现，并在 PR 中说明许可影响。
