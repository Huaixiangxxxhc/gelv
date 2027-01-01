# ADR-0001：技术选型与仓库布局

- 状态：已采纳
- 日期：2026-12-30
- 负责人：Codex（技术负责人）
- 关联任务：`CX-001`
- 依据：[功能矩阵](../release/functional-matrix.md)、[开发环境初始化](../dev-setup.md)

## 1. 背景

项目要同时交付 Android、iOS 与桌面端，并保证三端对同一输入、同一标准、同一数据包版本产生一致的格律判定。方案要求校验、识别、韵表查询在无 AI、无网络时独立工作；词谱、韵书、词典均以版本化数据包提供；AI 助手只是可选增强层，且所有事实必须带来源。

因此仓库需要同时容纳：

- 可被三端复用的规则内核与数据读取接口；
- 跨语言共享的数据契约与版本化数据包格式；
- 可重复执行的数据导入、索引与评测管线；
- 三端客户端应用与平台安全存储抽象；
- 统一、可在新环境复现的检查命令。

开发环境需要 Node.js 24、pnpm 10、Python 3.12+、Git，以及 Rust stable 与 Flutter stable。工具链可通过官方渠道或国内镜像安装，并通过环境变量配置路径；安装说明见 `docs/dev-setup.md`。本 ADR 据此确定底座形态与仓库布局。

## 2. 决策

### 2.1 单一 monorepo

采用单一 Git 仓库，按写入范围划分顶层目录，与任务清单的三方分工一一对应：

| 路径 | 归属 | 内容 |
| --- | --- | --- |
| `crates/**` | Codex | Rust 规则内核与数据格式（`metre-core`、`data-format`） |
| `packages/contracts/core/**` | Codex | 规则、报告、谱体、字音、数据集版本的核心 JSON Schema 与样例 |
| `packages/contracts/ai/**` | DSH | AI 工具调用协议、证据引用结构 |
| `data/**`、`tools/import/**`、`evals/**` | DSH | 数据源登记、导入适配器、夹具、索引与评测集 |
| `apps/**`、`packages/ui/**`、`packages/secure-store/**`、`docs/ux/**` | CC | 三端客户端、UI 组件、系统安全存储抽象与 UX 设计 |
| `.github/**`、根目录配置、`docs/adr/**`、`scripts/**` | Codex | 工程配置、CI、ADR 与统一检查命令 |

### 2.2 共享核心用 Rust

规则引擎、多音字路径求解、谱库/韵表读取、逆配算法放在 `crates/` 下，由三端通过 FFI 复用同一份实现。理由：

- 一套实现避免三端规则分叉，直接服务“三端一致性”验收项；
- 无 GC、可编译为静态库，适合移动端；
- 类型系统适合表达结构化规则与报告。

首个内核 crate 命名为 `metre-core`，数据格式 crate 为 `data-format`，具体拆分在 `CX-003`/`CX-004` 落地。

### 2.3 契约用 JSON Schema（draft 2020-12）

`packages/contracts/core/schemas/*.schema.json` 定义规则 DSL、校验报告、谱体、字音、数据集版本；`samples/` 提供成功、失败、待确认等样例，由 `samples/index.json` 声明期望结论。理由：

- 可读、可人工审查，适合先定契约再改实现；
- Node（ajv）、Python（jsonschema）、Rust 均可校验，跨语言成本低；
- 契约与样例一起纳入 `pnpm check` 门禁。

契约变更必须先更新 schema 与样例，再改实现（任务清单协作约束）。

### 2.4 三端客户端用 Flutter

客户端按方案推荐采用 Flutter，复用同一套 Dart UI 代码覆盖 Android、iOS 与桌面端；平台差异（安全存储、文件、分享）收敛到 `packages/secure-store/` 等薄适配层。

Flutter SDK 尚未安装到本机。`CC-002` 的代码骨架可以先按 Flutter 工程结构落地，但在运行 `flutter analyze` / `flutter test` 前必须按 `docs/dev-setup.md` 安装 SDK；未验证前不得声称“三端可启动”。

### 2.5 数据与 AI 编排用 Python 标准库优先

导入、规范化、索引与评测脚本放 `tools/`、`evals/`，优先使用 Python 标准库，避免为新脚本引入重依赖；只有确有需要时才在对应子目录声明独立依赖。数据发布必须经过许可门禁：未登记、未标记允许发布的数据不得进入 `data/release/**`。

### 2.6 统一检查命令

