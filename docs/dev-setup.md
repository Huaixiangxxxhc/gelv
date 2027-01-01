# 开发环境初始化

本文档说明如何在新机器上准备本仓库所需工具链，并运行统一检查与测试命令。适用于 Windows（PowerShell 7）、macOS 与 Linux。

## 1. 环境要求

| 工具 | 版本要求 | 用途 | 是否必需 |
| --- | --- | --- | --- |
| Git | 2.x | 克隆仓库、提交 | 必需 |
| Node.js | 24.x | `scripts/check.mjs`、契约与前端工具 | 必需 |
| pnpm | 10.x | Workspace 依赖安装 | 必需 |
| Python | 3.12+ | 数据导入、索引与评测脚本 | 必需 |
| Rust（rustup / cargo） | stable | `crates/` 共享规则内核 | 核心开发必需 |
| Flutter SDK（含 Dart） | stable | `apps/` 多端客户端 | 客户端开发必需 |

## 2. 安装步骤

### 2.1 Git、Node.js、pnpm、Python

Windows（已安装 winget 时）：

```powershell
winget install --id Git.Git -e
winget install --id OpenJS.NodeJS.LTS -e
winget install --id Python.Python.3.13 -e
corepack enable
corepack prepare pnpm@10.11.0 --activate
```

如果系统已安装 Node.js 24，也可以直接：

```powershell
npm install -g pnpm@10.11.0
```

macOS（Homebrew）：

```bash
brew install git node pnpm python
```

Linux（以 Debian/Ubuntu 为例，建议使用 NodeSource 或版本管理器安装 Node 24）：

```bash
curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
sudo apt-get install -y nodejs python3 git
sudo corepack enable && sudo corepack prepare pnpm@10.11.0 --activate
```

### 2.2 Rust 工具链

Windows（PowerShell）：

```powershell
winget install --id Rustlang.Rustup -e
# 或直接运行官方安装器：
# https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe

rustup default stable
rustup component add rustfmt clippy
cargo --version
```

macOS / Linux：

```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
rustup component add rustfmt clippy
cargo --version
```

安装后若 `cargo` 不在 PATH，把 `%USERPROFILE%\.cargo\bin`（Windows）或 `$HOME/.cargo/bin` 加入 PATH，并重开终端。

#### 2.2.1 网络受阻时使用国内镜像（实测可用）

`rustup` 支持通过环境变量切换发行服务器。Windows PowerShell：

```powershell
$env:RUSTUP_DIST_SERVER = "https://mirrors.tuna.tsinghua.edu.cn/rustup"
$env:RUSTUP_UPDATE_ROOT = "https://mirrors.tuna.tsinghua.edu.cn/rustup/rustup"
rustup toolchain install stable --profile minimal
rustup component add rustfmt clippy
```

macOS / Linux：

```bash
export RUSTUP_DIST_SERVER="https://mirrors.tuna.tsinghua.edu.cn/rustup"
export RUSTUP_UPDATE_ROOT="https://mirrors.tuna.tsinghua.edu.cn/rustup/rustup"
rustup toolchain install stable --profile minimal
rustup component add rustfmt clippy
```

crates.io 依赖可用 rsproxy 稀疏镜像，写入 `%USERPROFILE%\.cargo\config.toml`（或 `~/.cargo/config.toml`）：

```toml
[source.crates-io]
replace-with = "rsproxy-sparse"

[source.rsproxy-sparse]
registry = "sparse+https://rsproxy.cn/index/"
```

#### 2.2.2 Windows：MSVC 链接器缺失与非 ASCII 路径

- 若出现 `linker link.exe not found`，说明未安装 Visual Studio C++ 生成工具：可安装 Build Tools，或改用 GNU 工具链：

```powershell
rustup toolchain install stable-x86_64-pc-windows-gnu --profile minimal
rustup default stable-x86_64-pc-windows-gnu
rustup component add rustfmt clippy
```

- GNU 工具链自带的 `ld` 不支持含中文的构建输出路径。工作区路径含非 ASCII 字符时，构建前设置纯 ASCII 的 `CARGO_TARGET_DIR`：

```powershell
$env:CARGO_TARGET_DIR = "$env:LOCALAPPDATA\Temp\gelv-target"
cargo test --manifest-path crates\Cargo.toml
```

  CI（Linux）不受此限制，无需设置。

### 2.3 Flutter SDK（客户端开发必需）

1. 按官方文档安装 Flutter SDK：<https://docs.flutter.dev/get-started/install>。
   网络受阻时可用国内镜像：从 `https://storage.flutter-io.cn/flutter_infra_release/releases/releases_windows.json` 获取版本清单与 SHA-256，下载稳定版 zip 后解压到自定义目录（例如 `%USERPROFILE%\flutter`）。
2. 把 `flutter/bin` 加入 PATH，并设置国内 pub/制品镜像环境变量：

