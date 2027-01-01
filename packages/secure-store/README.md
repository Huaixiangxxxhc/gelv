# gelv_secure_store

跨平台 BYOK 密钥安全存储抽象，仅依赖 Flutter SDK。该包不把明文密钥暴露给 UI，只提供写入、删除、存在性、截断指纹、受控校验、脱敏和后端信息。

## 1. 公共 API

`SecureKeyStore` 提供：

- `write(secret)`、`delete()`、`exists()`。
- `fingerprint()`：返回 `sha256:` 截断指纹，不返回密钥。
- `verify(validator)`：仅供内部校验的回调接口，只返回布尔结果；回调不得记录或转存密钥。
- `redact(text)`、`containsSecret(text)`：在存储实现内部读取密钥并对文本脱敏。
- `backendInfo()`：返回后端名称、平台与可用状态，不包含密钥。

接口刻意不提供公开的 `read()`。

`createPlatformSecureStore()` 按平台选择真实后端；`MethodChannelSecureStore` 使用固定通道 `gelv/secure_store`；`InMemorySecureStore` 明确标注为测试专用，不得在生产依赖注入中使用。

生产模式（`--dart-define=GELV_PRODUCTION=true`）下构造 `InMemorySecureStore` 会抛 `StateError` 失败关闭；测试入口需显式设置 `InMemorySecureStore.allowInMemoryForTests = true` 才能注入。

## 2. Channel 约定

所有调用参数均为 `Map`，至少包含 `keyId`：

| 方法 | 参数 | 返回 | 用途 |
| --- | --- | --- | --- |
| `write` | `keyId`, `value` | `null` | 写入系统安全存储 |
| `read` | `keyId` | `String?` | 仅由 Dart 包内部校验/指纹/脱敏调用 |
| `delete` | `keyId` | `null` | 删除条目 |
| `exists` | `keyId` | `bool` | 是否存在 |
| `backendInfo` | 无 | `{backendId, displayName, platform, isAvailable, details?}` | 后端信息 |

`read` 不得作为独立业务 API 暴露给页面。任何日志、错误详情和调试输出均不得记录 `value` 或 `read` 返回值。

- `MissingPluginException` 映射为 `SecureStoreUnavailableException`。
- `PlatformException` 映射为固定文案的 `SecureStoreOperationException`，不回显平台错误中的敏感详情。
- 通道不可用、后端不可用或平台实现异常时必须失败关闭，绝不能回退到偏好设置、文件、数据库或进程内存。

## 3. 平台实现

| 平台 | 当前实现 | 关键要求 |
| --- | --- | --- |
| Android | Kotlin `MainActivity` + Android Keystore AES/GCM | SharedPreferences 仅保存 IV 与密文；应用 `allowBackup=false`；明文不落盘 |
| iOS | Swift `AppDelegate` + Security Keychain | `kSecClassGenericPassword`、`ThisDeviceOnly`、`Synchronizable=false` |
| Windows | 纯 Dart FFI `WindowsCredentialSecureStore` | `advapi32.dll` 的 `CredWriteW/CredReadW/CredDeleteW/CredFree`，目标名使用 `gelv.secure_store:` 前缀 |
| macOS / Linux / 其他 | `UnavailableSecureStore` | 当前一律失败关闭并抛 `SecureStoreUnavailableException`，等待后续受评审的系统密钥环实现 |

权限原则：

- 仅申请当前应用账号和当前用户可访问的最小范围。
- 不跨应用共享条目；不使用全局可读文件或环境变量。
- 删除操作必须删除所有相关条目并清理内存临时引用。
- 卸载语义以平台为准；产品安全说明必须明确“卸载后不可恢复”，不得承诺云端找回。

## 4. 威胁模型

已覆盖：

- 防止密钥进入 UI 状态、页面文本、日志、异常文本、导出 JSON、同步数据与普通应用备份。
- 防止原生通道缺失时静默降级到明文或内存存储。
- 防止误把完整密钥渲染到页面；UI 只显示掩码与截断 SHA-256 指纹。
- 防止脱敏时短 secret 抢先替换导致长 secret 残留；`SecretRedactor` 按长度降序处理。

不在本包范围内：

- 已取得系统用户权限、调试权限或内存读取能力的攻击者。
- 操作系统安全存储本身的实现漏洞。
- 用户主动把密钥粘贴到其他应用。
- 模型服务商的密钥保管、计费和隐私条款。

## 5. 当前验证边界

已用 Flutter/Dart 单元与真实平台测试验证：

- `SecretRedactor` 的重叠密钥脱敏与 `containsSecret`。
- 纯 Dart SHA-256 截断指纹及标准测试向量。
- `InMemorySecureStore` 保存、验证、指纹、脱敏、删除与 `toString` 不泄漏。
- `MethodChannelSecureStore` 的成功 channel 流程与 channel 缺失失败关闭。
- Windows 本机真实 FFI 生命周期：写入 → 存在 → 验证 → 指纹 → 脱敏 → 删除 → 不存在，并在测试 `finally` 中清理测试凭据。
- `createPlatformSecureStore()` 在 Windows 返回 `WindowsCredentialSecureStore`；channel 缺失和未支持平台均失败关闭。

尚未验证：

- Android 原生 Kotlin 代码已落地，但本机无 Android SDK，未编译 APK 或执行真机 Keystore 生命周期、应用升级/卸载与备份排除验证。
- iOS Swift Keychain 代码已落地，但本机非 macOS，未在 Xcode 编译或执行真机 Keychain 锁定/解锁与重装验证。
- Windows FFI 已在本机验证实现逻辑；尚未验证 Windows 安装包构建、凭据管理器 UI 展示、企业策略禁用和重启后读取。
- macOS Keychain 与 Linux libsecret 当前为失败关闭占位实现，不是已完成的原生安全存储。
