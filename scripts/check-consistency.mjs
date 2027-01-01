#!/usr/bin/env node
/**
 * 固定跨端一致性检查（CX-007）。
 *
 * 1. 核心层快照 `crates/metre-core/tests/snapshots/*.json` 必须与
 *    `tests/consistency/cases.json` 中的期望一致（status / variant / lines / issues /
 *    reading_paths / sources）；
 * 2. 客户端层资产 `apps/mobile/assets/mock/engine/*.json`（若存在）必须与核心层快照逐字节一致；
 * 3. 任何不一致都会使退出码非 0。
 */
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CASES_FILE = path.join(ROOT, 'tests/consistency/cases.json');
const SNAPSHOT_DIR = path.join(ROOT, 'crates/metre-core/tests/snapshots');
const APP_DIR = path.join(ROOT, 'apps/mobile/assets/mock/engine');

let failures = 0;
function pass(name, detail) {
  console.log(`[PASS] ${name}${detail ? ` - ${detail}` : ''}`);
}
function fail(name, detail) {
  failures += 1;
  console.log(`[FAIL] ${name}${detail ? ` - ${detail}` : ''}`);
}

function sameIssues(actual, expected) {
  if (actual.length !== expected.length) return false;
  for (let i = 0; i < actual.length; i += 1) {
    const a = actual[i];
    const e = expected[i];
    if (a.rule_id !== e.rule_id) return false;
    if ((a.line ?? null) !== (e.line ?? null)) return false;
    if ((a.char_index ?? null) !== (e.char_index ?? null)) return false;
  }
  return true;
}

function checkExpected(caseId, snapshot, expected, where) {
  const problems = [];
  if (snapshot.status !== expected.status) {
    problems.push(`status: 实际 ${snapshot.status} ≠ 期望 ${expected.status}`);
  }
  const rec = snapshot.recognized;
  if (!rec || rec.variant_id !== expected.variant_id) {
    problems.push(`variant_id: 实际 ${rec?.variant_id} ≠ 期望 ${expected.variant_id}`);
  }
  if (!rec || rec.form !== expected.form) {
    problems.push(`form: 实际 ${rec?.form} ≠ 期望 ${expected.form}`);
  }
  if ((snapshot.lines ?? []).length !== expected.lines) {
    problems.push(`lines: 实际 ${(snapshot.lines ?? []).length} ≠ 期望 ${expected.lines}`);
  }
  if (!sameIssues(snapshot.issues ?? [], expected.issues)) {
    problems.push(
      `issues: 实际 [${(snapshot.issues ?? [])
        .map((i) => `${i.rule_id}@${i.line}:${i.char_index}`)
        .join(', ')}] ≠ 期望 [${expected.issues
        .map((i) => `${i.rule_id}@${i.line}:${i.char_index}`)
        .join(', ')}]`,
    );
  }
  const paths = snapshot.reading_paths ?? [];
  if (paths.length !== expected.reading_paths.length) {
    problems.push(`reading_paths 数量: 实际 ${paths.length} ≠ 期望 ${expected.reading_paths.length}`);
  } else {
    for (let i = 0; i < paths.length; i += 1) {
      const a = paths[i];
      const e = expected.reading_paths[i];
      if (a.status !== e.status) {
        problems.push(`reading_paths[${i}].status: 实际 ${a.status} ≠ 期望 ${e.status}`);
      }
      if (Math.abs(a.score - e.score) > 1e-9) {
        problems.push(`reading_paths[${i}].score: 实际 ${a.score} ≠ 期望 ${e.score}`);
      }
    }
  }
  const sources = (snapshot.sources ?? []).map((s) => s.source_id);
  if (sources.join(',') !== expected.sources.join(',')) {
    problems.push(`sources: 实际 [${sources.join(', ')}] ≠ 期望 [${expected.sources.join(', ')}]`);
  }
  if (problems.length > 0) {
    fail(`${where}/${caseId}`, problems.join('；'));
  } else {
    pass(`${where}/${caseId}`, `status=${snapshot.status} variant=${expected.variant_id}`);
  }
}

const casesDoc = JSON.parse(readFileSync(CASES_FILE, 'utf8'));
const cases = Array.isArray(casesDoc.cases) ? casesDoc.cases : [];
console.log(`固定一致性测试集：${cases.length} 条用例`);

const appDirExists = existsSync(APP_DIR);
if (!appDirExists) {
  console.log('[SKIP] apps/mobile/assets/mock/engine 尚不存在，仅校验核心层快照');
}

for (const item of cases) {
  const snapshotPath = path.join(SNAPSHOT_DIR, item.snapshot);
  if (!existsSync(snapshotPath)) {
    fail(`core/${item.id}`, `缺少核心层快照 ${item.snapshot}`);
    continue;
  }
  const coreBytes = readFileSync(snapshotPath);
  let snapshot;
  try {
    snapshot = JSON.parse(coreBytes.toString('utf8'));
  } catch (error) {
    fail(`core/${item.id}`, `快照 JSON 解析失败：${error.message}`);
    continue;
  }
  checkExpected(item.id, snapshot, item.expected, 'core');

  if (appDirExists) {
    const appPath = path.join(APP_DIR, item.snapshot);
    if (!existsSync(appPath)) {
      fail(`app/${item.id}`, `客户端缺少引擎快照资产 ${item.snapshot}`);
      continue;
    }
    const appBytes = readFileSync(appPath);
    if (!appBytes.equals(coreBytes)) {
      fail(`app/${item.id}`, `客户端资产 ${item.snapshot} 与核心层快照字节不一致`);
    } else {
      pass(`app/${item.id}`, '与核心层快照字节一致');
    }
  }
}

console.log(`\n一致性检查完成：失败 ${failures}`);
process.exit(failures > 0 ? 1 : 0);
