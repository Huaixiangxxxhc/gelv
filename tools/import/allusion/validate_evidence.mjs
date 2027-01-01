import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(scriptDir, '../../..');
const outputDir = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(root, 'data/fixtures/allusion');

const require = createRequire(import.meta.url);
const ajvPath = require.resolve('ajv/dist/2020.js', { paths: [root] });
const formatsPath = require.resolve('ajv-formats', { paths: [root] });
const Ajv2020 = (await import(pathToFileURL(ajvPath).href)).default;
const addFormats = (await import(pathToFileURL(formatsPath).href)).default;
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);

const commonSchema = JSON.parse(
  readFileSync(
    path.join(root, 'packages/contracts/ai/schemas/common.schema.json'),
    'utf8',
  ),
);
const evidenceSchema = JSON.parse(
  readFileSync(
    path.join(root, 'packages/contracts/ai/schemas/evidence.schema.json'),
    'utf8',
  ),
);
ajv.addSchema(commonSchema);
ajv.addSchema(evidenceSchema);
const validateEvidence = ajv.getSchema(evidenceSchema.$id);
if (!validateEvidence) {
  throw new Error('无法编译 DS-006 evidence.schema.json');
}

const gate = JSON.parse(
  readFileSync(path.join(outputDir, 'allusion_gate_report.json'), 'utf8'),
);
const allusion = JSON.parse(
  readFileSync(path.join(outputDir, 'allusion_normalized.json'), 'utf8'),
);
const tongjiazi = JSON.parse(
  readFileSync(path.join(outputDir, 'tongjiazi_normalized.json'), 'utf8'),
);
const evidenceDoc = JSON.parse(
  readFileSync(path.join(outputDir, 'allusion_tongjiazi_evidence.json'), 'utf8'),
);

const problems = [];
const gateById = new Map(
  gate.candidate_decisions.map((item) => [item.source_id, item]),
);
if (gateById.get('allusion_resource_database')?.decision !== 'denied') {
  problems.push('门禁未拒绝 allusion_resource_database');
}

const evidenceRecords = evidenceDoc.evidence;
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
    evidence.source_id === 'allusion_resource_database' ||
    evidence.trust !== 'untrusted_external' ||
    evidence.trust_level !== 'untrusted' ||
    evidence.untrusted !== true ||
    evidence.instruction_isolation !== true
  ) {
    problems.push(`${label}: 禁用来源或不可信标记不符合约束`);
  }
}

function checkRecords(label, records) {
  for (const record of records) {
    const recordLabel = `${label}/${record.id ?? '<missing>'}`;
    if (
      record.source_id === 'allusion_resource_database' ||
      !record.source_id ||
      !record.version ||
      !record.license
    ) {
      problems.push(`${recordLabel}: 来源/版本/许可字段不完整或为禁用来源`);
    }
    if (record.fixture_only !== true || record.release_allowed !== false) {
      problems.push(`${recordLabel}: 必须标记 fixture_only=true 且 release_allowed=false`);
    }
    for (const evidenceId of record.evidence_ids ?? []) {
      if (!evidenceIds.has(evidenceId)) {
        problems.push(`${recordLabel}: evidence_id 不存在 ${evidenceId}`);
      }
    }
    for (const citation of record.citations ?? []) {
      if (!evidenceIds.has(citation.evidence_id)) {
        problems.push(`${recordLabel}: 书证 evidence_id 不存在`);
      }
    }
  }
}

checkRecords('allusion', allusion.records ?? []);
checkRecords('tongjiazi', tongjiazi.records ?? []);

if (problems.length > 0) {
  for (const problem of problems) {
    console.error(`ALLUSION_FAIL ${problem}`);
  }
  process.exit(1);
}

console.log(
  `ALLUSION_EVIDENCE_OK evidence=${evidenceRecords.length} allusion=${allusion.records.length} tongjiazi=${tongjiazi.records.length}`,
);
