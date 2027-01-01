import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(scriptDir, '../../..');
const spectrumPath = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(root, 'data/fixtures/real/spectrum/spectrum_normalized.json');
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
        if (existsSync(candidate)) return candidate;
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

const schemaDir = path.join(root, 'packages/contracts/core/schemas');
const common = JSON.parse(
  readFileSync(path.join(schemaDir, 'common.schema.json'), 'utf8'),
);
const spectrumSchema = JSON.parse(
  readFileSync(path.join(schemaDir, 'spectrum.schema.json'), 'utf8'),
);
ajv.addSchema(common);
ajv.addSchema(spectrumSchema);
const validate = ajv.getSchema(spectrumSchema.$id);
const spectrum = JSON.parse(readFileSync(spectrumPath, 'utf8'));

if (!validate(spectrum)) {
  console.error(`SPECTRUM_FAIL ${ajv.errorsText(validate.errors)}`);
  process.exit(1);
}

console.log(
  `SPECTRUM_SCHEMA_OK tunes=${spectrum.tunes.length} variants=${spectrum.tunes.reduce((sum, tune) => sum + tune.variants.length, 0)}`,
);
