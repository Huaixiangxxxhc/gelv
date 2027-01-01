#!/usr/bin/env node
/**
 * 统一检查入口（CX-001）。
 *
 * 用法：
 *   node scripts/check.mjs                 # 运行全部检查
 *   node scripts/check.mjs --only contracts
 *   node scripts/check.mjs --only structure,data
 *
 * 检查项：
 *   structure  工程骨架与关键文件存在性
 *   contracts  packages/contracts/core/schemas 下的 JSON Schema 与样例
 *   data       数据许可登记与 data/release 发布门禁
 *   secrets    明文密钥泄漏扫描
 */
import { existsSync, readFileSync, statSync, readdirSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

const args = process.argv.slice(2);
const only = (() => {
  const i = args.indexOf('--only');
  if (i === -1) return null;
  const value = args[i + 1];
  if (!value || value.startsWith('--')) {
    console.error('用法：node scripts/check.mjs --only <structure|contracts|data|secrets>[,...]');
    process.exit(2);
  }
  return new Set(value.split(',').map((s) => s.trim()).filter(Boolean));
})();

const ALL_CHECKS = ['structure', 'contracts', 'reports', 'data', 'secrets'];
const selected = only ? ALL_CHECKS.filter((name) => only.has(name)) : ALL_CHECKS;
if (selected.length === 0) {
  console.error(`未知检查项：${[...only].join(', ')}；可选：${ALL_CHECKS.join(', ')}`);
  process.exit(2);
}

const results = [];
let failures = 0;

function record(name, status, detail) {
  if (status === 'fail') failures += 1;
  results.push({ name, status, detail });
  const label = status === 'pass' ? 'PASS' : status === 'fail' ? 'FAIL' : 'SKIP';
  console.log(`[${label}] ${name}${detail ? ` - ${detail}` : ''}`);
}

function walk(dir, { skipDirs = [], filter = () => true } = {}) {
  const out = [];
  if (!existsSync(dir)) return out;
  const stack = [dir];
  while (stack.length > 0) {
    const current = stack.pop();
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const full = path.join(current, entry.name);
      if (entry.isDirectory()) {
        if (skipDirs.includes(entry.name)) continue;
        stack.push(full);
      } else if (entry.isFile() && filter(full)) {
        out.push(full);
      }
    }
  }
  return out.sort();
}

function rel(p) {
  return path.relative(ROOT, p).replaceAll('\\', '/');
}

// ---------------------------------------------------------------------------
// structure
// ---------------------------------------------------------------------------
function checkStructure() {
  const requiredFiles = [
    'README.md',
    '.gitignore',
    '.editorconfig',
    '.gitattributes',
    'package.json',
    'pnpm-workspace.yaml',
    'docs/adr/0001-tech-selection-and-repo-layout.md',
    'docs/dev-setup.md',
    '.github/workflows/ci.yml',
    'scripts/check.mjs',
    'scripts/toolchain.mjs',
  ];
  const missing = requiredFiles.filter((p) => !existsSync(path.join(ROOT, p)));
  if (missing.length > 0) {
    record('structure', 'fail', `缺少必需文件：${missing.join(', ')}`);
  } else {
    record('structure', 'pass', `${requiredFiles.length} 个关键文件齐全`);
  }

  const requiredDirs = ['docs', 'docs/adr', 'crates', 'packages/contracts/core', 'tools'];
  const missingDirs = requiredDirs.filter((p) => {
    const full = path.join(ROOT, p);
    return !existsSync(full) || !statSync(full).isDirectory();
  });
  if (missingDirs.length > 0) {
    record('structure.dirs', 'fail', `缺少目录：${missingDirs.join(', ')}`);
  } else {
    record('structure.dirs', 'pass', `${requiredDirs.length} 个骨架目录齐全`);
  }
}

