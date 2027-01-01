import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(scriptDir, '../../..');
const normalizedPath = path.resolve(
  process.argv[2] ?? path.join(root, 'data/fixtures/chars/unihan_normalized.json'),
);
const schemaDir = path.join(root, 'packages/contracts/core/schemas');

const Ajv2020 = (await import('ajv/dist/2020.js')).default;
const addFormats = (await import('ajv-formats')).default;
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);

const commonSchema = JSON.parse(
  readFileSync(path.join(schemaDir, 'common.schema.json'), 'utf8'),
);
const charReadingSchema = JSON.parse(
  readFileSync(path.join(schemaDir, 'char-reading.schema.json'), 'utf8'),
);
ajv.addSchema(commonSchema);
ajv.addSchema(charReadingSchema);
const validate = ajv.getSchema(charReadingSchema.$id);
if (!validate) {
  throw new Error('无法编译 char-reading.schema.json');
}

const records = JSON.parse(readFileSync(normalizedPath, 'utf8'));
if (!Array.isArray(records)) {
  throw new Error('unihan_normalized.json 顶层必须是记录数组');
}

let failures = 0;
for (const [index, record] of records.entries()) {
  if (!validate(record)) {
    failures += 1;
    const label = record?.unicode ?? `index ${index}`;
    console.error(`${label}: ${ajv.errorsText(validate.errors)}`);
  }
}

if (failures > 0) {
  console.error(`AJV_FAIL: ${failures}/${records.length} 条记录未通过 char-reading.schema.json`);
  process.exit(1);
}

console.log(`AJV_OK: ${records.length} 条记录全部通过 char-reading.schema.json`);
