# 客户端应用

## 目录结构

```text
apps/
├─ README.md
└─ mobile/
   ├─ android/                  # com.gelv.app，minSdk 24，仅 INTERNET（BYOK AI）
   ├─ ios/                      # 显示名“格律”，Keychain 安全存储
   ├─ windows/                  # Flutter 默认 runner + metre_ffi.dll 安装规则
   ├─ web/                      # 非发布目标，仅用于生产无 mock 构建验证
   ├─ assets/
   │  ├─ config/feature_matrix.json      # 与 release/scope.json 字节一致
   │  ├─ data/poetry_datapack.json       # 与 metre-core 夹具字节一致
   │  └─ mock/
   │     ├─ engine/            # 7 份与 Rust 引擎快照字节一致的真实报告
   │     ├─ ci_spectrum.json   # 忆江南正体/双调真实夹具
   │     ├─ rhyme_ping_shui_106.json
   │     ├─ reverse_match_samples.json
   │     ├─ script_mapping.json
   │     ├─ index/             # DS-007 诗词、词典、典故与清单夹具
   │     ├─ ai/                # DS-006 grounded/refusal/evidence/tool 样例
   │     ├─ packages/          # 数据包目录与多版本元数据
   │     └─ validation-report.*.json
   ├─ dist/ffi/windows-x64/    # 本机产出的 metre_ffi.dll 与 sha256 清单
   ├─ lib/
   │  ├─ core/                 # AppConfig、FeatureMatrix、适配器接口/工厂、FFI、runtime
   │  ├─ theme/                # Material 3 主题与状态色
   │  ├─ models/               # 纯 Dart 契约模型与解析器
   │  ├─ mock/                 # 校验、AI、谱韵、资料 mock 适配器（带哨兵与生产守卫）
   │  ├─ navigation/           # NavigationBar / NavigationRail 自适应导航壳
   │  ├─ services/             # ShareService、FilePickerService 抽象与真实插件封装
   │  ├─ widgets/              # 空态、加载、错误、功能徽标与通用页面组件
   │  └─ features/             # 校验/导出、谱韵、资料、AI、设置、离线数据包
   ├─ tool/
   │  ├─ package_ffi.mjs       # Windows/Android/iOS 动态库打包与清单生成
   │  └─ README.md
   ├─ test/                    # 单元、widget、契约、FFI、一致性与无障碍测试
   ├─ pubspec.yaml
   └─ analysis_options.yaml
packages/
└─ secure-store/               # 平台安全存储抽象、真实实现、失败关闭与脱敏器
```

## 运行方式

环境要求：Flutter >= 3.47.0（`material_ui 1.14.0` 约束；本机验证版本 3.50.4 / Dart 3.14.4）。

```powershell
cd apps/mobile
flutter pub get
flutter run -d <device-id>
```

平台宿主已生成：`android/`、`ios/`、`windows/`。`web/` 仅用于本地生产构建与无 mock 检查，不是发布目标；`macos/`、`linux/` 尚未生成。

- Windows 桌面运行需要 Visual Studio 的 C++ 桌面开发工具链，并需要启用符号链接支持（或开发者模式）供 Flutter 插件构建使用。
- Android 构建需要 Android SDK；`flutter build apk` 尚未在本机执行。
- iOS 构建需要 macOS 与 Xcode；`flutter build ipa` 尚未在本机执行。

静态检查与测试：

```powershell
flutter analyze
flutter test
dart format --output=none --set-exit-if-changed lib test
```

生产模式与无 mock 断言：

```powershell
flutter test --dart-define=GELV_PRODUCTION=true --dart-define=GELV_FFI_LIB=<abs-path-to-metre_ffi.dll>
flutter build web --release --dart-define=GELV_PRODUCTION=true
node ..\..\scripts\check-production.mjs --require-artifact
```

## 当前验证状态与风险

### 已执行验证（2026-12-30）

