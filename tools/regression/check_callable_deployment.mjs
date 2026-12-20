import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import path from 'node:path';

// Read-only release check. Supply the actual target project explicitly.
const [project, mode] = process.argv.slice(2);
if (!project || !['gateway', 'direct'].includes(mode) || (mode === 'gateway' && project !== 'suisakhi-uat')) {
  console.error('Usage: node tools/regression/check_callable_deployment.mjs PROJECT_ID gateway|direct');
  process.exit(2);
}
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const index = readFileSync(path.join(root, 'firebase/functions/index.js'), 'utf8');
const lifecycle = readFileSync(path.join(root, 'lib/services/order_lifecycle_service.dart'), 'utf8');
const exported = new Set([...index.matchAll(/exports\.([A-Za-z0-9]+)\s*=/g)].map(m => m[1]));
const required = new Set([...lifecycle.matchAll(/['"]([A-Za-z][A-Za-z0-9]+)['"]/g)]
    .map(m => m[1]).filter(name => exported.has(name)));
const gatewaySource = readFileSync(path.join(root, 'firebase/functions/workspace_operations.js'), 'utf8');
const gatewayRoutes = new Set([...gatewaySource.matchAll(/^  "([A-Za-z0-9]+)",/gm)].map(m => m[1]));
const list = (v2) => JSON.parse(execFileSync('gcloud', [
  'functions', 'list', ...(v2 ? ['--v2'] : []), '--regions=us-central1', `--project=${project}`, '--format=json',
], {encoding: 'utf8'}));
const deployed = new Map([...list(false), ...list(true)].map(item => [
  item.name.split('/').at(-1), item.state || item.status || '',
]));
const missing = mode === 'gateway'
  ? [...required].filter(name => !gatewayRoutes.has(name))
  : [...required].filter(name => deployed.get(name) !== 'ACTIVE');
if (mode === 'gateway' && (!deployed.has('workspaceOperationsV2') || deployed.get('workspaceOperationsV2') !== 'ACTIVE')) {
  missing.push('workspaceOperationsV2 (ACTIVE)');
}
if (missing.length) {
  console.error(`Release check failed for ${project}. Missing routes or endpoints: ${missing.sort().join(', ')}`);
  process.exit(1);
}
console.log(`Release check passed for ${project}. ${required.size} order lifecycle operations checked (${mode}).`);
