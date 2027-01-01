#!/usr/bin/env node
/**
 * 发布门禁（CX-007 / CX-011）。
 *
 * 两种模式：
 *   node scripts/release-gate.mjs            # 开发门禁（结构/契约/一致性/AI/来源/生产无 mock 静态断言/范围同步）
 *   node scripts/release-gate.mjs --release  # Wave 2 上线门禁（额外强制：scope 冻结签字、生产构建产物无 mock、
 *                                            # data/release 严格校验与人工许可签字、三端产物+校验和、验收/回滚记录）
 *
 * `--release` 任何一项不满足即输出 RELEASE_GATE: FAIL 与 RELEASABLE: NO（DoD：未满足任一项不得标记可发布）。
 *
 * 可选参数：`--artifacts-dir <dir>`（默认 `dist/wave2`）。
 */
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const RELEASE = args.includes('--release');
const artifactsIdx = args.indexOf('--artifacts-dir');
const ARTIFACTS_DIR = path.resolve(
  ROOT,
  artifactsIdx >= 0 ? args[artifactsIdx + 1] ?? 'dist/wave2' : 'dist/wave2',
);

let gateFailures = 0;
function ok(name, detail) {
  console.log(`[GATE:PASS] ${name}${detail ? ` - ${detail}` : ''}`);
}
function bad(name, detail) {
  gateFailures += 1;
  console.log(`[GATE:FAIL] ${name}${detail ? ` - ${detail}` : ''}`);
}
function skip(name, detail) {
  console.log(`[GATE:SKIP] ${name}${detail ? ` - ${detail}` : ''}`);
}
function requireRelease(name, detail) {
  if (RELEASE) bad(name, detail);
  else skip(name, `${detail}（仅 --release 强制）`);
}

function runTool(label, command, commandArgs = [], optional = false) {
  const result = spawnSync(command, commandArgs, {
    cwd: ROOT,
    encoding: 'utf8',
    maxBuffer: 32 * 1024 * 1024,
  });
  if (result.error) {
    if (optional) skip(label, `无法执行：${result.error.message}`);
    else bad(label, `无法执行：${result.error.message}`);
    return false;
  }
  const output = `${result.stdout || ''}${result.stderr || ''}`.trim();
  const tail = output.split(/\r?\n/).filter((l) => l.trim()).slice(-3).join(' | ');
  if (result.status === 0) {
    ok(label, tail);
    return true;
  }
  bad(label, tail || `退出码 ${result.status}`);
  if (output) console.log(output);
  return false;
}
const runNode = (script, extra = [], optional = false) =>
  runTool(script, process.execPath, [path.join(ROOT, script), ...extra], optional);
const runPython = (script, extra = [], optional = true) => {
  const candidates = process.platform === 'win32'
    ? [path.join(process.env.LOCALAPPDATA || '', 'Python', 'bin', 'python.exe'), 'python', 'python3']
    : ['python3', 'python'];
  for (const py of candidates) {
    const probe = spawnSync(py, ['--version'], { encoding: 'utf8' });
    if (probe.status === 0) {
      return runTool(`${script} ${extra.join(' ')}`.trim(), py, [path.join(ROOT, script), ...extra], optional);
    }
  }
  if (optional) skip(script, '未找到可用的 python 解释器');
  else bad(script, '未找到可用的 python 解释器');
  return false;
};

function walkJson(dir) {
  const out = [];
  if (!existsSync(dir)) return out;
  const stack = [dir];
  while (stack.length > 0) {
    const cur = stack.pop();
    for (const name of readdirSync(cur)) {
      const full = path.join(cur, name);
      if (statSync(full).isDirectory()) stack.push(full);
      else if (name.endsWith('.json')) out.push(full);
    }
  }
  return out.sort();
}
const rel = (p) => path.relative(ROOT, p).replaceAll('\\', '/');
const sha256File = (file) => createHash('sha256').update(readFileSync(file)).digest('hex');
const readJson = (file) => JSON.parse(readFileSync(file, 'utf8'));

// ===========================================================================
// 1) 统一检查 / 一致性 / AI 契约 / 生产无 mock 静态断言 / 范围同步
// ===========================================================================
runNode('scripts/check.mjs');
runNode('scripts/check-consistency.mjs');
runNode('packages/contracts/ai/validate.mjs');
runNode('tools/import/allusion/validate_evidence.mjs', [], !existsSync(path.join(ROOT, 'tools/import/allusion/validate_evidence.mjs')));
runNode('evals/validate_answer_examples.mjs', [], !existsSync(path.join(ROOT, 'evals/validate_answer_examples.mjs')));
runNode('scripts/sync-scope.mjs', ['--check']);
runNode('scripts/check-production.mjs', [], false);

