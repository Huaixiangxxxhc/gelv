import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(scriptDir, '../..');
const manifestPath = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(root, 'data/release/poetry-core/manifest.json');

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

const schemaDir = path.join(root, 'packages/contracts/core/schemas');
const common = JSON.parse(
  readFileSync(path.join(schemaDir, 'common.schema.json'), 'utf8'),
);
const dataset = JSON.parse(
  readFileSync(path.join(schemaDir, 'dataset-version.schema.json'), 'utf8'),
);
ajv.addSchema(common);
ajv.addSchema(dataset);
const validate = ajv.getSchema(dataset.$id);
const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));

if (!validate(manifest)) {
  console.error(`MANIFEST_SCHEMA_FAIL ${ajv.errorsText(validate.errors)}`);
  process.exit(1);
}

console.log(
  `MANIFEST_SCHEMA_OK dataset_id=${manifest.dataset_id} version=${manifest.version} components=${manifest.components.length}`,
);
