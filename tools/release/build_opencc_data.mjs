#!/usr/bin/env node
/**
 * 从 OpenCC 固定版本词典生成客户端离线繁简转换包：
 *   apps/mobile/assets/data/opencc_bundled.json.gz
 *
 * 数据来源：BYVoid/OpenCC ver.1.4.2（Apache-2.0）
 * 词典：STCharacters.txt / STPhrases.txt / TSCharacters.txt / TSPhrases.txt
 *
 * 用法：
 *   node tools/release/build_opencc_data.mjs [--source-dir <目录>]
 * 未提供 --source-dir 时从 GitHub raw 下载固定版本文件。
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const VERSION = 'ver.1.4.2';
const FILES = ['STCharacters.txt', 'STPhrases.txt', 'TSCharacters.txt', 'TSPhrases.txt'];
const RAW_BASE = `https://raw.githubusercontent.com/BYVoid/OpenCC/${VERSION}/data/dictionary`;
const OUT = path.join(ROOT, 'apps/mobile/assets/data/opencc_bundled.json.gz');

const args = process.argv.slice(2);
const sourceDirIdx = args.indexOf('--source-dir');
const sourceDir = sourceDirIdx >= 0 ? path.resolve(args[sourceDirIdx + 1] ?? '') : null;

async function loadBytes(name) {
  if (sourceDir) {
    const file = path.join(sourceDir, name);
    if (!existsSync(file)) throw new Error(`缺少词典文件：${file}`);
    return readFileSync(file);
  }
  const response = await fetch(`${RAW_BASE}/${name}`);
  if (!response.ok) {
    throw new Error(`下载 ${name} 失败：HTTP ${response.status}`);
  }
  return Buffer.from(await response.arrayBuffer());
}

function parseDictionary(text) {
  const map = new Map();
  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;
    const tab = line.indexOf('\t');
    if (tab <= 0) continue;
    const key = line.slice(0, tab);
    const values = line.slice(tab + 1).trim().split(/\s+/).filter(Boolean);
    if (!key || values.length === 0) continue;
    // OpenCC 默认取第一个目标；词组词典负责上下文消歧。
    map.set(key, values[0]);
  }
  return map;
}

function sortedObject(map) {
  return Object.fromEntries([...map.entries()].sort(([a], [b]) => a.localeCompare(b)));
}

const raw = {};
const sha256 = {};
for (const name of FILES) {
  const bytes = await loadBytes(name);
  raw[name] = bytes.toString('utf8');
  sha256[name] = createHash('sha256').update(bytes).digest('hex');
  console.log(`读取 ${name}: ${bytes.length} bytes`);
}

const stChars = parseDictionary(raw['STCharacters.txt']);
const stPhrases = parseDictionary(raw['STPhrases.txt']);
const tsChars = parseDictionary(raw['TSCharacters.txt']);
const tsPhrases = parseDictionary(raw['TSPhrases.txt']);

const pack = {
  schema_version: '1.0.0',
  id: 'opencc_s2t_t2s',
  name: 'OpenCC 繁简转换词典',
  version: VERSION,
  disclaimer: 'OpenCC 官方简繁词典，词组优先匹配并支持上下文消歧',
  source: {
    source_id: 'opencc',
    title: 'OpenCC 简繁转换词典',
    version: VERSION,
    license: 'Apache-2.0',
    url: `https://github.com/BYVoid/OpenCC/tree/${VERSION}/data/dictionary`,
    sha256,
  },
  s2t: {
    chars: sortedObject(stChars),
    phrases: sortedObject(stPhrases),
  },
  t2s: {
    chars: sortedObject(tsChars),
    phrases: sortedObject(tsPhrases),
  },
};

const json = JSON.stringify(pack);
const gz = zlib.gzipSync(Buffer.from(json, 'utf8'), { level: 9 });
mkdirSync(path.dirname(OUT), { recursive: true });
writeFileSync(OUT, gz);
console.log(
  `${path.relative(ROOT, OUT)}: s2t ${stPhrases.size}+${stChars.size} 条，` +
    `t2s ${tsPhrases.size}+${tsChars.size} 条；json ${(json.length / 1024).toFixed(0)} KB -> gz ${(gz.length / 1024).toFixed(0)} KB`,
);