// ===========================================================================
// 2) 范围冻结与签字（release 模式）
// ===========================================================================
const scopeFile = path.join(ROOT, 'release/scope.json');
let scope = null;
if (!existsSync(scopeFile)) {
  bad('scope', '缺少 release/scope.json');
} else {
  try {
    scope = readJson(scopeFile);
    if (scope.status === 'frozen' && scope.sign_off?.signed === true) {
      ok('scope', `release=${scope.release} status=frozen signed=true`);
    } else {
      requireRelease(
        'scope',
        `release/scope.json 仍为 ${scope.status ?? '?'} / signed=${scope.sign_off?.signed ?? false}（需发布/产品签字冻结）`,
      );
    }
  } catch (error) {
    bad('scope', `release/scope.json 解析失败：${error.message}`);
  }
}

// ===========================================================================
// 3) 来源可追溯（data/manifests + 样例/快照）
// ===========================================================================
const registryFile = path.join(ROOT, 'data/sources/registry.json');
let registry = null;
if (!existsSync(registryFile)) {
  bad('provenance', '缺少数据源登记表 data/sources/registry.json');
} else {
  try {
    registry = readJson(registryFile);
  } catch (error) {
    bad('data/sources/registry.json', `解析失败：${error.message}`);
  }
}
if (registry) {
  const sources = Array.isArray(registry.sources) ? registry.sources : [];
  const byId = new Map(sources.map((s) => [s.source_id ?? s.id, s]));
  const isProhibited = (s) => s?.review?.status === 'prohibited' || s?.release_allowed === false;

  const manifestFiles = walkJson(path.join(ROOT, 'data/manifests'));
  let manifestProblems = 0;
  for (const file of manifestFiles) {
    let doc;
    try {
      doc = readJson(file);
    } catch {
      manifestProblems += 1;
      bad('provenance.manifest', `${rel(file)} 不是合法 JSON`);
      continue;
    }
    const refs = [];
    for (const group of [doc.sources, doc.inputs]) {
      if (!Array.isArray(group)) continue;
      for (const item of group) {
        if (item && typeof item.source_id === 'string') {
          refs.push({ source_id: item.source_id, release: item.release_allowed === true });
        }
      }
    }
    for (const ref of refs) {
      const source = byId.get(ref.source_id);
      if (!source) {
        manifestProblems += 1;
        bad('provenance.manifest', `${rel(file)} 引用了未登记的 source_id=${ref.source_id}`);
      } else if (ref.release && source.release_allowed !== true) {
        manifestProblems += 1;
        bad('provenance.manifest', `${rel(file)} 将 ${ref.source_id} 标为可发布，但登记表 release_allowed!=true`);
      }
    }
  }
  if (manifestProblems === 0) {
    ok('provenance.manifest', `${manifestFiles.length} 个清单的来源引用均可追溯`);
  }

  const sampleFiles = [
    ...walkJson(path.join(ROOT, 'packages/contracts/core/samples')),
    ...walkJson(path.join(ROOT, 'crates/metre-core/tests/snapshots')),
  ];
  let sampleProblems = 0;
  for (const file of sampleFiles) {
    let doc;
    try {
      doc = readJson(file);
    } catch {
      continue;
    }
    const report = doc?.report ?? doc;
    const list = report?.sources;
    if (!Array.isArray(list)) continue;
    for (const item of list) {
      if (!item || typeof item.source_id !== 'string' || item.source_id.trim() === '') {
        sampleProblems += 1;
        bad('provenance.samples', `${rel(file)} 存在空 source_id`);
        continue;
      }
      const source = byId.get(item.source_id);
      if (source && isProhibited(source)) {
        sampleProblems += 1;
        bad('provenance.samples', `${rel(file)} 引用了已禁用来源 ${item.source_id}`);
      }
    }
  }
  if (sampleProblems === 0) {
    ok('provenance.samples', `${sampleFiles.length} 个契约样例/引擎快照的来源字段可追溯`);
  }
}

