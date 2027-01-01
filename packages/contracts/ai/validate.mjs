import { readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(scriptDir, '../../..');
const aiSchemaDir = path.join(scriptDir, 'schemas');
const coreSchemaDir = path.join(root, 'packages/contracts/core/schemas');
const samplesDir = path.join(scriptDir, 'samples');

const require = createRequire(import.meta.url);
const ajvPath = require.resolve('ajv/dist/2020.js', { paths: [root] });
const formatsPath = require.resolve('ajv-formats', { paths: [root] });
const Ajv2020 = (await import(pathToFileURL(ajvPath).href)).default;
const addFormats = (await import(pathToFileURL(formatsPath).href)).default;
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);

const schemaDirs = [coreSchemaDir, aiSchemaDir];
const aiSchemas = new Map();
const aiSchemasToCompile = [];
let schemaFailures = 0;

// 第一遍：先注册全部 schema，保证跨文件 $ref 在编译时可解析。
for (const directory of schemaDirs) {
  const files = readdirSync(directory)
    .filter((file) => file.endsWith('.schema.json'))
    .sort();
  for (const file of files) {
    const fullPath = path.join(directory, file);
    const schema = JSON.parse(readFileSync(fullPath, 'utf8'));
    const schemaName = file.replace(/\.schema\.json$/, '');
    if (!schema.$id) {
      schemaFailures += 1;
      console.error(`SCHEMA_FAIL ${schemaName}: 缺少 $id`);
      continue;
    }
    try {
      ajv.addSchema(schema);
    } catch (error) {
      schemaFailures += 1;
      console.error(`SCHEMA_FAIL ${schemaName}: ${error.message}`);
      continue;
    }
    if (directory === aiSchemaDir) {
      aiSchemas.set(schemaName, schema.$id);
      aiSchemasToCompile.push({ schemaName, schema });
    }
  }
}

// 第二遍：统一编译 AI 协议 schema。
for (const { schemaName, schema } of aiSchemasToCompile) {
  try {
    ajv.compile(schema);
    console.log(`SCHEMA_OK   ${schemaName}`);
  } catch (error) {
    schemaFailures += 1;
    console.error(`SCHEMA_FAIL ${schemaName}: ${error.message}`);
  }
}

const index = JSON.parse(readFileSync(path.join(samplesDir, 'index.json'), 'utf8'));
let caseFailures = 0;

for (const testCase of index.cases) {
  const schemaId = aiSchemas.get(testCase.schema);
  if (!schemaId) {
    caseFailures += 1;
    console.error(`CASE_FAIL   ${testCase.id}: 未知 schema ${testCase.schema}`);
    continue;
  }
  const validate = ajv.getSchema(schemaId);
  const samplePath = path.join(samplesDir, testCase.file);
  let sample;
  try {
    sample = JSON.parse(readFileSync(samplePath, 'utf8'));
  } catch (error) {
    caseFailures += 1;
    console.error(`CASE_FAIL   ${testCase.id}: JSON 解析失败：${error.message}`);
    continue;
  }

  const valid = validate(sample);
  const expectedValid = testCase.expect === 'valid';
  const passed = valid === expectedValid;
  if (passed) {
    console.log(
      `CASE_OK     ${testCase.id} -> ${testCase.schema} (expect ${testCase.expect})`,
    );
  } else {
    caseFailures += 1;
    const detail = valid ? '预期拒绝但校验通过' : ajv.errorsText(validate.errors);
    console.error(
      `CASE_FAIL   ${testCase.id} -> ${testCase.schema} (expect ${testCase.expect}): ${detail}`,
    );
  }
}

console.log(
  `SUMMARY schemas=${aiSchemas.size} schemaFailures=${schemaFailures} cases=${index.cases.length} caseFailures=${caseFailures}`,
);
process.exit(schemaFailures === 0 && caseFailures === 0 ? 0 : 1);
