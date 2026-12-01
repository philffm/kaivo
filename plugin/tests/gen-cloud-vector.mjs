// Writes fixtures/cloud-bundle-vector.json: one answer of POST /v1/cloud/files as byphilapi's own route makes it, which
// the extension (test200) and the Android app (CloudStoreTest) must both read. Run after the frame changes:
//   BYPHIL_API=<a checkout of byphilapi, with its packages> node plugin/tests/gen-cloud-vector.mjs
// then copy the file to mobile/android/app/src/test/resources/ (test208 compares the two).
import fs from 'fs'; import path from 'path'; import { createRequire } from 'module'; import { fileURLToPath, pathToFileURL } from 'url';
const api = process.env.BYPHIL_API;
if (!api) { console.error('Set BYPHIL_API to a checkout of byphilapi.'); process.exit(1); }
const req = createRequire(path.resolve(api, 'package.json'));
const { Hono } = await import(pathToFileURL(req.resolve('hono')).href);
const { registerCloudRoutes } = await import(pathToFileURL(path.resolve(api, 'src/routes/cloud.js')).href);
const files = [
    { path: 'kaivo-sync/r/one', status: 'ok', etag: 'e1', bytes: Buffer.from([1, 0, 10, 13, 255, 128, 7, 42]) },
    { path: 'kaivo-sync/r/none', status: 'gone' },
    { path: 'kaivo-sync/r/ü two', status: 'ok', etag: 'e2', bytes: Buffer.from(Array.from({ length: 300 }, (_, i) => (i * 7) % 256)) },
    { path: 'kaivo-sync/r/later', status: 'left' },
];
const app = new Hono();
registerCloudRoutes(app, { cloud: { async getMany() { return files; } }, maxFileBytes: 1e6, authenticate: async () => ({ ok: true, user: { id: 'x' } }) });
const res = await app.request('/v1/cloud/files', { method: 'POST', body: JSON.stringify({ paths: files.map((f) => f.path) }) });
const out = path.join(path.dirname(fileURLToPath(import.meta.url)), 'fixtures/cloud-bundle-vector.json');
fs.writeFileSync(out, JSON.stringify({
    about: 'One answer of POST /v1/cloud/files, made by byphilapi\'s own route; read by the extension and the Android app.',
    answer: Buffer.from(await res.arrayBuffer()).toString('base64'),
    files: files.map((f) => ({ path: f.path, status: f.status, ...(f.bytes ? { etag: f.etag, bytes: f.bytes.toString('base64') } : {}) })),
}, null, 1) + '\n');
console.log('written', out);