// ===========================================================================
// 4) data/release 数据包校验 + 许可审查（DS-009 / DS-010）
// ===========================================================================
const releaseDir = path.join(ROOT, 'data/release');
const releaseTools = path.join(ROOT, 'tools/release');
if (!existsSync(releaseDir)) {
  requireRelease('data.release', '缺少 data/release 发布包目录');
} else {
  const validatePy = path.join(releaseTools, 'validate_release.py');
  const testPy = path.join(releaseTools, 'test_release.py');
  const manifestMjs = path.join(releaseTools, 'validate_manifest.mjs');
  if (existsSync(validatePy)) {
    if (RELEASE) runPython('tools/release/validate_release.py', ['--strict'], false);
    else runPython('tools/release/validate_release.py', [], false);
  } else {
    requireRelease('data.release.validate', '缺少 tools/release/validate_release.py');
  }
  if (existsSync(manifestMjs)) runNode('tools/release/validate_manifest.mjs', [], false);
  else requireRelease('data.release.manifest', '缺少 tools/release/validate_manifest.mjs');
  if (existsSync(testPy)) runPython('tools/release/test_release.py', [], false);
  else requireRelease('data.release.tests', '缺少 tools/release/test_release.py（坏包拒绝测试）');
}

const reviewFile = path.join(ROOT, 'data/sources/review.json');
if (!existsSync(reviewFile)) {
  requireRelease('license.review', '缺少 data/sources/review.json（DS-009 许可逐条审查）');
} else {
  try {
    const review = readJson(reviewFile);
    const items = Array.isArray(review.entries)
      ? review.entries
      : Array.isArray(review.sources)
        ? review.sources
        : Array.isArray(review)
          ? review
          : [];
    const approved = items.filter((i) => i.decision === 'approved_for_release');
    const signed = items.filter((i) => i.decision === 'approved_for_release' && i.signed_by_human === true);
    const blocked = items.filter((i) => i.decision === 'blocked');
    const topSigned = review.signed_by_human === true && review.release_ready === true;
    if (RELEASE && (!topSigned || approved.length === 0 || signed.length !== approved.length)) {
      bad(
        'license.review',
        `许可逐条审查未完成人工签字：approved=${approved.length}，其中 human-signed=${signed.length}，release_ready=${review.release_ready}；未通过项不得发布`,
      );
    } else if (!RELEASE) {
      ok('license.review', `登记审查 ${items.length} 条（approved=${approved.length} / pending=${items.length - approved.length - blocked.length} / blocked=${blocked.length}；人工签字 ${signed.length}；candidate 可用）`);
    } else {
      ok('license.review', `${signed.length} 条来源已人工签字允许发布`);
    }
  } catch (error) {
    bad('license.review', `review.json 解析失败：${error.message}`);
  }
}

// ===========================================================================
// 5) 生产构建无 mock 产物证明（release 模式）
// ===========================================================================
if (RELEASE) {
  const marker = path.join(ARTIFACTS_DIR, 'production-no-mock.json');
  const webArtifact = path.join(ROOT, 'apps/mobile/build/web/main.dart.js');
  if (existsSync(marker)) {
    try {
      const doc = readJson(marker);
      if (doc.passed === true) ok('production.no-mock.proof', `production-no-mock.json passed=true（${doc.artifact ?? 'artifact'}）`);
      else bad('production.no-mock.proof', 'production-no-mock.json 中 passed!=true');
    } catch (error) {
      bad('production.no-mock.proof', `production-no-mock.json 解析失败：${error.message}`);
    }
  } else if (existsSync(webArtifact)) {
    runNode('scripts/check-production.mjs', ['--require-artifact']);
  } else {
    bad(
      'production.no-mock.proof',
      '缺少生产无 mock 产物证明：需 dist/wave2/production-no-mock.json 或已构建的 apps/mobile/build/web/main.dart.js',
    );
  }
}