// ---------------------------------------------------------------------------
// contracts
// ---------------------------------------------------------------------------
async function checkContracts() {
  const contractDir = path.join(ROOT, 'packages/contracts/core');
  const schemaDir = path.join(contractDir, 'schemas');
  if (!existsSync(schemaDir)) {
    record('contracts', 'skip', '尚未建立 packages/contracts/core/schemas（由 CX-002 负责）');
    return;
  }

  const schemaFiles = readdirSync(schemaDir).filter((f) => f.endsWith('.schema.json')).sort();
  if (schemaFiles.length === 0) {
    record('contracts', 'skip', 'schemas 目录为空（由 CX-002 负责）');
    return;
  }

  let Ajv2020;
  let addFormats;
  try {
    const mod = await import('ajv/dist/2020.js');
    Ajv2020 = mod.default;
    addFormats = (await import('ajv-formats')).default;
  } catch (error) {
    record('contracts', 'fail', `无法加载 ajv 依赖，请先运行 pnpm install：${error.message}`);
    return;
  }

  const ajv = new Ajv2020({ allErrors: true, strict: false });
  addFormats(ajv);

  // 第一遍：解析并注册所有带 $id 的 schema，供跨文件 $ref 解析。
  const parsedSchemas = [];
  for (const file of schemaFiles) {
    const full = path.join(schemaDir, file);
    let schema;
    try {
      schema = JSON.parse(readFileSync(full, 'utf8'));
    } catch (error) {
      record(`contracts.schema.${file}`, 'fail', `JSON 解析失败：${error.message}`);
      continue;
    }
    const id = file.replace(/\.schema\.json$/, '');
    parsedSchemas.push({ file, id, schema });
    if (schema && typeof schema === 'object' && typeof schema.$id === 'string') {
      try {
        ajv.addSchema(schema);
      } catch (error) {
        record(`contracts.schema.${id}`, 'fail', `schema 注册失败：${error.message}`);
      }
    }
  }

  // 第二遍：编译全部 schema，并记录文件名 -> 校验函数。
  const validators = new Map();
  for (const { id, schema } of parsedSchemas) {
    try {
      validators.set(id, ajv.compile(schema));
      record(`contracts.schema.${id}`, 'pass', 'schema 可编译');
    } catch (error) {
      record(`contracts.schema.${id}`, 'fail', `schema 编译失败：${error.message}`);
    }
  }

  const manifestFile = path.join(contractDir, 'samples', 'index.json');
  if (!existsSync(manifestFile)) {
    record('contracts.samples', 'fail', '缺少样例清单 packages/contracts/core/samples/index.json');
    return;
  }

  let manifest;
  try {
    manifest = JSON.parse(readFileSync(manifestFile, 'utf8'));
  } catch (error) {
    record('contracts.samples', 'fail', `样例清单解析失败：${error.message}`);
    return;
  }

  const cases = Array.isArray(manifest.cases) ? manifest.cases : [];
  if (cases.length === 0) {
    record('contracts.samples', 'fail', '样例清单没有任何 cases');
    return;
  }

  let passed = 0;
  for (const item of cases) {
    const name = item.id ?? item.file ?? '(unnamed)';
    const validate = validators.get(item.schema);
    if (!validate) {
      record(`contracts.sample.${name}`, 'fail', `未知 schema：${item.schema}`);
      continue;
    }
    const samplePath = path.join(contractDir, 'samples', item.file ?? '');
    if (!existsSync(samplePath)) {
      record(`contracts.sample.${name}`, 'fail', `样例文件不存在：${item.file}`);
      continue;
    }
    let sample;
    try {
      sample = JSON.parse(readFileSync(samplePath, 'utf8'));
    } catch (error) {
      record(`contracts.sample.${name}`, 'fail', `样例 JSON 解析失败：${error.message}`);
      continue;
    }
    const ok = validate(sample);
    const expectValid = item.expect !== 'invalid';
    if (ok === expectValid) {
      passed += 1;
      record(`contracts.sample.${name}`, 'pass', expectValid ? '符合 schema' : '按预期被拒绝');
    } else {
      const detail = ok
        ? '期望被拒绝，但样例通过了校验'
        : `期望通过，但校验失败：${ajv.errorsText(validate.errors)}`;
      record(`contracts.sample.${name}`, 'fail', detail);
    }
  }
  record('contracts.samples', 'pass', `${passed}/${cases.length} 个样例结论符合预期`);
}

