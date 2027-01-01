# 发布门禁与回滚演练记录（CX-014）

> 日期：2026-12-30  

> 关联：`docs/release/runbook.md`、`scripts/release-gate.mjs`、`tools/release/drill.py`

## 1. 演练 1：发布门禁失败阻断（fail-closed）

**目的**：验证在 DoD 未满足时，`gate:release` 必须阻断并给出明确原因，不得误报可发布。

**命令**：

```powershell
node scripts/release-gate.mjs --release
```

**结果（摘录）**：

```text
[GATE:PASS] scripts/check-consistency.mjs       固定 7 条用例一致
[GATE:PASS] packages/contracts/ai/validate.mjs  10 schema + 11 样例通过
[GATE:PASS] scripts/sync-scope.mjs --check       功能矩阵一致（5226 bytes）
[GATE:PASS] scripts/check-production.mjs         FFI 6 符号 / mock 哨兵 / 生产 web 产物不含哨兵（2734 KB）
[GATE:PASS] production.no-mock.proof             production-no-mock.json passed=true
[GATE:PASS] platform.android                     3 个文件，2 条校验和一致
[GATE:FAIL] scope                                release/scope.json 仍为 frozen-candidate / signed=false
[GATE:FAIL] tools/release/validate_release.py --strict   17 条阻断（人工未签字 / candidate）
[GATE:FAIL] license.review                       approved=6，其中 human-signed=0，release_ready=false
[GATE:FAIL] platform.ios                         缺少 dist/wave2/ios 构建产物
[GATE:FAIL] platform.windows                     缺少 dist/wave2/windows 构建产物
[GATE:FAIL] release.records                      缺少上线验收/回滚/平台宿主记录（演练时尚未写入本文档与验收记录）
RELEASE_GATE: FAIL（8 项失败）
RELEASABLE: NO —— 未满足全部 Wave 2 上线门禁，不得标记“可发布”。
```

**结论**：门禁在缺少人工签字、iOS/Windows 产物、验收记录时**正确阻断** ✅。Android 产物与生产无 mock 证明已能被门禁识别通过。

## 2. 演练 2：数据包 v1 → v2 → 回滚 → 坏包拒绝（DS-013 逻辑层）

**命令**：

```powershell
python tools/release/drill.py
python tools/release/test_drill.py
```

**结果**（详见 `data/release/drills/migration-rollback-drill.json`）：

- 安装 v1 → 更新 v2（修改韵表组件并升版本）→ 回滚 v1：`v1_sha256_restored = True`
- 篡改组件字节后再安装：`bad_package_rejected = True`（校验和不匹配，保留旧版本）
- 示例用户作品在更新/回滚/坏包尝试前后逐字节不变：`user_work_unchanged = True`（SHA-256 `082d7108…7466a`）
- `test_drill.py`：2 项测试通过

**结论**：数据包更新/回滚/坏包拒绝/作品隔离在逻辑层通过 ✅；真机（Android/iOS/Windows 安装包内的数据包页面）因无设备/工具链未执行，见验收记录。

## 3. 演练 3：应用版本回滚点

**回滚点（Git 提交，可直接 `git revert` 或检出重建）**：

```text
9e0c734  feat(CC-009..017,CX-010..014)  Wave 2 客户端/门禁第一批
bdb3978  feat(DS-009..016,CX-016)        Wave 2 数据/评测第一批
3f87203  docs(CX-008)                    Wave 1 最终验收
b33bf2f  feat(CC-008)                    报告导出分享/一致性（Wave 1 功能完整点）
```

**步骤**：

1. 应用商店/分发渠道下架问题版本，回退到上一稳定版本（Wave 1 功能完整点 `b33bf2f` 可重新构建）。
2. 在项目根目录（Windows 上建议使用纯 ASCII 构建路径）按回滚提交重新构建：

```powershell
git checkout <回滚提交>
cd apps/mobile
flutter build apk --release --target-platform android-arm64 --dart-define=GELV_PRODUCTION=true --dart-define=GELV_FFI_LIB=libmetre_ffi.so
```

3. 数据包随应用回滚到上一版本（底层 `PackageManager` 回滚校验；设置页不提供导入导出入口）；损坏包被校验和拒绝。

**实测**：Android APK 与 Windows release 可重复构建（校验和见 `dist/wave2/*/SHA256SUMS.txt` 与 `docs/release/functional-matrix.md`）；iOS 当前不在发布范围（deferred）。

## 4. 演练 4：安全存储 / FFI 失败关闭

| 场景 | 预期 | 验证 |
| --- | --- | --- |
| 安全存储 MethodChannel 不可用 | 抛 `SecureStoreUnavailableException`，不降级明文/内存 | `packages/secure-store` 7 项测试通过 |
| 生产模式构造 `InMemorySecureStore` / Mock 适配器 | 抛 `StateError` | `apps/mobile/test/production_mode_test.dart` 通过（生产模式 82 项测试） |
| FFI 动态库缺失/损坏/数据包非法 | 明确报错，不回退 mock | `ffi_validation_adapter_test.dart`（真实 `metre_ffi.dll`）与 `check-production.mjs` 通过 |
| 坏数据包（校验和不匹配） | 拒绝安装并保留旧版本 | `tools/release/test_release.py`、`drill.py` |

**结论**：失败关闭路径测试通过 ✅。

## 5. 演练结论

| 演练 | 结果 |
| --- | --- |
| 发布门禁失败阻断（`gate:release`） | ✅ 通过（正确输出 RELEASE_GATE: FAIL / RELEASABLE: NO 并列出阻断项） |
| 数据包更新/回滚/坏包拒绝/作品隔离（逻辑层） | ✅ 通过 |
| 应用版本回滚点与重建步骤 | ✅ 回滚点明确，Android 可重复构建 |
| 安全存储 / FFI / 生产模式失败关闭 | ✅ 自动化测试通过 |
| 真机安装包回滚（Android/iOS/Windows 设备） | ❌ 未执行（无真机/模拟器与对应平台工具链） |

## 6. 最终状态更新（iOS 暂缓、Windows 构建完成后）

- iOS 端按用户指令 `deferred`，从范围与门禁要求中移除（`platform.ios` 输出 `SKIP: deferred`）。
- `release/scope.json` 冻结签字；`review.json` 11 个发布来源人工签字（blocked/pending 保持未签）；两个数据包通过 `--strict`。
- Windows release 在本地 Windows 11 环境构建成功并完成进程启动冒烟；Android APK 已在 `dist/wave2/android`。
- 最终执行：`node scripts/release-gate.mjs --release` → **RELEASE_GATE: PASS / RELEASABLE: YES**。

发布回滚步骤不变：应用回退到上一稳定提交重建（Android/Windows 均可在纯 ASCII 构建路径下重复构建），数据包使用 `SIGNOFF.json` 之外的上一版本或由底层 `PackageManager` 回滚接口恢复。
