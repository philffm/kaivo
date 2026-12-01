// A stand-in for byPhil's cloud routes (byphilapi src/routes/cloud.js): the same addresses, answers and refusals.
export function createFakeCloud({ pass = true, token = 'session', quota = 1e9, available = true, noBatch = !!process.env.AISH_CLOUD_OLD, noUpload = false } = {}) {
  const files = new Map(), log = [];
  const state = { pass, token, quota, available, noBatch, noUpload };   // noUpload: bundles come, but are not taken
  let n = 0;
  const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
  const no = (status, code) => json({ success: false, code, error: code }, status);
  async function fetchFn(url, init = {}) {
    const u = new URL(url), method = init.method || 'GET', h = init.headers || {};
    const path = u.searchParams.get('path') || '';
    log.push(`${method} ${u.pathname} ${path || u.searchParams.get('prefix') || ''}`);
    if (!state.available) return no(404, 'not_found');
    if (h.authorization !== 'Bearer ' + state.token) return no(401, 'unauthorized');
    if (u.pathname === '/v1/cloud' && method === 'DELETE') {
      if (JSON.parse(init.body ? new TextDecoder().decode(init.body instanceof Uint8Array ? init.body : new TextEncoder().encode(init.body)) : '{}').confirmation !== 'DELETE') return no(400, 'confirm');
      // `state.keeps`: a deletion that broke off and left that many files behind, once
      const gone = [...files.keys()].slice(state.keeps || 0);
      state.keeps = 0;
      for (const k of gone) files.delete(k);
      return json({ success: true, removed: gone.length });
    }
    if (u.pathname === '/v1/cloud') return json({ success: true, available: true, pass: state.pass, files: files.size, used_bytes: 0, quota_bytes: state.quota });
    if (!state.pass && (method === 'PUT' || !files.size)) return no(402, 'pass_required');
    if (u.pathname === '/v1/cloud/list') {
      const dir = u.searchParams.get('prefix') ? u.searchParams.get('prefix') + '/' : '';
      return json({ success: true, files: [...files].filter(([k]) => k.startsWith(dir) && !k.slice(dir.length).includes('/')).map(([k, f]) => ({ path: k, etag: f.etag, size: f.body.length, modified: f.mt })) });
    }
    if (u.pathname === '/v1/cloud/files' && method === 'POST') {
      if (state.noBatch) return no(404, 'not_found');
      const asked = JSON.parse(typeof init.body === 'string' ? init.body : new TextDecoder().decode(init.body)).paths;
      let total = 0;
      const list = asked.map((p) => { const f = files.get(p); if (!f) return { path: p, status: 'gone' }; if (total + f.body.length > (state.answerBytes || 4e6)) return { path: p, status: 'left' }; total += f.body.length; return { path: p, status: 'ok', etag: f.etag, size: f.body.length, body: f.body }; });
      const head = new TextEncoder().encode(JSON.stringify(list.map(({ body, ...rest }) => rest)));
      const out = new Uint8Array(4 + head.length + total);
      new DataView(out.buffer).setUint32(0, head.length); out.set(head, 4);
      let at = 4 + head.length;
      for (const f of list) if (f.body) { out.set(f.body, at); at += f.body.length; }
      return new Response(out, { status: 200, headers: { 'content-type': 'application/octet-stream' } });
    }
    if (u.pathname === '/v1/cloud/files' && method === 'PUT') {
      if (state.noBatch || state.noUpload) return no(404, 'not_found');
      const body = new Uint8Array(init.body), length = new DataView(body.buffer, body.byteOffset).getUint32(0);
      let at = 4 + length;
      const out = JSON.parse(new TextDecoder().decode(body.subarray(4, at))).map((f) => {
        const bytes = body.slice(at, at + f.size); at += f.size;
        const status = write(f.path, bytes, f.ifNoneMatch, f.ifMatch && `"${f.ifMatch}"`);
        if (status.etag) log.push(`WRITE ${f.path}`);
        return status.etag ? { path: f.path, status: 'ok', etag: status.etag } : { path: f.path, status: status.code === 'not_encrypted' ? 'refused' : status.code };
      });
      if (at !== body.length) return no(400, 'bad_batch');
      return json({ success: true, files: out });
    }
    const cur = files.get(path);
    if (method === 'GET') return cur ? new Response(cur.body, { status: 200, headers: { etag: `"${cur.etag}"` } }) : no(404, 'not_found');
    if (method === 'DELETE') { files.delete(path); return json({ success: true, removed: !!cur }); }
    const done = write(path, new Uint8Array(init.body), h['if-none-match'], h['if-match']);
    return done.etag ? json({ success: true, etag: done.etag }) : no(done.http, done.code);
  }
  /** One file, as the server takes it → { etag }, or why not. */
  function write(path, body, ifNoneMatch, ifMatch) {
    const cur = files.get(path);
    if (!(path.endsWith('meta.json') || (body[0] === 1 && body.length >= 29))) return { http: 415, code: 'not_encrypted' };
    if (ifNoneMatch === '*' && cur) return { http: 412, code: 'conflict' };
    if (ifMatch && (!cur || `"${cur.etag}"` !== ifMatch)) return { http: 412, code: 'conflict' };
    if (body.length > state.quota) return { http: 507, code: 'full' };
    const etag = 'e' + (++n);
    files.set(path, { body, etag, mt: Date.now() + n });
    return { etag };
  }
  return { files, log, state, fetchFn };
}