- `flutter pub get` 成功。
- `flutter analyze`：`No issues found!`，0 issue。
- 默认 `flutter test`：81 项通过、1 项按条件跳过（共 82 项）；跳过项仅在未提供 `--dart-define=GELV_FFI_LIB=...` 时出现。
- 生产模式 `flutter test --dart-define=GELV_PRODUCTION=true --dart-define=GELV_FFI_LIB=<repo>/apps/mobile/dist/ffi/windows-x64/metre_ffi.dll`：全部通过（库路径按本机实际位置替换）。
- `dart format --output=none --set-exit-if-changed lib test`：0 改动。
- `packages/secure-store`：`flutter analyze` 0 issue；`flutter test` 7 项全部通过；`dart format` 0 改动。Windows 真实 Credential Manager FFI 生命周期测试通过，并在 `finally` 清理测试凭据。
- Windows DLL 打包：`node tool/package_ffi.mjs --platform windows` 成功；产物 `dist/ffi/windows-x64/metre_ffi.dll`（1,922,312 bytes，SHA-256 `27d561efd6ffeea1fd9d011b5edafc368f8f7ec4d2f3d5cc3910f3d71030c48b`）及 `manifest.json`，并同步到 `windows/runner/metre_ffi.dll`。
- Web 生产构建：`flutter build web --release --dart-define=GELV_PRODUCTION=true` 成功；`build/web/main.dart.js` 为 2,799,506 bytes（约 2734 KB），**不含** `GELV_MOCK_SENTINEL_7f3c`；`node scripts/check-production.mjs --require-artifact` 全部通过。默认 demo Web 构建单独扫描时包含该哨兵，证明哨兵在非生产构建中未成为死代码。
- 一致性校验：`node scripts/check-consistency.mjs` 7/7 通过，`apps/mobile/assets/mock/engine` 与核心快照逐字节一致；`node scripts/sync-scope.mjs --check` 通过；`node scripts/check.mjs --only contracts,secrets` 21 项通过，未发现明文密钥样例。

### 测试覆盖摘要

- CC-008/015：7 条固定用例在 390×844 与 1280×800 下结果一致；Ctrl/Cmd+1..5、Tab、Space/Enter、Esc；谱韵/资料详情、AI/设置/数据包在 200% 文本缩放下无溢出；实验徽标、禁用曲入口、逆配得分条、来源卡片与离线开关语义均有覆盖。
- CC-010：Android Keystore AES/GCM、iOS Keychain、Windows Credential Manager FFI；channel 不可用时失败关闭；内存实现仅为测试注入。
- CC-011：`file_selector`、`share_plus` 封装真实文件选择与分享，并保留取消、权限失败与剪贴板降级路径；导出/分享文本经 `SecretRedactor`。
- CC-012：`FfiValidationAdapter` 绑定 6 个 `metre_ffi` 导出函数，通过真实 Windows DLL 验证 pass/pending、空文本错误、坏数据包、缺库/坏库失败关闭；`GELV_PRODUCTION=true` 时工厂返回 FFI 适配器，mock 构造抛 `StateError`。
- CC-014：`FeatureMatrix` 在启动时读取 `assets/config/feature_matrix.json`；曲入口与曲谱禁用并显示“不支持”，实验功能显示“实验”徽标，繁简页保留“28 组本地映射，非完整 OpenCC”说明。
- CC-017：已迁移到官方 `material_ui`（1.14.0，BSD-3-Clause），`analysis_options.yaml` 的 `deprecated_member_use` 忽略已移除，analyze 与全部测试保持通过。其他直接依赖：`file_selector 1.1.0`（BSD-3-Clause）、`share_plus 13.3.1`（BSD-3-Clause）、`ffi 2.2.0`（BSD-3-Clause）。

### 尚未验证与遗留风险

- 本机无 Android SDK，未构建 APK，未在真机/模拟器运行；Android Keystore 与原生分享、文件选择仅完成源码与测试桩验证。
- 本机无 Visual Studio C++ 工具链，未执行 `flutter build windows`；Windows runner 未产出可执行安装包。`flutter pub add` 期间曾提示插件构建需要符号链接支持（开发者模式），实际桌面构建前需开启。
- 本机非 macOS，未用 Xcode 编译 iOS 工程；Swift Keychain 与 iOS 插件未在真机验证。
- Android arm64 与 iOS arm64 的 `metre_ffi` 动态库未在本机生成，需由 CI 平台矩阵执行 `tool/package_ffi.mjs` 对应分支；当前只有 Windows x64 产物经过真实测试。
- macOS Keychain 与 Linux libsecret 安全存储仍为失败关闭占位实现，等待受评审的原生实现。
- Windows Credential Manager 的安装包升级、卸载清理、企业策略禁用、重启后读取与凭据管理器 UI 展示未验证。
- 系统分享面板与文件选择器仅通过封装与 fake 注入测试，真实平台取消、权限拒绝与路径行为需真机补验。
- 数据底本授权、人工校勘复核与发布签字仍未完成（见 `release/scope.json` 与 `docs/release/functional-matrix.md`）；客户端 mock/夹具数据不得视为正式发布数据。
