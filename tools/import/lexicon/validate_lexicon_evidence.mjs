import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(scriptDir, '../../..');
const outputDir = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(root, 'data/fixtures/lexicon');

const require = createRequire(import.meta.url);
const ajvPath = require.resolve('ajv/dist/2020.js', { paths: [root] });
const formatsPath = require.resolve('ajv-formats', { paths: [root] });
const Ajv2020 = (await import(pathToFileURL(ajvPath).href)).default;
const addFormats = (await import(pathToFileURL(formatsPath).href)).default;
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);

const commonPath = path.join(root, 'packages/contracts/ai/schemas/common.schema.json');
const evidenceSchemaPath = path.join(
  root,
  'packages/contracts/ai/schemas/evidence.schema.json',
);
const commonSchema = JSON.parse(readFileSync(commonPath, 'utf8'));
const evidenceSchema = JSON.parse(readFileSync(evidenceSchemaPath, 'utf8'));
ajv.addSchema(commonSchema);
ajv.addSchema(evidenceSchema);
const validateEvidence = ajv.getSchema(evidenceSchema.$id);
if (!validateEvidence) {
  throw new Error('无法编译 DS-006 evidence.schema.json');
}

const originalDoc = JSON.parse(
  readFileSync(path.join(outputDir, 'lexicon_original_layer.json'), 'utf8'),
);
const curatedDoc = JSON.parse(
  readFileSync(path.join(outputDir, 'lexicon_curated_layer.json'), 'utf8'),
);
const evidenceDoc = JSON.parse(
  readFileSync(path.join(outputDir, 'lexicon_evidence.json'), 'utf8'),
);

const problems = [];
const evidenceRecords = evidenceDoc.evidence;
if (!Array.isArray(evidenceRecords)) {
  problems.push('lexicon_evidence.json 缺少 evidence 数组');
}

const evidenceIds = new Set();
for (const [index, evidence] of (evidenceRecords ?? []).entries()) {
  const label = evidence?.evidence_id ?? `index ${index}`;
  if (!validateEvidence(evidence)) {
    problems.push(`${label}: ${ajv.errorsText(validateEvidence.errors)}`);
  }
  if (evidenceIds.has(label)) {
    problems.push(`${label}: evidence_id 重复`);
  }
  evidenceIds.add(label);

  if (
    !['zh_wikisource', 'zh_wiktionary'].includes(evidence.source_id) ||
    evidence.trust !== 'untrusted_external' ||
    evidence.trust_level !== 'untrusted' ||
    evidence.untrusted !== true ||
    evidence.instruction_isolation !== true
  ) {
    problems.push(`${label}: 来源或不可信外部内容标记不符合 DS-004 约束`);
  }
}

function checkLayer(document, expectedLayer, textField, outputLabel) {
  if (document.layer !== expectedLayer) {
    problems.push(`${outputLabel}: layer 应为 ${expectedLayer}`);
  }
  if (!Array.isArray(document.records)) {
    problems.push(`${outputLabel}: 缺少 records 数组`);
    return;
  }
  const forbiddenField = textField === 'text' ? 'definition' : 'text';
  for (const record of document.records) {
    const label = `${outputLabel}/${record.id ?? '<missing>'}`;
    if (record.layer !== expectedLayer) {
      problems.push(`${label}: 记录 layer 错误`);
    }
    if (!record.source_id || !record.license || !record.license_url) {
      problems.push(`${label}: 缺少来源或许可证字段`);
    }
    if (!Array.isArray(record.evidence_ids) || record.evidence_ids.length === 0) {
      problems.push(`${label}: 缺少 evidence_ids`);
    } else {
      for (const id of record.evidence_ids) {
        if (!evidenceIds.has(id)) {
          problems.push(`${label}: evidence_id 不存在 ${id}`);
        }
      }
    }
    if (!record[textField]) {
      problems.push(`${label}: 缺少 ${textField}`);
    }
    if (Object.hasOwn(record, forbiddenField)) {
      problems.push(`${label}: 层隔离失败，包含禁止字段 ${forbiddenField}`);
    }
    for (const id of record.supporting_original_evidence_ids ?? []) {
      if (!evidenceIds.has(id)) {
        problems.push(`${label}: 支撑证据不存在 ${id}`);
      }
    }
  }
}

checkLayer(originalDoc, 'original_text', 'text', 'original_layer');
checkLayer(curatedDoc, 'curated_definition', 'definition', 'curated_layer');

if (problems.length > 0) {
  for (const problem of problems) {
    console.error(`LEXICON_FAIL ${problem}`);
  }
  process.exit(1);
}

console.log(
  `LEXICON_EVIDENCE_OK evidence=${evidenceRecords.length} original=${originalDoc.records.length} curated=${curatedDoc.records.length}`,
);
