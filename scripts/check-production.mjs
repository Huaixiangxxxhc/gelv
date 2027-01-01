#!/usr/bin/env node
/**
 * CX-010：生产构建“无 mock”断言。
 *
 * 校验内容：
 *  1) 源码存在生产开关（GELV_PRODUCTION）且生产工厂引用 FFI 适配器；
 *  2) FFI 适配器源码绑定 6 个 metre_ffi 导出函数；
 *  3) mock 适配器带哨兵常量 GELV_MOCK_SENTINEL_7f3c；
 *  4) 若存在生产构建产物 `apps/mobile/build/web/main.dart.js`（用
 *     `flutter build web --release --dart-define=GELV_PRODUCTION=true` 生成），
 *     断言产物中 **不包含** mock 哨兵字符串；`--require-artifact` 时缺失产物即失败。
 *
 * 用法：
 *   node scripts/check-production.mjs [--require-artifact]
 *   node scripts/check-production.mjs --artifact <path-to-main.dart.js>
 */
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const LIB = path.join(ROOT, 'apps/mobile/lib');
const DEFAULT_ARTIFACT = path.join(ROOT, 'apps/mobile/build/web/main.dart.js');
const SENTINEL = 'GELV_MOCK_SENTINEL_7f3c';
const args = process.argv.slice(2);
const requireArtifact = args.includes('--require-artifact');
const artifactIdx = args.indexOf('--artifact');
const artifactPath = artifactIdx >= 0 ? path.resolve(args[artifactIdx + 1] ?? '') : DEFAULT_ARTIFACT;

let failures = 0;
function pass(name, detail) {
  console.log(`[PASS] ${name}${detail ? ` - ${detail}` : ''}`);
}
function fail(name, detail) {
  failures += 1;
  console.log(`[FAIL] ${name}${detail ? ` - ${detail}` : ''}`);
}
function skip(name, detail) {
  console.log(`[SKIP] ${name}${detail ? ` - ${detail}` : ''}`);
}

function walkDart(dir) {
  const out = [];
  if (!existsSync(dir)) return out;
  const stack = [dir];
  while (stack.length > 0) {
    const cur = stack.pop();
    for (const name of readdirSync(cur)) {
      const full = path.join(cur, name);
      if (statSync(full).isDirectory()) stack.push(full);
      else if (name.endsWith('.dart')) out.push(full);
    }
  }
  return out;
}

const dartFiles = walkDart(LIB);
const rel = (p) => path.relative(ROOT, p).replaceAll('\\', '/');

if (dartFiles.length === 0) {
  fail('source', '未找到 apps/mobile/lib 下的 Dart 源码');
  process.exit(1);
}

// 1) 生产开关
const prodSwitchFiles = dartFiles.filter((f) => {
  const t = readFileSync(f, 'utf8');
  return t.includes('GELV_PRODUCTION');
});
if (prodSwitchFiles.length === 0) {
  fail('production-switch', '源码未发现 GELV_PRODUCTION 编译开关（AppConfig）');
} else {
  pass('production-switch', `${prodSwitchFiles.map(rel).join(', ')}`);
}

// 2) FFI 绑定 6 个符号
const allSource = dartFiles.map((f) => readFileSync(f, 'utf8')).join('\n');
const symbols = [
  'metre_ffi_abi_version',
  'metre_ffi_last_error',
  'metre_pack_create',
  'metre_pack_destroy',
  'metre_validate',
  'metre_string_free',
];
const missingSymbols = symbols.filter((s) => !allSource.includes(s));
if (missingSymbols.length > 0) {
  fail('ffi-symbols', `缺少 FFI 符号绑定：${missingSymbols.join(', ')}`);
} else {
  pass('ffi-symbols', '6 个 metre_ffi 导出函数均已绑定');
}

// 3) 生产工厂引用 FFI 适配器（源码级）
const factoryFiles = dartFiles.filter((f) => {
  const t = readFileSync(f, 'utf8');
  return t.includes('FfiValidationAdapter') && !rel(f).includes('/mock/');
});
if (factoryFiles.length === 0) {
  fail('production-factory', '未发现非 mock 路径中引用 FfiValidationAdapter 的工厂/入口');
} else {
  pass('production-factory', factoryFiles.map(rel).join(', '));
}

// 4) mock 哨兵
const sentinelFiles = dartFiles.filter((f) => readFileSync(f, 'utf8').includes(SENTINEL));
if (sentinelFiles.length === 0) {
  fail('mock-sentinel', `mock 适配器缺少哨兵常量 ${SENTINEL}`);
} else {
  pass('mock-sentinel', `${sentinelFiles.length} 个 mock 文件包含哨兵`);
}

// 5) 生产构建产物不含哨兵
if (!args.includes('--skip-artifact')) {
  if (existsSync(artifactPath)) {
    const text = readFileSync(artifactPath, 'utf8');
    if (text.includes(SENTINEL)) {
      fail(
        'production-artifact',
        `${rel(artifactPath)} 仍包含 mock 哨兵 ${SENTINEL}（生产构建未 tree-shake 掉 mock 适配器）`,
      );
    } else {
      pass('production-artifact', `${rel(artifactPath)} 不含 mock 哨兵（${(text.length / 1024).toFixed(0)} KB）`);
    }
  } else if (requireArtifact) {
    fail(
      'production-artifact',
      `缺少生产构建产物 ${rel(artifactPath)}（需先执行 flutter build web --release --dart-define=GELV_PRODUCTION=true）`,
    );
  } else {
    skip(
      'production-artifact',
      '未找到生产构建产物，跳过产物扫描（CI 发布门禁使用 --require-artifact）',
    );
  }
}

console.log(`\n生产无 mock 检查完成：失败 ${failures}`);
process.exit(failures > 0 ? 1 : 0);
