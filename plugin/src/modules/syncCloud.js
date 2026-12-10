// modules/syncCloud.js
// The store for a sync place in Kaivou Cloud: storage kept by byPhil for accounts with the Support Pass. Same interface as
// syncWebdav.js and syncS3.js (ping, put, get, remove, list; paths relative to the place's root), over byPhil's API with
// the account's session: no server to set up, no keys. Only encrypted places go there (syncService.js; the server
// refuses anything else), so what is stored cannot be read by anyone without the passphrase.
import { TargetError } from './targets/targetError.js';
import { createSafeFetch } from './targets/safeFetch.js';

export const CLOUD_API = 'https://api.byphil.eu';
export const CLOUD_CONNECTION = { id: 'cn_kaivocloud', name: 'Kaivou Cloud', service: 'cloud' };

const segs = (p) => String(p || '').split('/').filter(Boolean);
const bare = (e) => String(e || '').replace(/^W\//, '').replace(/"/g, '');
export const SIGN_IN = 'Sign in under Settings › Account to use Kaivou Cloud.';

/** What the server's answer means, as the error every sync screen understands (targets/targetError.js). */
function failure(error) {
    const status = (error && error.status) || 0;
    const plain = status === 401 ? SIGN_IN
        : status === 402 ? 'Kaivou Cloud needs the Support Pass.'
        : status === 412 ? 'The file changed since it was read.'
        : status === 413 ? 'This file is too large for Kaivou Cloud.'
        : status === 415 ? 'Kaivou Cloud takes encrypted places only.'
        : status === 429 ? 'Too many requests. Please wait a bit.'
        : status === 503 || status === 404 ? 'Kaivou Cloud is not available yet.'
        : status === 507 ? 'Your cloud storage is full.'
        : status === 0 ? 'Kaivou Cloud did not answer. Check your connection.'
        : `The server answered ${status}.`;
    const kind = status === 401 ? 'auth' : status === 507 ? 'permanent' : (error && error.kind) === 'auth' ? 'permanent' : (error && error.kind) || 'retry';
    return new TargetError({ kind, status, message: plain, retryAfterMs: (error && error.retryAfterMs) || 0 });
}
const MAX_BYTES = 17 * 1024 * 1024;   // the server takes files up to 16 MB

export function createCloudClient({ getToken, apiBase = CLOUD_API, fetchFn, timeoutMs = 60000 }) {
    // only byPhil's own address, no cookies, no redirects, bounded in time and size (plain http only for a local test server)
    const safe = createSafeFetch({ baseUrl: apiBase + '/', allowInsecureLan: /^http:/i.test(apiBase) }, { fetchFn, timeoutMs, maxBytes: MAX_BYTES });
    return async function call(method, path, { body, headers = {}, bytes = false, missing = false } = {}) {
        const token = await getToken();
        if (!token) throw failure({ status: 401 });
        let res;
        try {
            res = await safe(apiBase + path, { method, headers: { ...headers, authorization: 'Bearer ' + token }, ...(body == null ? {} : { body }) });
        } catch (e) {
            if (missing && e && e.status === 404) return null;
            throw failure(e);
        }
        if (bytes) return { bytes: res.bytes, etag: bare(res.headers && res.headers.get && res.headers.get('etag')) };
        return res.json();
    };
}

/** The answer of POST /v1/cloud/files: 4 bytes (length of the list, big-endian), the list as JSON, then the bytes of
 *  every 'ok' file in its order. → [{ path, status, etag, bytes }] */
export function unpackFiles(buffer) {
    const all = new Uint8Array(buffer);
    const broken = () => new TargetError({ kind: 'retry', message: 'Kaivou Cloud sent an answer that cannot be read.' });
    if (all.length < 4) throw broken();
    const length = ((all[0] << 24) | (all[1] << 16) | (all[2] << 8) | all[3]) >>> 0;
    let list;
    try { list = JSON.parse(new TextDecoder().decode(all.subarray(4, 4 + length))); } catch (_) { throw broken(); }
    if (!Array.isArray(list)) throw broken();
    let at = 4 + length;
    return list.map((f) => {
        if (!f || f.status !== 'ok') return f || {};
        const size = Number(f.size);
        if (!(size >= 0) || at + size > all.length) throw broken();
        const bytes = all.slice(at, at + size);
        at += size;
        return { ...f, bytes };
    });
}

/** The request of PUT /v1/cloud/files, framed like the answer above: 4 bytes | [{ path, size, ifMatch?, ifNoneMatch? }]
 *  as JSON | the bytes of every file, in the order of the list. */
export function packFiles(files) {
    const head = new TextEncoder().encode(JSON.stringify(files.map((f) => ({ path: f.path, size: f.body.length, ...(f.ifMatch ? { ifMatch: f.ifMatch } : {}), ...(f.ifNoneMatch ? { ifNoneMatch: f.ifNoneMatch } : {}) }))));
    const out = new Uint8Array(4 + head.length + files.reduce((sum, f) => sum + f.body.length, 0));
    new DataView(out.buffer).setUint32(0, head.length);
    out.set(head, 4);
    let at = 4 + head.length;
    for (const f of files) { out.set(f.body, at); at += f.body.length; }
    return out;
}

/** → { available, pass, used_bytes, quota_bytes, files }; { available: false } for a server without the cloud. */
export async function cloudStatus(opts) {
    const answer = await createCloudClient({ timeoutMs: 8000, ...opts })('GET', '/v1/cloud', { missing: true });
    return answer && answer.available ? answer : { available: false };
}

const WIPE_TIMEOUT_MS = 10 * 60 * 1000;   // the server deletes file by file
const WIPE_ROUNDS = 5;

/**
 * Deletes everything the account keeps in Kaivou Cloud, in every folder; it cannot be undone. Asked again until the cloud
 * says it is empty, because a request that broke off leaves files behind. → how many files the answers counted
 */
export async function wipeCloud(opts) {
    const call = createCloudClient({ timeoutMs: WIPE_TIMEOUT_MS, ...opts });
    let removed = 0, problem = null;
    for (let round = 0; round < WIPE_ROUNDS; round++) {
        try {
            const answer = await call('DELETE', '/v1/cloud', { body: JSON.stringify({ confirmation: 'DELETE' }), headers: { 'content-type': 'application/json' } });
            removed += answer.removed || 0;
            problem = null;
        } catch (e) {
            if (e.kind !== 'retry' || e.status === 503) throw e;
            problem = e;
        }
        if (!(await call('GET', '/v1/cloud')).files) return removed;
    }
    throw problem || new TargetError({ kind: 'retry', message: 'Not everything in Kaivou Cloud could be deleted. Try again.' });
}

export function createCloudStore(cfg, opts = {}) {
    const call = createCloudClient(opts);
    const root = segs(cfg.root);
    const full = (path) => [...root, ...segs(path)].join('/');
    const fileUrl = (path) => '/v1/cloud/file?path=' + encodeURIComponent(full(path));
    return {
        /** Everything of the account, not only this folder. */
        wipe: () => wipeCloud(opts),
        async ping() {
            const s = await call('GET', '/v1/cloud', { missing: true });
            if (!s || !s.available) throw failure({ status: 503 });
            if (!s.pass && !s.files) throw failure({ status: 402 });
            return true;
        },
        async put(path, body, { contentType = 'application/octet-stream', ifMatch, ifNoneMatch } = {}) {
            const headers = { 'content-type': contentType };
            if (ifMatch) headers['if-match'] = `"${ifMatch}"`;
            if (ifNoneMatch) headers['if-none-match'] = ifNoneMatch;
            const r = await call('PUT', fileUrl(path), { body: typeof body === 'string' ? new TextEncoder().encode(body) : body, headers });
            return { etag: bare(r.etag) };
        },
        async get(path) { return call('GET', fileUrl(path), { bytes: true, missing: true }); },
        /** Several files in one request → Map(path → { bytes, etag }, or null when it is not there); one the answer left
         *  out is not in the map. null: a server that cannot do this yet. */
        async getMany(paths) {
            const asked = new Map(paths.map((p) => [full(p), p]));
            const answer = await call('POST', '/v1/cloud/files', { body: JSON.stringify({ paths: [...asked.keys()] }), headers: { 'content-type': 'application/json' }, bytes: true, missing: true });
            if (!answer) return null;
            const out = new Map();
            for (const f of unpackFiles(answer.bytes)) {
                const path = asked.get(f.path);
                if (path === undefined) continue;
                if (f.status === 'ok') out.set(path, { bytes: f.bytes, etag: bare(f.etag) });
                else if (f.status === 'gone') out.set(path, null);
            }
            return out;
        },
        /** Several files written in one request: [{ path, body, ifMatch?, ifNoneMatch? }] → Map(path → { status, etag }),
         *  status 'ok', 'conflict', 'full', 'refused' or 'failed' for each on its own. null: a server that cannot do this yet. */
        async putMany(list) {
            const asked = new Map(list.map((f) => [full(f.path), f.path]));
            const answer = await call('PUT', '/v1/cloud/files', { body: packFiles(list.map((f) => ({ ...f, path: full(f.path) }))), headers: { 'content-type': 'application/octet-stream' }, missing: true });
            if (!answer) return null;
            const out = new Map();
            for (const f of answer.files || []) if (asked.has(f.path)) out.set(asked.get(f.path), { status: f.status, etag: bare(f.etag) });
            return out;
        },
        async remove(path) { return !!(await call('DELETE', fileUrl(path))).removed; },
        async list(prefix = '') {
            const r = await call('GET', '/v1/cloud/list?prefix=' + encodeURIComponent(full(prefix)));
            const skip = root.length ? root.join('/').length + 1 : 0;
            return (r.files || []).map((f) => ({ path: String(f.path).slice(skip), etag: bare(f.etag), size: f.size, ...(f.modified ? { modified: f.modified } : {}) }));
        },
    };
}
