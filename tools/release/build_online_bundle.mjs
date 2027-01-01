#!/usr/bin/env node
/**
 * 将 real-candidate 的真实数据组件转换为客户端在线资料包（单文件 JSON）。
 *
 * 用法：
 *   node tools/release/build_online_bundle.mjs [输出路径]
 * 默认输出：dist/online/gelv-online-bundle.json
 *
 * 仅使用已通过 release 许可门禁的 real-candidate 组件：
 *   - poetry_real.json（shici_puppylab，Apache-2.0）
 *   - lexicon_real.json（yiyi_dictionary，MIT）
 *   - allusion_real.json（allusion_resource_database，README MIT）
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const REAL = path.join(ROOT, 'data/release/real-candidate/components');
const outPath = path.resolve(
  process.argv[2] ?? path.join(ROOT, 'dist/online/gelv-online-bundle.json'),
);

const readComponent = (name) =>
  JSON.parse(readFileSync(path.join(REAL, name), 'utf8')).records ?? [];

const shortHash = (value, length = 16) =>
  createHash('sha256').update(value).digest('hex').slice(0, length);

const cleanText = (value) =>
  typeof value === 'string' ? value.replace(/\s+/g, ' ').trim() : '';

const licenseUrl = (license) => {
  if (license === 'Apache-2.0') return 'https://www.apache.org/licenses/LICENSE-2.0';
  if (license === 'MIT') return 'https://spdx.org/licenses/MIT.html';
  return 'https://spdx.org/licenses/MIT.html';
};

function buildPoetry() {
  return readComponent('poetry_real.json').map((record) => {
    const source = record.source ?? {};
    const workKey = `${record.title ?? ''}|${record.author ?? ''}|${record.dynasty ?? ''}`;
    return {
      id: `poetry:${record.id}`,
      work_id: `work_${shortHash(workKey, 20)}`,
      title: record.title ?? '',
      author: record.author ?? '',
      dynasty: record.dynasty ?? '',
      genre: record.form && record.form !== '未知' ? record.form : '诗',
      text: record.text ?? '',
      source_id: source.source_id ?? 'shici_puppylab',
      source_record_id: record.id,
      version: source.version ?? source.commit ?? 'unknown',
      license: source.license ?? 'Apache-2.0',
      license_url: licenseUrl(source.license ?? 'Apache-2.0'),
      review_status: 'pending',
    };
  });
}

function buildLexicon() {
  return readComponent('lexicon_real.json').map((record) => {
    const definitions = Array.isArray(record.definitions) ? record.definitions : [];
    const definitionText = definitions
      .map((item) => cleanText(item.definition))
      .filter(Boolean)
      .join('；');
    const pos = [
      ...new Set(
        definitions
          .map((item) => cleanText(item.pos))
          .filter(Boolean),
      ),
    ];
    const examples = Array.isArray(record.examples) ? record.examples : [];
    const exampleText = examples
      .map((item) => {
        const source = cleanText(item.source);
        const text = cleanText(item.text);
        return [source, text].filter(Boolean).join('：');
      })
      .filter(Boolean)
      .join('；');
    return {
      id: `lexicon:${record.id}`,
      headword: record.headword ?? '',
      record_type: 'lexicon_curated_definition',
      aliases: [],
      definition: definitionText,
      text: exampleText,
      meaning_text: '',
      reading: record.pinyin ?? null,
      pos,
      title: null,
      author: null,
      work: null,
      chapter: null,
      dynasty: null,
      review_status: 'pending',
      source_id: record.source_id ?? 'yiyi_dictionary',
      source_record_id: record.id,
      version: record.version ?? record.commit ?? 'unknown',
      license: record.license ?? 'MIT',
      license_url: licenseUrl(record.license ?? 'MIT'),
      evidence_ids: [record.id],
      related_evidence_ids: [],
      citations: [],
    };
  });
}

function buildAllusion() {
  return readComponent('allusion_real.json').map((record) => {
    const forms = Array.isArray(record.derived_forms) ? record.derived_forms : [];
    const aliases = [
      ...new Set(
        forms
          .flatMap((item) => item.related_forms ?? [])
          .map((item) => cleanText(item.form).replace(/\d+$/, ''))
          .filter((form) => form && form !== record.headword),
      ),
    ];
    const definitions = [
      ...new Set(forms.map((item) => cleanText(item.definition)).filter(Boolean)),
    ];
    const examples = [];
    for (const form of forms) {
      for (const related of form.related_forms ?? []) {
        for (const example of related.examples ?? []) {
          const cleaned = cleanText(example);
          if (cleaned && !examples.includes(cleaned)) {
            examples.push(cleaned);
          }
          if (examples.length >= 6) break;
        }
        if (examples.length >= 6) break;
      }
      if (examples.length >= 6) break;
    }
    return {
      id: `allusion:${record.id}`,
      headword: record.headword ?? '',
      aliases,
      title: record.headword ?? '',
      author: null,
      work: null,
      chapter: null,
      dynasty: null,
      allusion_fact: cleanText(record.source_content),
      definition: definitions.join('；'),
      text: examples.length > 0 ? examples.join('\n') : cleanText(record.source_content),
      persons: [],
      places: [],
      citations: [],
      evidence_ids: [record.id],
      review_status: 'pending',
      source_id: record.source_id ?? 'allusion_resource_database',
      version: record.version ?? record.commit ?? 'unknown',
      license: record.license ?? 'MIT',
      license_url: licenseUrl(record.license ?? 'MIT'),
    };
  });
}

const fullLexiconPath = path.join(ROOT, 'dist/online/lexicon_full.json');
const fullLexiconDoc = existsSync(fullLexiconPath)
  ? JSON.parse(readFileSync(fullLexiconPath, 'utf8'))
  : null;
const fullLexiconRecords = Array.isArray(fullLexiconDoc?.records)
  ? fullLexiconDoc.records
  : Array.isArray(fullLexiconDoc)
    ? fullLexiconDoc
    : null;

const records = {
  poetry: buildPoetry(),
  lexicon: fullLexiconRecords ?? buildLexicon(),
  allusion: buildAllusion(),
};

const digest = createHash('sha256')
  .update(JSON.stringify(records))
  .digest('hex');
const bundle = {
  schema_version: '1.0.0',
  manifest: {
    index_id: 'gelv-online-real-index',
    package_version: `online-${digest.slice(0, 12)}`,
    package_digest: `sha256:${digest}`,
    stats: {
      poetry_records: records.poetry.length,
      lexicon_records: records.lexicon.length,
      allusion_records: records.allusion.length,
      tongjiazi_records: 0,
    },
  },
  records,
};

mkdirSync(path.dirname(outPath), { recursive: true });
writeFileSync(outPath, JSON.stringify(bundle));
const bytes = readFileSync(outPath).length;
console.log(
  `ONLINE_BUNDLE_OK path=${path.relative(ROOT, outPath)} bytes=${bytes} ` +
    `poetry=${records.poetry.length} lexicon=${records.lexicon.length} ` +
    `allusion=${records.allusion.length} version=${bundle.manifest.package_version}`,
);
