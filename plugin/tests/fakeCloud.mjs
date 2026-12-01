// A stand-in for byPhil's cloud routes (byphilapi src/routes/cloud.js): the same addresses, answers and refusals.
export function createFakeCloud({ pass = true, token = 'session', quota = 1e9, available = true } = {}) {
  const files = new Map(), log = [];
  const state = { pass, token, quota, available };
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
    const cur = files.get(path);
    if (method === 'GET') return cur ? new Response(cur.body, { status: 200, headers: { etag: `"${cur.etag}"` } }) : no(404, 'not_found');
    if (method === 'DELETE') { files.delete(path); return json({ success: true, removed: !!cur }); }
    const body = new Uint8Array(init.body);
    if (!(path.endsWith('meta.json') || (body[0] === 1 && body.length >= 29))) return no(415, 'not_encrypted');
    if (h['if-none-match'] === '*' && cur) return no(412, 'conflict');
    if (h['if-match'] && (!cur || `"${cur.etag}"` !== h['if-match'])) return no(412, 'conflict');
    if (body.length > state.quota) return no(507, 'full');
    const etag = 'e' + (++n);
    files.set(path, { body, etag, mt: Date.now() + n });
    return json({ success: true, etag });
  }
  return { files, log, state, fetchFn };
}
