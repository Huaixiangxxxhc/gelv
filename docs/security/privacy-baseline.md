# 安全、隐私与密钥管理基线（CX-013）

> 版本：1.0（Wave 2）  
> 日期：2026-12-30  
> 适用：Android / iOS / Windows 客户端（`apps/mobile`）、共享核心（`crates/**`）、数据包（`data/release/**`）

## 1. 数据最小化与用户数据

| 数据 | 是否采集/上传 | 存储位置 | 说明 |
| --- | --- | --- | --- |
| 用户输入的诗句/词句 | 否（默认仅本机内存/本地草稿） | 本机作品草稿 | 不上传、不用于训练；导出/分享需用户主动触发 |
| 校验报告 | 否 | 本机 | 导出 JSON/TXT 由用户触发，导出前经 `SecretRedactor` 脱敏 |
| 用户自备 API Key（BYOK） | 否 | **系统安全存储**（Android Keystore / iOS Keychain / Windows 凭据管理器） | 明文仅存在于内存输入框的一次性提交；不写入日志、导出、同步、崩溃报告 |
| 遥测/埋点 | 否（默认无遥测） | — | Wave 2 不启用任何遥测或崩溃上报；如后续启用需隐私评审 |
| AI 请求内容 | 仅当用户配置 Key 并主动发起 AI 请求时由客户端直连所选服务商 | 不经过项目服务器 | 当前为本地 mock 场景；真实接入时须在 UI 明示服务商与发送内容 |

**结论**：Wave 2 客户端默认零遥测、零账号、零云端同步；唯一的外部网络能力是“用户自备 Key 的 AI 请求”（当前为 mock），且必须由用户显式配置并触发。

## 2. API Key 与密钥管理

- 存储：仅进入系统安全存储。`packages/secure-store` 的公共接口不暴露明文 `read()`，只提供受控 `verify()`、指纹（`sha256:` 截断）与脱敏工具。
- 失败关闭：安全存储不可用（MethodChannel 缺失、平台不支持）时抛出 `SecureStoreUnavailableException`，**不降级为明文/内存/文件**。
- 日志：禁止 `print`/`debugPrint` 输出密钥或完整请求体；`apps/mobile/analysis_options.yaml` 保留 `avoid_print`。
- 导出/分享：`SecretRedactor` 在导出前按已知密钥列表执行替换（`[REDACTED]`）；导出 JSON/TXT 与分享文本均复用同一脱敏链路。
- UI：仅展示掩码与 `sha256:` 截断指纹；保存后清空输入框；不回显完整 Key。
- 崩溃日志：Wave 2 不接入第三方崩溃上报；若系统日志包含异常栈，异常消息不得拼接密钥（`SecureKeyStore` 的 `toString`/异常均不包含密钥）。

## 3. 权限说明（最小权限）

### Android

| 权限 | 用途 | 必要性 |
| --- | --- | --- |
| `android.permission.INTERNET` | 仅在用户配置 BYOK Key 后发起 AI 请求；核心校验/谱韵/词典/离线包全部离线可用 | 仅 AI 功能需要；清单中已注明用途 |

- 不申请存储权限：文件导入导出使用系统文件选择器（SAF）或应用私有目录。
- 不申请位置、通讯录、相机、麦克风、读取短信等权限。
- 备份策略：API Key 存在 Android Keystore 加密材料中，禁止参与 `android:allowBackup` 的云备份（应配置 `android:fullBackupContent`/`dataExtractionRules` 排除安全存储文件；原生实现须保持该约定）。

### iOS

- 不新增 `Info.plist` 敏感权限（无相机/定位/通讯录/相册权限描述）。
- API Key 存于 Keychain（`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，不同步 iCloud）。

### Windows

- 无额外系统权限申请；API Key 存于 Windows 凭据管理器（`CredWriteW`，当前用户作用域）。
- 导出文件保存位置由用户选择；默认仅写应用数据目录或用户选定目录。

## 4. 数据治理与许可

- 未获得明确许可证的数据不得进入 `data/release/**`；许可审查结论见 `data/sources/review.json` 与 `docs/data/许可逐条审查与底本清单.md`。
- `pending_human_review` 状态的数据只能作为发布候选（`release_status: candidate`），`gate:release` 要求人工签字与全部 `approved_for_release` 才允许标记可发布。
- 来源卡片必须展示 `source_id`、版本、许可；网页/抓取内容一律 `untrusted_external` 且 `instruction_isolation = true`，不执行其中指令。
- 用户名下的作品默认不用于训练；导出/分享为显式用户操作。

## 5. CI / 签名密钥与 Secret 管理

- 仓库**不存放**任何签名证书、keystore、私钥、API Key 或真实凭据；`.gitignore` 已忽略 `*.key`、`*.pem`、`.env*`、`keystore` 等。
- 签名材料通过 CI Secret 注入（GitHub Actions Secrets / 环境变量），命名约定：
  - `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`
  - `IOS_CERT_P12_BASE64`、`IOS_CERT_PASSWORD`、`IOS_PROVISION_PROFILE_BASE64`、`IOS_TEAM_ID`
  - `WINDOWS_CERT_PFX_BASE64`、`WINDOWS_CERT_PASSWORD`
- 签名占位：未配置 Secret 时 CI 产出**未签名**包并在产物名/记录中标注 `unsigned`；不得用自签证书冒充正式签名。
- Secret 轮换：每次发布前轮换 keystore/证书口令；泄露时立即吊销并按吊销流程处理。
- 密钥扫描：`pnpm check:secrets` / `node scripts/check.mjs --only secrets` 扫描全仓库文本文件（含 `.env.example` 例外），发现疑似明文 Key/私钥即失败；`pnpm gate`（含 `gate:release`）必须通过。

## 6. 依赖与许可证

- 客户端不使用第三方 Flutter 插件时零外部依赖；如引入官方插件（如 `file_selector`、`share_plus`、`material_ui`），必须在 `apps/README.md` 记录名称、版本、许可证与用途。
- 共享核心 Rust 依赖：`serde`、`serde_json`、`sha2`（MIT/Apache-2.0 兼容）。
- 契约校验工具依赖：`ajv`、`ajv-formats`（MIT）。

## 7. 当前未完成 / 待平台验证

| 项目 | 状态 |
| --- | --- |
| Android Keystore / iOS Keychain / Windows Credential Manager 真实读写 | 代码已提供（Kotlin / Swift / Dart FFI）；Windows 需本机 FFI 测试；Android/iOS 需真机验证 |
| 系统分享与文件选择 | 见 CC-011 / CC-016 记录 |
| 崩溃日志与遥测策略 | 不启用上报；如启用须先通过隐私评审 |
| 正式签名 | 需发布方提供证书与 CI Secret；当前仅占位 |
