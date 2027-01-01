#!/usr/bin/env node
/**
 * CX-009 / CC-014：把 `release/scope.json` 同步到客户端资产 `apps/mobile/assets/config/feature_matrix.json`。
 *
 * 用法：
 *   node scripts/sync-scope.mjs          # 生成/覆盖客户端资产
 *   node scripts/sync-scope.mjs --check  # 只校验两者逐字节一致（发布门禁使用）
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SRC = path.join(ROOT, 'release/scope.json');
const DST = path.join(ROOT, 'apps/mobile/assets/config/feature_matrix.json');
const check = process.argv.includes('--check');

if (!existsSync(SRC)) {
  console.error(`[FAIL] 缺少 ${path.relative(ROOT, SRC)}`);
  process.exit(1);
}
const srcBytes = readFileSync(SRC);

if (check) {
  if (!existsSync(DST)) {
    console.error(`[FAIL] 缺少客户端功能矩阵资产 ${path.relative(ROOT, DST)}（运行 node scripts/sync-scope.mjs 生成）`);
    process.exit(1);
  }
  const dstBytes = readFileSync(DST);
  if (!dstBytes.equals(srcBytes)) {
    console.error('[FAIL] 客户端 feature_matrix.json 与 release/scope.json 不一致（运行 node scripts/sync-scope.mjs 同步）');
    process.exit(1);
  }
  console.log(`[PASS] 功能矩阵一致：release/scope.json == apps/mobile/assets/config/feature_matrix.json（${srcBytes.length} bytes）`);
  process.exit(0);
}

mkdirSync(path.dirname(DST), { recursive: true });
writeFileSync(DST, srcBytes);
console.log(`已同步：release/scope.json -> apps/mobile/assets/config/feature_matrix.json（${srcBytes.length} bytes）`);