// ---------------------------------------------------------------------------
// reports（CX-003 引擎输出快照 vs 校验报告契约）
// ---------------------------------------------------------------------------
async function checkReports() {
  const snapshotDir = path.join(ROOT, 'crates/metre-core/tests/snapshots');
  if (!existsSync(snapshotDir)) {
    record('reports', 'skip', '尚未生成引擎报告快照（由 CX-003 负责）');
    return;
  }
  const files = readdirSync(snapshotDir).filter((f) => f.endsWith('.json')).sort();
  if (files.length === 0) {
    record('reports', 'skip', '快照目录为空');
    return;
  }

  const schemaDir = path.join(ROOT, 'packages/contracts/core/schemas');
  let Ajv2020;
  let addFormats;
  try {
    const mod = await import('ajv/dist/2020.js');
    Ajv2020 = mod.default;
    addFormats = (await import('ajv-formats')).default;
  } catch (error) {
    record('reports', 'fail', `无法加载 ajv 依赖，请先运行 pnpm install：${error.message}`);
    return;
  }
  const ajv = new Ajv2020({ allErrors: true, strict: false });
  addFormats(ajv);
  try {
    for (const name of ['common', 'validation-report']) {
      const schema = JSON.parse(readFileSync(path.join(schemaDir, `${name}.schema.json`), 'utf8'));
      ajv.addSchema(schema);
    }
  } catch (error) {
    record('reports', 'fail', `加载报告 schema 失败：${error.message}`);
    return;
  }
  const validate = ajv.getSchema('https://schemas.gelv.local/core/validation-report.schema.json');
  if (!validate) {
    record('reports', 'fail', '无法解析 validation-report schema');
    return;
  }

  let bad = 0;
  for (const file of files) {
    let report;
    try {
      report = JSON.parse(readFileSync(path.join(snapshotDir, file), 'utf8'));
    } catch (error) {
      bad += 1;
      record(`reports.${file}`, 'fail', `JSON 解析失败：${error.message}`);
      continue;
    }
    if (validate(report)) {
      record(`reports.${file}`, 'pass', `status=${report.status}`);
    } else {
      bad += 1;
      record(`reports.${file}`, 'fail', `不符合 validation-report schema：${ajv.errorsText(validate.errors)}`);
    }
  }
  if (bad === 0) {
    record('reports', 'pass', `${files.length} 份引擎输出快照全部符合报告契约`);
  }
}