// ===========================================================================
// 6) 平台产物与安装包冒烟（CC-009 / CX-012 / CC-016）
// ===========================================================================
if (!RELEASE) {
  skip('platform.artifacts', '三端安装包产物仅在 --release 模式强制');
} else {
  const requiredPlatforms = [
    { key: 'android', check: (dir) => readdirSync(dir).some((f) => f.endsWith('.apk')) },
    { key: 'windows', check: (dir) => readdirSync(dir).some((f) => f.endsWith('.zip') || f.endsWith('.exe')) },
  ];
  if (scope?.platforms?.ios?.status === 'deferred') {
    skip('platform.ios', 'iOS 端已按用户指令暂时放弃（release/scope.json platforms.ios.status=deferred），不纳入门禁');
  }
  for (const p of requiredPlatforms) {
    const dir = path.join(ARTIFACTS_DIR, p.key);
    if (!existsSync(dir)) {
      bad(`platform.${p.key}`, `缺少 ${rel(dir)} 构建产物`);
      continue;
    }
    const entries = readdirSync(dir);
    if (!p.check(dir)) {
      bad(`platform.${p.key}`, `${rel(dir)} 中未找到期望的安装包文件`);
      continue;
    }
    const sumsFile = path.join(dir, 'SHA256SUMS.txt');
    if (!existsSync(sumsFile)) {
      bad(`platform.${p.key}.sha256`, `缺少 ${rel(sumsFile)}`);
      continue;
    }
    let mismatch = 0;
    let checked = 0;
    for (const line of readFileSync(sumsFile, 'utf8').split(/\r?\n/)) {
      const m = line.trim().match(/^([0-9a-fA-F]{64})\s+\*?(.+)$/);
      if (!m) continue;
      const file = path.join(dir, m[2].trim());
      if (!existsSync(file)) {
        mismatch += 1;
        bad(`platform.${p.key}.sha256`, `SHA256SUMS 列出的文件不存在：${m[2]}`);
        continue;
      }
      checked += 1;
      if (sha256File(file) !== m[1].toLowerCase()) {
        mismatch += 1;
        bad(`platform.${p.key}.sha256`, `校验和不匹配：${m[2]}`);
      }
    }
    if (mismatch === 0 && checked > 0) {
      ok(`platform.${p.key}`, `${entries.length} 个文件，${checked} 条校验和一致`);
    } else if (checked === 0) {
      bad(`platform.${p.key}.sha256`, 'SHA256SUMS.txt 为空或格式不可解析');
    }
  }
}

// ===========================================================================
// 7) 隐私/权限材料、真机验收记录、回滚演练记录
// ===========================================================================
const requiredDeliverables = [
  'docs/security/privacy-baseline.md',
  'docs/release/runbook.md',
  'docs/release/functional-matrix.md',
  'docs/adr/0001-tech-selection-and-repo-layout.md',
  'docs/adr/0002-ffi-contract.md',
  'docs/adr/0003-ci-qu-duilian-and-reverse-match.md',
  'docs/dev-setup.md',
  'docs/integration/README.md',
  'docs/data/数据源与许可证登记说明.md',
  'docs/ux/information-architecture.md',
  'packages/contracts/core/schemas/validation-report.schema.json',
  'packages/contracts/core/schemas/ffi-response.schema.json',
  'packages/contracts/ai/validate.mjs',
  'tools/index/README.md',
  'crates/metre-ffi/include/metre_ffi.h',
  'tests/consistency/cases.json',
  'release/scope.json',
];
const missing = requiredDeliverables.filter((p) => !existsSync(path.join(ROOT, p)));
if (missing.length > 0) {
  bad('deliverables', `缺少关键交付物：${missing.join(', ')}`);
} else {
  ok('deliverables', `${requiredDeliverables.length} 个基础交付物齐全`);
}

const releaseRecords = [
  'docs/release/rollback-drill.md',
  'data/release/drills/migration-rollback-drill.json',
  'apps/mobile/android/app/src/main/AndroidManifest.xml',
  'apps/mobile/ios/Runner/Info.plist',
  'apps/mobile/windows/runner/main.cpp',
];
const missingRecords = releaseRecords.filter((p) => !existsSync(path.join(ROOT, p)));
if (missingRecords.length > 0) {
  requireRelease('release.records', `缺少上线验收/回滚/平台宿主记录：${missingRecords.join(', ')}`);
} else {
  ok('release.records', `${releaseRecords.length} 项上线记录/平台宿主齐全`);
}

// ===========================================================================
// 8) 结论
// ===========================================================================
if (gateFailures > 0) {
  if (RELEASE) {
    console.log(`\nRELEASE_GATE: FAIL（${gateFailures} 项失败）`);
    console.log('RELEASABLE: NO —— 未满足全部 Wave 2 上线门禁，不得标记“可发布”。');
  } else {
    console.log(`\nRELEASE_GATE(dev): FAIL（${gateFailures} 项失败）`);
  }
  process.exit(1);
}
if (RELEASE) {
  console.log('\nRELEASE_GATE: PASS');
  console.log('RELEASABLE: YES');
} else {
  console.log('\nRELEASE_GATE(dev): PASS（开发门禁；上线发布需 --release 全量门禁）');
}
