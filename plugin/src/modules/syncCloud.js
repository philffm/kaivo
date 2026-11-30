// modules/syncCloud.js
// The store for a sync place in Kaivo Cloud: storage kept by byPhil for accounts with the Support Pass. Same interface as
// syncWebdav.js and syncS3.js (ping, put, get, remove, list; paths relative to the place's root), over byPhil's API with
// the account's session: no server to set up, no keys. Only encrypted places go there (syncService.js; the server
// refuses anything else), so what is stored cannot be read by anyone without the passphrase.
import { TargetError } from './targets/targetError.js';

export const CLOUD_API = 'https://api.byphil.eu';
export const CLOUD_CONNECTION = { id: 'cn_kaivocloud', name: 'Kaivo Cloud', service: 'cloud' };

const segs = (p) => String(p || '').split('/').filter(Boolean);
const bare = (e) => String(e || '').replace(/^W\//, '').replace(/"/g, '');
export const SIGN_IN = 'Sign in under Settings › Account to use Kaivo Cloud.';

/** What the server says → the error every sync screen understands (targets/targetError.js). */
function failure(status, body, retryAfter) {
    const code = body && body.code;
    const message = status === 401 ? SIGN_IN
        : status === 402 ? 'Kaivo Cloud needs the Support Pass.'
        : status === 507 ? 'Your cloud storage is full.'
        : status === 503 || code === 'not_set_up' ? 'Kaivo Cloud is not available yet.'
        : (body && body.error) || `The server answered ${status}.`;
    const kind = status === 401 ? 'auth' : status === 408 || status === 429 || (status >= 500 && status !== 507) ? 'retry' : 'permanent';
    return new TargetError({ kind, status, message, retryAfterMs: Number(retryAfter) > 0 ? Number(retryAfter) * 1000 : 0 });
}

export function createCloudClient({ getToken, apiBase = CLOUD_API, fetchFn = (...a) => globalThis.fetch(...a), timeoutMs = 60000 }) {
    return async function call(method, path, { body, headers = {}, bytes = false, missing = false } = {}) {
        const token = await getToken();
        if (!token) throw failure(401);
        let res;
        try {
            res = await fetchFn(apiBase + path, { method, headers: { ...headers, authorization: 'Bearer ' + token }, ...(body == null ? {} : { body }), cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(timeoutMs) });
        } catch (e) { throw new TargetError({ kind: 'retry', message: 'Kaivo Cloud did not answer. Check your connection.' }); }
        if (missing && res.status === 404) return null;
        if (!res.ok) throw failure(res.status, await res.json().catch(() => null), res.headers.get('retry-after'));
        if (bytes) return { bytes: new Uint8Array(await res.arrayBuffer()), etag: bare(res.headers.get('etag')) };
        return res.json();
    };
}

/** → { available, pass, used_bytes, quota_bytes, files }; { available: false } for a server without the cloud. */
export async function cloudStatus(opts) {
    const answer = await createCloudClient({ timeoutMs: 8000, ...opts })('GET', '/v1/cloud', { missing: true });
    return answer && answer.available ? answer : { available: false };
}

export function createCloudStore(cfg, opts = {}) {
    const call = createCloudClient(opts);
    const root = segs(cfg.root);
    const full = (path) => [...root, ...segs(path)].join('/');
    const fileUrl = (path) => '/v1/cloud/file?path=' + encodeURIComponent(full(path));
    return {
        async ping() {
            const s = await call('GET', '/v1/cloud', { missing: true });
            if (!s || !s.available) throw failure(503);
            if (!s.pass && !s.files) throw failure(402);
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
        async remove(path) { return !!(await call('DELETE', fileUrl(path))).removed; },
        async list(prefix = '') {
            const r = await call('GET', '/v1/cloud/list?prefix=' + encodeURIComponent(full(prefix)));
            const skip = root.length ? root.join('/').length + 1 : 0;
            return (r.files || []).map((f) => ({ path: String(f.path).slice(skip), etag: bare(f.etag), size: f.size, ...(f.modified ? { modified: f.modified } : {}) }));
        },
    };
}