```powershell
$env:PATH = "$env:USERPROFILE\flutter\bin;$env:PATH"
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
$env:FLUTTER_STORAGE_BASE_URL = "https://storage.flutter-io.cn"
```

3. 验证并安装所需平台工具：

```powershell
flutter --version
flutter doctor
dart --version
```

Android 端需要 Android SDK、JDK 17 与接受的许可；iOS 端需要 macOS + Xcode；桌面端按目标平台准备（Windows Desktop 需要 Visual Studio C++ 工具链与 Windows SDK）。平台宿主工程位于 `apps/mobile/android`、`ios`、`windows`。

### 2.4 在线数据源与 AI 配置（可选）

- 在线资料库默认使用 jsDelivr 上的公开单文件数据包，可通过 `--dart-define=GELV_DATA_BASE_URL=<地址>` 覆盖（地址以 `.json` 结尾按单文件 bundle 读取，否则按四文件目录读取）；离线时内置词谱/韵表仍可用，资料页使用本地磁盘缓存。
- AI 助手为 BYOK：在应用“设置”中填写任意 OpenAI 兼容供应商的 Base URL、模型名与 API Key（Key 保存于系统安全存储）。构建时也可用 `GELV_AI_BASE_URL` / `GELV_AI_MODEL` 指定默认值；不要把 API Key 写入仓库、脚本或日志。
- 生产构建（`--dart-define=GELV_PRODUCTION=true`）不允许 mock 适配器；`node scripts/check-production.mjs --require-artifact` 会做无 mock 断言。

## 3. 初始化仓库并运行检查

```powershell
git clone <仓库地址> 格律
cd 格律
pnpm install

# 查看工具链现状
pnpm check:toolchain

# 运行统一检查
pnpm check
```

### 3.0 通用构建路径建议

工具链可以安装在任意位置，通过 `PATH`、`RUSTUP_HOME`、`CARGO_HOME`、`PUB_CACHE`、`ANDROID_HOME`、`ANDROID_SDK_ROOT`、`JAVA_HOME` 等环境变量指定。Windows 上 Flutter/Android Gradle 对非 ASCII 路径支持不稳定，建议把仓库或构建联接放在纯 ASCII 路径下；本仓库不提供本机专用路径或构建垫片。

统一检查命令：

| 命令 | 检查内容 |
| --- | --- |
| `pnpm check` | 运行全部检查（structure / contracts / reports / data / secrets） |
| `pnpm check:structure` | 工程骨架与关键文件是否存在 |
| `pnpm check:contracts` | JSON Schema 编译与正反例校验 |
| `pnpm check:reports` | 核心引擎输出快照与报告契约校验 |
| `pnpm check:data` | 数据源登记与 `data/release/**` 许可门禁 |
| `pnpm check:secrets` | 明文密钥/私钥泄漏扫描 |
| `pnpm check:consistency` | 核心层快照与客户端资产一致性 |
| `pnpm check:production` | 生产无 mock 断言（含构建产物、FFI 6 符号） |
| `pnpm scope:sync` / `--check` | `release/scope.json` 与客户端功能矩阵同步/一致性校验 |
| `pnpm gate` / `pnpm gate:release` | 开发门禁 / 发布门禁（失败即阻断） |

测试命令：

```powershell
cargo test --manifest-path crates/Cargo.toml

cd apps/mobile
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub --dart-define=GELV_PRODUCTION=true
```

### 3.1 严格工具链模式

CI 或核心开发机上可开启严格模式：

```powershell
node scripts/toolchain.mjs --strict
node scripts/toolchain.mjs --strict --require-rust
node scripts/toolchain.mjs --strict --require-rust --require-flutter
node scripts/toolchain.mjs --json
```

如果某个工具安装在非标准位置，可先把它所在目录加入 PATH。

## 4. 常见问题

**`pnpm check:contracts` 报无法加载 ajv**：在仓库根目录运行 `pnpm install`。

**PowerShell 提示无法运行 `pnpm.ps1`**：使用 `pnpm.cmd`，或执行 `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`。

**`cargo` 命令找不到**：Rust 安装后需要重开终端；检查 `%USERPROFILE%\.cargo\bin` 是否在 PATH 中（`scripts/toolchain.mjs` 会自动探测该目录）。

**Windows 上 Flutter 找不到**：确认 `flutter/bin` 在 PATH 中，或把 SDK 解压到 `%LOCALAPPDATA%\Programs\flutter`（`scripts/toolchain.mjs` 会自动探测该目录）。

## 5. 文档对应关系

- 架构决策见 `docs/adr/`，产品范围与不支持项见 `docs/release/functional-matrix.md`。
- AI 工具协议与 RAG 设计见 `docs/ai/`，数据源登记与许可边界见 `docs/data/`，安全隐私基线见 `docs/security/`。