// ---------------------------------------------------------------------------
// data
// ---------------------------------------------------------------------------
function checkData() {
  const registryFile = path.join(ROOT, 'data/sources/registry.json');
  if (!existsSync(registryFile)) {
    record('data.registry', 'skip', '尚未建立 data/sources/registry.json（由 DS-001 负责）');
    return;
  }

  let registry;
  try {
    registry = JSON.parse(readFileSync(registryFile, 'utf8'));
  } catch (error) {
    record('data.registry', 'fail', `registry.json 解析失败：${error.message}`);
    return;
  }

  const sources = Array.isArray(registry.sources) ? registry.sources : Array.isArray(registry) ? registry : null;
  if (!sources) {
    record('data.registry', 'fail', 'registry.json 必须包含 sources 数组');
    return;
  }

  // 兼容 DS-001 登记表字段：source_id / license（字符串或对象）/ review / release_allowed / quarantine_required。
  const sourceIdOf = (s) => s?.source_id ?? s?.id;
  const licenseLabel = (license) => {
    if (license === null || license === undefined) return '';
    if (typeof license === 'string') return license;
    if (typeof license === 'object') return String(license.id ?? license.name ?? license.status ?? '');
    return String(license);
  };
  const licenseStatusOf = (license) => {
    if (license && typeof license === 'object' && typeof license.status === 'string') return license.status;
    return null;
  };
  const BLOCKED_LICENSE = new Set([
    '',
    'unknown',
    'unlicensed',
    'forbidden',
    'pending',
    'blocked',
    'missing',
    'code_only',
    'unverified',
    'not_applicable',
  ]);
  const RELEASABLE_REVIEW = new Set(['conditionally_approved', 'approved', 'cleared']);

  const problems = [];
  const ids = new Set();
  for (const [i, source] of sources.entries()) {
    const id = sourceIdOf(source);
    const where = id ?? `#${i}`;
    if (!id) problems.push(`第 ${i + 1} 条缺少 source_id`);
    if (id && ids.has(id)) problems.push(`${where} 的 source_id 重复`);
    if (id) ids.add(id);
    if (!source?.name) problems.push(`${where} 缺少 name`);
    const license = source?.license;
    if (license === undefined || license === null) {
      problems.push(`${where} 缺少 license`);
    } else if (typeof license === 'object' && !license.status && !license.id && !license.name) {
      problems.push(`${where} 的 license 需要 status、id 或 name`);
    }
    // 一致性：标记为允许发布的数据源，其许可与审核状态不得互相矛盾。
    if (source?.release_allowed === true) {
      const status = licenseStatusOf(license);
      if (status !== null && status !== 'clear') {
        problems.push(`${where} 标记 release_allowed=true，但 license.status=${status}`);
      }
      if (typeof license === 'string' && BLOCKED_LICENSE.has(license.toLowerCase())) {
        problems.push(`${where} 标记 release_allowed=true，但 license=${license}`);
      }
      const reviewStatus = source?.review?.status;
      if (typeof reviewStatus === 'string' && !RELEASABLE_REVIEW.has(reviewStatus)) {
        problems.push(`${where} 标记 release_allowed=true，但 review.status=${reviewStatus}`);
      }
      if (source?.quarantine_required === true) {
        problems.push(`${where} 标记 release_allowed=true，却又要求 quarantine_required=true`);
      }
    }
  }
  if (problems.length > 0) {
    record('data.registry', 'fail', problems.join('；'));
  } else {
    record('data.registry', 'pass', `已登记 ${sources.length} 个数据源，必填字段与发布标记一致`);
  }

  const releaseDir = path.join(ROOT, 'data/release');
  if (!existsSync(releaseDir)) {
    record('data.release', 'skip', '无 data/release 发布目录');
    return;
  }

  const files = walk(releaseDir, { filter: (p) => p.endsWith('.json') });
  if (files.length === 0) {
    record('data.release', 'skip', 'data/release 为空');
    return;
  }

  const releaseProblems = [];
  for (const file of files) {
    let doc;
    try {
      doc = JSON.parse(readFileSync(file, 'utf8'));
    } catch {
      continue; // 非 JSON 数据文件不在此处判断
    }
    if (!doc || typeof doc !== 'object') continue;

    // 数据集清单（dataset-version manifest.json / release_manifest.json）：
    // 许可与来源在组件级别声明，顶层不要求 license 字段。
    if (Array.isArray(doc.components)) {
      if (typeof doc.dataset_id !== 'string' || doc.dataset_id.trim() === '') {
        releaseProblems.push(`${rel(file)} 缺少 dataset_id`);
      }
      for (const [ci, comp] of doc.components.entries()) {
        if (!comp || typeof comp !== 'object') {
          releaseProblems.push(`${rel(file)} components[${ci}] 非法`);
          continue;
        }
        const cLic = licenseLabel(comp.license).toLowerCase();
        if (cLic && BLOCKED_LICENSE.has(cLic)) {
          releaseProblems.push(
            `${rel(file)} 组件 ${comp.name ?? ci} 的 license 为 "${comp.license}"，禁止进入发布目录`,
          );
        }
        const compSources = Array.isArray(comp.source_ids)
          ? comp.source_ids
          : comp.source_ids
            ? [comp.source_ids]
            : [];
        for (const sid of compSources) {
          if (!sources.some((s) => sourceIdOf(s) === sid)) {
            releaseProblems.push(`${rel(file)} 组件 ${comp.name ?? ci} 引用未登记 source_id=${sid}`);
          }
        }
      }
      continue;
    }

    if (doc.source_id === undefined && doc.id === undefined && doc.version === undefined) continue;

    const licenseText = licenseLabel(doc.license).toLowerCase();
    if (BLOCKED_LICENSE.has(licenseText) || licenseText === 'unknown') {
      releaseProblems.push(`${rel(file)} 的 license 为 "${doc.license ?? ''}"，禁止进入发布目录`);
    }
    const sourceId = doc.source_id;
    if (sourceId !== undefined) {
      const source = sources.find((s) => sourceIdOf(s) === sourceId);
      if (!source) {
        releaseProblems.push(`${rel(file)} 引用了未登记的 source_id=${sourceId}`);
      } else {
        const allowed =
          source.release_allowed === true ||
          source.allowed_for_release === true ||
          source.license_status === 'cleared' ||
          source.review_status === 'approved';
        if (!allowed) {
          releaseProblems.push(`${rel(file)} 的 source_id=${sourceId} 未标记为允许发布`);
        }
      }
    }
  }
  if (releaseProblems.length > 0) {
    record('data.release', 'fail', releaseProblems.join('；'));
  } else {
    record('data.release', 'pass', `${files.length} 个发布文件通过许可门禁`);
  }
}

