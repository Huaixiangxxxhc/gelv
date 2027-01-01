#!/usr/bin/env node
/**
 * 生成客户端内置数据资产（词谱 + 韵表）：
 *   data/release/real-candidate/components/spectrum_real.json
 *     -> apps/mobile/assets/data/spectrum_bundled.json.gz   (806 词牌 / 2241 谱式)
 *   data/fixtures/real/rhyme/rhyme_normalized.json (pingshui 平水韵 106 部)
 *     -> apps/mobile/assets/data/rhyme_bundled.json.gz
 *   assets/mock/reverse_match_samples.json
 *     -> apps/mobile/assets/data/  (原样复制)
 *
 * OpenCC 简繁词典由 tools/release/build_opencc_data.mjs 单独生成。
 *
 * 说明：内置资产只含词谱与韵表；诗词库/词典/典故等由客户端联网从数据服务拉取。
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const OUT_DIR = path.join(ROOT, 'apps/mobile/assets/data');
mkdirSync(OUT_DIR, { recursive: true });

function writeGz(target, obj) {
  const text = JSON.stringify(obj);
  const gz = zlib.gzipSync(Buffer.from(text, 'utf8'), { level: 9 });
  writeFileSync(target, gz);
  console.log(
    `${path.relative(ROOT, target)}: json ${(text.length / 1024).toFixed(0)} KB -> gz ${(gz.length / 1024).toFixed(0)} KB`,
  );
}

// ---------------------------------------------------------------------------
// 1) 词谱
// ---------------------------------------------------------------------------
const spectrumSrc = path.join(ROOT, 'data/release/real-candidate/components/spectrum_real.json');
const spectrumRaw = JSON.parse(readFileSync(spectrumSrc, 'utf8'));
const tuneCategories = new Set();
const tunes = spectrumRaw.tunes.map((tune) => {
  const category = typeof tune.category === 'string' && tune.category ? tune.category : '词牌';
  tuneCategories.add(category);
  const variants = (tune.variants ?? []).map((v) => {
    const lines = (v.lines ?? []).map((line) => {
      let rhyme;
      const r = line.rhyme;
      if (r && typeof r === 'object' && typeof r.type === 'string' && r.type.trim()) {
        // 真实谱式（chinese-poetry-analyzer）只给出韵位与平/仄/换韵类型，
        // 没有固定韵部；这里保留韵位供 FFI 词校验使用，同时补上 Dart 模型
        // 要求的 system/group 字符串字段，避免内置谱解析失败。
        const rawPositions = Array.isArray(r.positions)
          ? r.positions
          : typeof r.positions === 'number'
            ? [r.positions]
            : [];
        const positions = [
          ...new Set(
            rawPositions
              .map((value) => Number(value))
              .filter((value) => Number.isInteger(value) && value >= 0),
          ),
        ].sort((a, b) => a - b);
        if (positions.length > 0) {
          rhyme = {
            type: r.type.trim(),
            system:
              typeof r.system === 'string' && r.system.trim()
                ? r.system.trim()
                : 'cilin',
            group:
              typeof r.group === 'string' && r.group.trim()
                ? r.group.trim()
                : '依实际韵脚',
            positions,
          };
        }
      }
      return {
        index: Number.isFinite(line.index) ? line.index : 1,
        section: Number.isFinite(line.section) ? line.section : 1,
        pattern: String(line.pattern ?? ''),
        slots: Array.isArray(line.slots) ? line.slots.map(String) : [],
        ...(rhyme ? { rhyme } : {}),
      };
    });
    return {
      id: String(v.id ?? ''),
      name: String(v.name ?? ''),
      is_standard: v.is_standard === true,
      sections: Number.isFinite(v.sections) && v.sections > 0 ? v.sections : 1,
      line_count: Number.isFinite(v.line_count) ? v.line_count : lines.length,
      char_count: Number.isFinite(v.char_count) ? v.char_count : lines.reduce((n, l) => n + l.slots.length, 0),
      rhyme_type: typeof v.rhyme_type === 'string' && v.rhyme_type ? v.rhyme_type : '未标注',
      lines,
      source_ids: Array.isArray(v.source_ids) ? v.source_ids.map(String) : [],
      ...(Array.isArray(v.example_works) ? { example_works: v.example_works.map(String) } : {}),
      ...(typeof v.notes === 'string' ? { notes: v.notes } : {}),
    };
  });
  // 只保留至少有 1 个有效 variant 的词牌
  return {
    id: String(tune.id ?? ''),
    name: String(tune.name ?? ''),
    aliases: Array.isArray(tune.aliases) ? tune.aliases.map(String) : [],
    category,
    variants,
  };
}).filter((t) => t.variants.length > 0);

const rhymeSrc = path.join(ROOT, 'data/fixtures/real/rhyme/rhyme_normalized.json');
const rhymeRaw = JSON.parse(readFileSync(rhymeSrc, 'utf8'));
const pingshui = (rhymeRaw.systems ?? []).find((s) => s.id === 'pingshui');
if (!pingshui) throw new Error('rhyme_normalized.json 缺少 pingshui 系统');
const cilin = (rhymeRaw.systems ?? []).find((s) => s.id === 'cilin');
const normalizeTone = (raw) => {
  let tone = String(raw ?? '仄');
  if (!['平', '仄', '入'].includes(tone)) {
    tone = tone.includes('平') ? '平' : tone.includes('入') ? '入' : '仄';
  }
  return tone;
};
// 词校验另附一份词林正韵（19 部）分组；它只随 FFI 数据包装载，
// 不改动面向界面的 rhyme_bundled.json.gz（仍为平水韵 106 部）。
const ciRhymeGroups = cilin
  ? cilin.groups
      .map((g) => ({
        name: String(g.name ?? ''),
        tone: normalizeTone(g.tone),
        chars: Array.isArray(g.chars) ? g.chars.join('') : String(g.chars ?? ''),
        system: 'cilin',
      }))
      .filter((g) => g.name && g.chars)
  : [];

const spectrum = {
  schema_version: String(spectrumRaw.schema_version ?? '1.0.0'),
  book: {
    id: String(spectrumRaw.book?.id ?? 'qinding_cipu'),
    name: String(spectrumRaw.book?.name ?? '钦定词谱'),
    dynasty: String(spectrumRaw.book?.dynasty ?? '清'),
    year: Number.isFinite(spectrumRaw.book?.year) ? spectrumRaw.book.year : 1715,
    edition: String(spectrumRaw.book?.edition ?? ''),
    source_id: String(spectrumRaw.book?.source_id ?? ''),
    license: String(spectrumRaw.book?.license ?? ''),
  },
  genre: String(spectrumRaw.genre ?? 'ci'),
  tunes,
  ci_rhyme_groups: ciRhymeGroups,
};
writeGz(path.join(OUT_DIR, 'spectrum_bundled.json.gz'), spectrum);
console.log(`词谱：${tunes.length} 词牌 / ${tunes.reduce((n, t) => n + t.variants.length, 0)} 谱式，分类=${[...tuneCategories].join('/')}`);
console.log(`词林正韵（FFI 内部）：${ciRhymeGroups.length} 组`);

// ---------------------------------------------------------------------------
// 2) 韵表（平水韵 106 部）
// ---------------------------------------------------------------------------
const groups = pingshui.groups.map((g, i) => {
  const section = typeof g.section === 'string' ? g.section : '';
  const name = typeof g.name === 'string' ? g.name : '';
  const display = section && !name.startsWith(section) ? `${section}·${name}` : name || `韵部${i + 1}`;
  const tone = normalizeTone(g.tone);
  const chars = Array.isArray(g.chars) ? g.chars.join('') : String(g.chars ?? '');
  return { name: display, tone, order: i + 1, chars };
});
const rhyme = {
  schema_version: '1.0.0',
  rhyme_system: {
    id: 'ping_shui_106',
    name: String(pingshui.name ?? '平水韵（106 部）'),
    version: String(rhymeRaw.dataset?.version ?? 'shici-yunwei'),
  },
  groups,
};
writeGz(path.join(OUT_DIR, 'rhyme_bundled.json.gz'), rhyme);
console.log(`韵表：${groups.length} 韵部，平=${groups.filter((g) => g.tone === '平').length} 仄=${groups.filter((g) => g.tone === '仄').length} 入=${groups.filter((g) => g.tone === '入').length}`);

// ---------------------------------------------------------------------------
// 3) 逆配样例（原样复制）；OpenCC 词典由 build_opencc_data.mjs 生成
// ---------------------------------------------------------------------------
for (const name of ['reverse_match_samples.json']) {
  const src = path.join(ROOT, 'apps/mobile/assets/mock', name);
  if (existsSync(src)) {
    writeFileSync(path.join(OUT_DIR, name), readFileSync(src));
    console.log(`复制 ${name} -> assets/data/${name}`);
  }
}

console.log('内置词谱/韵表资产生成完成。');