根 `package.json` 提供：

```text
pnpm check                  # 全部检查：structure / contracts / data / secrets
pnpm check:structure        # 工程骨架完整性
pnpm check:contracts        # JSON Schema 编译与样例校验
pnpm check:data             # 数据源登记与发布许可门禁
pnpm check:secrets          # 明文密钥泄漏扫描
pnpm check:toolchain        # 本机工具链报告
```

`scripts/check.mjs` 只依赖 Node；契约校验使用根 `devDependencies` 中的 `ajv` 与 `ajv-formats`。所有检查在尚不存在下游产物时给出 `SKIP` 而不是伪造通过。

## 3. 工具链基线

| 工具 | 最低要求 | 用途 | 本机现状（2026-12-30） |
| --- | --- | --- | --- |
| Node.js | 24.x（满足 Harness Mix 的 `>=24 <25`） | 统一检查脚本、契约工具 | 已安装 v24.19.0 |
| pnpm | 10.x | Workspace 包管理 | 已安装 10.11.0 |
| Python | 3.12+ | 数据导入与评测 | 已安装 3.14.7 |
| Git | 2.x | 版本控制 | 已安装 2.56.1 |
| Rust（cargo/rustc） | stable | 共享规则内核 | 1.101.0，`stable-x86_64-pc-windows-gnu`，含 rustfmt/clippy；crates 走 rsproxy 镜像 |
| Flutter / Dart | stable | 三端客户端 | 3.50.4 / Dart 3.14.4；安装于 `%USERPROFILE%\flutter`，`docs/dev-setup.md` 提供镜像安装步骤 |

> 注：Node 版本需与 Harness Mix 的 `engines` 区间 `>=22.19.0 <23 || >=24 <25` 保持兼容，当前取 Node 24 线。

## 4. 备选方案与取舍

| 备选 | 结论 | 原因 |
| --- | --- | --- |
| 用 TypeScript 实现共享核心 | 不采纳 | 三端原生复用需要 FFI；规则求解的性能与可移植性不如 Rust |
| 三端各写一套规则实现 | 不采纳 | 直接违背“三端一致”的发布门槛，维护成本随平台数增长 |
| 用 Protobuf/FlatBuffers 定义核心契约 | 暂不采纳 | JSON Schema 更易审查与生成样例；数据体积敏感时再在数据包层引入二进制编码 |
| 用 Electron 覆盖桌面 + 移动端 WebView | 不采纳 | 移动端体验与离线能力受限，方案已推荐 Flutter + Rust 共享核心 |
| 引入重型 Monorepo 编排器（Nx/Turbo） | 暂不采纳 | 当前阶段以 pnpm workspace + 原生脚本足够，避免过早抽象 |

## 5. 影响与后续

- 所有跨端契约以 `packages/contracts/core/schemas` 为唯一事实来源，报告必须记录所用数据集与规则版本。
- `CX-002` 负责落地契约与成功/失败/待确认三种报告样例；`CX-003`/`CX-004` 在 `crates/` 下实现内核并接入同一契约。
- CI（`.github/workflows/ci.yml`）先执行 Node 侧检查；`crates/Cargo.toml` 出现后自动追加 `cargo test`，Flutter 工程出现后再追加客户端检查。
- 任何新增顶层目录需先更新本 ADR 的布局表与 `scripts/check.mjs` 的结构检查。

## 6. Windows 上的两个实操注意点（2026-12-30 实测）

1. **MSVC 链接器缺失时改用 GNU 工具链**：本机没有 Visual Studio Build Tools 时，MSVC 目标会在链接阶段报 `linker link.exe not found`；安装 `stable-x86_64-pc-windows-gnu` 即可用自带链接器完成构建（`rustup default stable-x86_64-pc-windows-gnu`）。
2. **非 ASCII 工作区路径**：GNU 工具链的 `ld` 无法打开包含中文的路径。Windows + GNU 工具链构建前应设置纯 ASCII 的 `CARGO_TARGET_DIR`（例如 `%LOCALAPPDATA%\Temp\gelv-target`），或改用 MSVC 工具链。

3. **工具链路径**：工具链可安装在任意位置，通过 PATH 与 `CARGO_HOME`、`RUSTUP_HOME`、`PUB_CACHE`、`ANDROID_HOME`、`JAVA_HOME` 等环境变量指定；Windows 桌面构建需要 Visual Studio C++ 工具链与 Windows SDK。详见 `docs/dev-setup.md`。