// ---------------------------------------------------------------------------
// secrets
// ---------------------------------------------------------------------------
function checkSecrets() {
  const textExt = new Set([
    '.md', '.markdown', '.json', '.jsonc', '.js', '.mjs', '.cjs', '.ts', '.tsx',
    '.rs', '.py', '.yml', '.yaml', '.toml', '.txt', '.ps1', '.sh', '.dart',
    '.html', '.css', '.xml', '.svg', '.env', '.example', '.cfg', '.ini',
  ]);
  const skipDirs = ['node_modules', '.git', 'target', 'build', 'dist', '.venv', '__pycache__', '.pnpm-store', '.dart_tool'];
  const skipPaths = ['pnpm-lock.yaml', 'package-lock.json'];
  const files = walk(ROOT, {
    skipDirs,
    filter: (p) => {
      const base = path.basename(p);
      if (skipPaths.includes(base)) return false;
      const lower = base.toLowerCase();
      if (lower === '.env.example') return true;
      if (lower.endsWith('.example')) return true;
      const ext = path.extname(base).toLowerCase();
      return textExt.has(ext);
    },
  });

  const patterns = [
    { name: 'private-key', regex: /-----BEGIN [A-Z ]*PRIVATE KEY-----/ },
    { name: 'aws-access-key', regex: /\bAKIA[0-9A-Z]{16}\b/ },
    { name: 'github-token', regex: /\bgh[pousr]_[A-Za-z0-9]{20,}\b/ },
    { name: 'openai-key', regex: /\bsk-[A-Za-z0-9_-]{20,}\b/ },
    { name: 'google-api-key', regex: /\bAIza[0-9A-Za-z_-]{30,}\b/ },
    {
      name: 'hardcoded-secret-assignment',
      regex: /(?:api[_-]?key|secret[_-]?key|access[_-]?token|password)\s*[:=]\s*["'][^"'{}$\s]{12,}["']/i,
    },
  ];
  const allowWords = ['example', 'placeholder', 'your-', 'your_', 'xxx', 'dummy', 'fake', '<', '...', 'redacted', 'changeme'];

  const hits = [];
  for (const file of files) {
    let text;
    try {
      const size = statSync(file).size;
      if (size > 2 * 1024 * 1024) continue;
      text = readFileSync(file, 'utf8');
    } catch {
      continue;
    }
    const lines = text.split(/\r?\n/);
    for (const [idx, line] of lines.entries()) {
      for (const { name, regex } of patterns) {
        const m = regex.exec(line);
        if (!m) continue;
        const lower = m[0].toLowerCase();
        if (allowWords.some((w) => lower.includes(w))) continue;
        hits.push(`${rel(file)}:${idx + 1}（${name}）`);
        break;
      }
    }
  }

  if (hits.length > 0) {
    record('secrets', 'fail', `发现疑似明文密钥：${hits.join('；')}`);
  } else {
    record('secrets', 'pass', `已扫描 ${files.length} 个文本文件，未发现明文密钥`);
  }
}

// ---------------------------------------------------------------------------
// main
// ---------------------------------------------------------------------------
for (const name of selected) {
  if (name === 'structure') checkStructure();
  if (name === 'contracts') await checkContracts();
  if (name === 'reports') await checkReports();
  if (name === 'data') checkData();
  if (name === 'secrets') checkSecrets();
}

const failed = results.filter((r) => r.status === 'fail').length;
const passed = results.filter((r) => r.status === 'pass').length;
const skipped = results.filter((r) => r.status === 'skip').length;
console.log(`\n检查完成：通过 ${passed}，跳过 ${skipped}，失败 ${failed}`);
process.exit(failed > 0 ? 1 : 0);
