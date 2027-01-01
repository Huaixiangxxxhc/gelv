import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const evalDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(evalDir, '..');
const require = createRequire(import.meta.url);

function resolvePackage(prefix, relativeEntry, specifier) {
  const pnpmRoot = path.join(root, 'node_modules', '.pnpm');
  if (existsSync(pnpmRoot)) {
    for (const dir of readdirSync(pnpmRoot).sort()) {
      if (dir === prefix || dir.startsWith(`${prefix}@`)) {
        const candidate = path.join(
          pnpmRoot,
          dir,
          'node_modules',
          prefix,
          relativeEntry,
        );
        if (existsSync(candidate)) {
          return candidate;
        }
      }
    }
  }
  return require.resolve(specifier, { paths: [root] });
}

const ajvPath = resolvePackage('ajv', 'dist/2020.js', 'ajv/dist/2020.js');
const formatsPath = resolvePackage(
  'ajv-formats',
  'dist/index.js',
  'ajv-formats',
);
const Ajv2020 = (await import(pathToFileURL(ajvPath).href)).default;
const addFormats = (await import(pathToFileURL(formatsPath).href)).default;
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);

const schemaDir = path.join(root, 'packages/contracts/ai/schemas');
const coreCommon = JSON.parse(
  readFileSync(
    path.join(root, 'packages/contracts/core/schemas/common.schema.json'),
    'utf8',
  ),
);
const common = JSON.parse(
  readFileSync(path.join(schemaDir, 'common.schema.json'), 'utf8'),
);
const evidence = JSON.parse(
  readFileSync(path.join(schemaDir, 'evidence.schema.json'), 'utf8'),
);
const assistant = JSON.parse(
  readFileSync(path.join(schemaDir, 'assistant-response.schema.json'), 'utf8'),
);
ajv.addSchema(coreCommon);
ajv.addSchema(common);
ajv.addSchema(evidence);
ajv.addSchema(assistant);
const validateEvidence = ajv.getSchema(evidence.$id);
const validateAssistant = ajv.getSchema(assistant.$id);
if (!validateEvidence || !validateAssistant) {
  throw new Error('无法编译 DS-006 回答或证据 schema');
}

const answersDoc = JSON.parse(
  readFileSync(path.join(evalDir, 'example_answers/positive_answers.json'), 'utf8'),
);
const problems = [];
let evidenceCount = 0;
for (const envelope of answersDoc.answers) {
  if (!validateAssistant(envelope.answer)) {
    problems.push(`${envelope.case_id} answer: ${ajv.errorsText(validateAssistant.errors)}`);
  }
  for (const evidenceRecord of envelope.answer.evidence ?? []) {
    evidenceCount += 1;
    if (!validateEvidence(evidenceRecord)) {
      problems.push(
        `${envelope.case_id}/${evidenceRecord.evidence_id}: ${ajv.errorsText(validateEvidence.errors)}`,
      );
    }
  }
}

if (problems.length > 0) {
  for (const problem of problems) {
    console.error(`EVAL_CONTRACT_FAIL ${problem}`);
  }
  process.exit(1);
}

console.log(
  `EVAL_CONTRACT_OK answers=${answersDoc.answers.length} evidence=${evidenceCount}`,
);
