#!/usr/bin/env node
/**
 * 工具链自检（CX-001）。
 *
 * 用法：
 *   node scripts/toolchain.mjs              # 打印工具链报告
 *   node scripts/toolchain.mjs --json       # 机器可读输出
 *   node scripts/toolchain.mjs --strict     # 缺少必需工具时退出码非 0
 *   node scripts/toolchain.mjs --require-rust --require-flutter
 */
import { existsSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { spawnSync } from 'node:child_process';

const args = new Set(process.argv.slice(2));
const jsonMode = args.has('--json');
const strict = args.has('--strict');

const home = process.env.USERPROFILE || process.env.HOME || '';
const extraDirs = [
  path.join(home, '.cargo', 'bin'),
  path.join(process.env.LOCALAPPDATA || '', 'Programs', 'flutter', 'bin'),
  path.join(home, 'flutter', 'bin'),
].filter(Boolean);

const probes = [
  { key: 'node', cmd: 'node', versionArgs: ['--version'], required: true, role: '契约与统一检查脚本' },
  { key: 'pnpm', cmd: 'pnpm', versionArgs: ['--version'], required: true, role: 'Workspace 包管理' },
  { key: 'git', cmd: 'git', versionArgs: ['--version'], required: true, role: '版本控制' },
  { key: 'python', cmd: process.platform === 'win32' ? 'python' : 'python3', versionArgs: ['--version'], required: true, role: '数据导入与评测' },
  { key: 'cargo', cmd: 'cargo', versionArgs: ['--version'], required: args.has('--require-rust'), role: 'Rust 规则内核' },
  { key: 'rustc', cmd: 'rustc', versionArgs: ['--version'], required: args.has('--require-rust'), role: 'Rust 规则内核' },
  { key: 'flutter', cmd: 'flutter', versionArgs: ['--version'], required: args.has('--require-flutter'), role: '三端客户端' },
  { key: 'dart', cmd: 'dart', versionArgs: ['--version'], required: false, role: 'Dart 静态检查' },
];

function findExecutable(cmd) {
  const pathVar = (process.env.PATH || '').split(path.delimiter);
  const dirs = [...pathVar, ...extraDirs];
  const names = process.platform === 'win32' ? [`${cmd}.exe`, `${cmd}.cmd`, `${cmd}.bat`, cmd] : [cmd];
  for (const dir of dirs) {
    for (const name of names) {
      const full = path.join(dir, name);
      if (existsSync(full)) return full;
    }
  }
  return null;
}

const report = [];
for (const probe of probes) {
  const exe = findExecutable(probe.cmd);
  if (!exe) {
    report.push({ ...probe, found: false, path: null, version: null, ok: !probe.required });
    continue;
  }
  let version = null;
  let ok = true;
  try {
    const useShell = process.platform === 'win32' && /\.(cmd|bat)$/i.test(exe);
    const run = spawnSync(exe, probe.versionArgs, {
      encoding: 'utf8',
      timeout: 30000,
      shell: useShell,
    });
    const raw = `${run.stdout || ''}${run.stderr || ''}`.trim();
    const firstLine = raw.split(/\r?\n/).find((line) => line.trim().length > 0) || '';
    version = firstLine.trim();
    ok = run.status === 0;
  } catch (error) {
    version = `error: ${error.message}`;
    ok = false;
  }
  report.push({ ...probe, found: true, path: exe, version, ok });
}

if (jsonMode) {
  console.log(JSON.stringify({ generatedAt: new Date().toISOString(), platform: process.platform, tools: report }, null, 2));
} else {
  console.log(`工具链自检（${process.platform} ${process.arch}）\n`);
  console.log('工具      状态    版本/路径');
  console.log('--------  ------  --------------------------------------------------');
  for (const item of report) {
    const state = !item.found ? '缺失' : item.ok ? '可用' : '异常';
    const detail = item.found ? `${item.version ?? ''}  ${item.path}` : `（${item.role}${item.required ? '，必需' : '，可选'}）`;
    console.log(`${item.key.padEnd(8)}  ${state.padEnd(6)}  ${detail}`);
  }
  const missingRequired = report.filter((item) => item.required && !(item.found && item.ok));
  if (missingRequired.length > 0) {
    console.log(`\n缺少必需工具：${missingRequired.map((i) => i.key).join(', ')}。请参照 docs/dev-setup.md 安装。`);
  } else {
    console.log('\n必需工具齐全。');
  }
  const missingOptional = report.filter((item) => !item.required && !(item.found && item.ok));
  if (missingOptional.length > 0) {
    console.log(`尚未安装的可选工具：${missingOptional.map((i) => i.key).join(', ')}（安装步骤见 docs/dev-setup.md）。`);
  }
}

const bad = report.filter((item) => item.required && !(item.found && item.ok));
process.exit(strict && bad.length > 0 ? 1 : 0);
