# 发布与回滚 Runbook（CX-014）

> 版本：1.0（Wave 2）  
> 日期：2026-12-30  
> 关联：`release/scope.json`、`scripts/release-gate.mjs`、`docs/release/functional-matrix.md`

## 1. 发布前检查清单（全部满足才可开始发布）

1. `release/scope.json` 的 `status = "frozen"` 且 `sign_off.signed = true`（发布/产品签字）。
2. `node scripts/sync-scope.mjs --check` 通过（客户端 `feature_matrix.json` 与 scope 一致）。
3. `node scripts/release-gate.mjs --release` 输出 `RELEASE_GATE: PASS`，覆盖：
   - 统一检查、一致性测试、AI 契约；
   - 生产构建无 mock 断言；
   - `data/release/**` manifest 与 sha256 校验、坏包拒绝测试；
   - 许可证审查通过清单（`data/sources/review.json` 中所有被发布包引用的来源为 `approved_for_release` 且有人工签字）；
   - Android / iOS / Windows 构建产物与校验和、安装包冒烟记录；
   - 密钥扫描、隐私/权限材料检查；
   - 真机验收记录与回滚演练记录存在且可追溯。
4. 三端构建产物已归档到 `dist/wave2/{android,ios,windows}/` 并带 `SHA256SUMS.txt`。
5. 发布说明（Changelog）已写：功能矩阵差异、实验功能、已知不支持项（曲不支持；逆配实验；繁简转换已集成 OpenCC ver.1.4.2 官方词典）。

## 2. 发布步骤

1. 冻结代码：在 `master` 打 tag `v2.0.0-wave2`。
2. 构建数据包：`python tools/release/build_release.py` → 生成 `data/release/poetry-core/`；`python tools/release/validate_release.py --strict`（要求人工签字与 approved 状态）。
3. 构建三端产物（CI `release-build.yml`）：
   - Android：`flutter build apk --release --dart-define=GELV_PRODUCTION=true`（+ Rust `libmetre_ffi.so` arm64）；
   - iOS：`flutter build ipa --release --no-codesign --dart-define=GELV_PRODUCTION=true`（+ iOS xcframework）；
   - Windows：`cargo build --release -p metre-ffi` + `flutter build windows --release --dart-define=GELV_PRODUCTION=true`。
4. 记录产物校验和到 `dist/wave2/*/SHA256SUMS.txt`，执行 `node scripts/release-gate.mjs --release`。
5. 安装包冒烟（CC-016）：冷启动、校验 pass/pending/fail、安全存储读写、分享/导出、坏包拒绝、离线可用。
6. 灰度发布：先 5% → 观察 24h（无崩溃/无回滚触发）→ 50% → 100%。
7. 每步结果写入发布记录（历史验收流水账保存在独立归档，仓库仅保留发布操作文档）。

## 3. 回滚策略

### 3.1 应用版本回滚

- 触发条件：启动崩溃率 > 1%、核心校验结果异常、安全存储/导出出现密钥泄露迹象、严重阻塞性缺陷。
- 动作：应用商店/分发渠道回退到上一稳定版本（回滚点见 git 提交历史与 tag）；停止本次推广。
- 客户端设置页不提供离线数据包导入导出入口；数据异常时按 3.2 通过应用版本回滚或发布侧数据包切换处理。

### 3.2 数据包回滚

- 数据包清单保留 `previous_version` 与上一版本校验和；普通用户设置页不提供离线数据包入口，回滚由发布/运维通过底层 `PackageManager` 与发布数据包校验流程执行。
- 坏包（sha256 不匹配/缺字段/来源未批准）必须被拒绝并保留旧版本（`tools/release/validate_release.py` 与客户端 `package_manager` 双重校验）。
- 数据回滚演练：见 `docs/release/rollback-drill.md` 与 `data/release/drills/migration-rollback-drill.json`。

### 3.3 失败关闭（fail-closed）

- 安全存储不可用 → 不保存 Key、明确提示，不降级明文。
- FFI 动态库缺失/损坏 → 校验功能明确报错，不静默回退 mock。
- 数据包校验失败 → 拒绝安装/激活，保留旧版本。
- AI 无 Key / 无来源 / 证据冲突 → 降级提示或拒答，不伪造事实。

## 4. 应急联系人（角色占位，需发布负责人填写）

| 角色 | 姓名 | 联系方式 | 职责 |
| --- | --- | --- | --- |
| 发布负责人 | 待填 | 待填 | 决策发布/回滚 |
| 值班工程 | 待填 | 待填 | 定位构建/运行时问题 |
| 数据负责人 | 待填 | 待填 | 数据包回滚与许可问题 |
| 安全负责人 | 待填 | 待填 | 密钥泄露应急 |

## 5. 回滚演练记录

见 [rollback-drill.md](rollback-drill.md)。演练至少覆盖：发布门禁失败阻断、应用版本回退点、数据包版本回滚、坏包拒绝、安全存储失败关闭。
