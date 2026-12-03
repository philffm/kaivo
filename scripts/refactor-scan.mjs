#!/usr/bin/env node
// scripts/refactor-scan.mjs — the numbers the weekly refactoring starts from (REFACTORING.md). Reads only; changes nothing,
// asks no network.  npm run refactor:scan            (SINCE=28 sets the window in days for growth and scope)
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { execFileSync } from 'node:child_process';

const ROOT = path.join(path.dirname(new URL(import.meta.url).pathname), '..');
const DAYS = Number(process.env.SINCE) || 28;
const run = (cmd, args) => { try { return execFileSync(cmd, args, { cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 27, stdio: ['ignore', 'pipe', 'pipe'] }); } catch (e) { return String(e.stdout || ''); } };
const git = (...a) => run('git', a).split('\n').filter(Boolean);
const ignored = (p) => { try { execFileSync('git', ['check-ignore', '-q', p], { cwd: ROOT }); return true; } catch { return false; } };
const tracked = git('ls-files').filter((f) => fs.existsSync(path.join(ROOT, f)));
const read = (f) => fs.readFileSync(path.join(ROOT, f), 'utf8');
const code = tracked.filter((f) => /\.(m?js|cjs|ts|tsx|html|swift|lua|kt)$/.test(f));
const text = new Map(code.map((f) => [f, read(f)]));
const own = (f) => /^(plugin\/src|mobile\/ios\/(App|Extension|ShareExtension)|mobile\/android\/.*\/java|koreader\/aish\.koplugin)\/.*\.(js|css|html|swift|lua|kt)$/.test(f) && !/\/(lib|vendor|_locales)\/|wordlist/.test(f);
const lines = (f) => read(f).split('\n').length;
const out = (s = '') => console.log(s);
const head = (t) => out(`\n## ${t}\n`);
const list = (rows, max = 15) => { rows.slice(0, max).forEach((r) => out('- ' + r)); if (rows.length > max) out(`- … and ${rows.length - max} more`); if (!rows.length) out('- nothing'); };
const base = (git('rev-list', '-1', `--before=${DAYS}.days`, 'HEAD')[0]) || '';
const daysAgo = (iso) => Math.round((Date.now() - new Date(iso)) / 864e5);
const lastChange = (f) => git('log', '-1', '--format=%cs', '--', f)[0] || '';

out(`# Refactoring scan, ${new Date().toLocaleDateString('sv')} (window: ${DAYS} days)`);

head('Scope: how much grew');
const area = (f) => (f.startsWith('plugin/src/') ? 'extension' : f.startsWith('mobile/ios/') ? 'ios' : f.startsWith('mobile/android/') ? 'android' : f.startsWith('koreader/') ? 'koreader' : f.startsWith('plugin/tests/') ? 'extension tests' : '');
if (base) {
  const grew = new Map();
  for (const l of git('diff', '--numstat', base, 'HEAD')) {
    const [a, d, f] = l.split('\t');
    if (a === '-' || !/\.(js|mjs|cjs|css|html|swift|lua|kt)$/.test(f) || /\/(lib|vendor)\/|wordlist/.test(f) || !area(f)) continue;
    const g = grew.get(area(f)) || [0, 0]; g[0] += +a; g[1] += +d; grew.set(area(f), g);
  }
  list([...grew].sort((x, y) => (y[1][0] - y[1][1]) - (x[1][0] - x[1][1])).map(([k, [a, d]]) => `${k}: +${a} / -${d} lines (net ${a - d})`));
  const then = (f) => run('git', ['show', `${base}:${f}`]);
  const json = (s) => { try { return JSON.parse(s); } catch { return {}; } };
  out('');
  const perms = (m) => [...(m.permissions || []), ...(m.optional_permissions || []), ...(m.host_permissions || []), ...(m.optional_host_permissions || [])];
  const mf = 'plugin/platforms/chrome/manifest.json';
  const added = perms(json(read(mf))).filter((p) => !perms(json(then(mf))).includes(p));
  out(`- new Chrome permissions: ${added.join(', ') || 'none'}`);
  const deps = (p) => Object.keys({ ...p.dependencies, ...p.devDependencies });
  out(`- new npm packages: ${deps(json(read('package.json'))).filter((d) => !deps(json(then('package.json'))).includes(d)).join(', ') || 'none'}`);
  const count = (s) => Object.keys(json(s)).length;
  const en = 'plugin/src/_locales/en/messages.json';
  out(`- interface strings (each needs every language): ${count(then(en))} → ${count(read(en))}`);
  const then_ = new Set(git('ls-tree', '-r', '--name-only', base));
  const fresh = tracked.filter((f) => own(f) && !then_.has(f));
  out(`- new source files: ${fresh.length}`);
  const tops = [...new Set(tracked.map((f) => f.split('/')[0]))].filter((t) => ![...then_].some((f) => f === t || f.startsWith(t + '/')));
  out(`- new entries in the root folder: ${tops.join(', ') || 'none'}`);
  const feats = git('log', `--since=${DAYS}.days`, '--format=%s').filter((s) => /^feat/.test(s)).length;
  const fixes = git('log', `--since=${DAYS}.days`, '--format=%s').filter((s) => /^(fix|refactor|test|chore|perf)/.test(s)).length;
  out(`- commits: ${feats} features, ${fixes} fixes / refactors / tests / chores`);
}

head('Modularize: large files (over 800 lines) and how often they changed');
const churn = new Map();
for (const f of git('log', `--since=${DAYS}.days`, '--name-only', '--pretty=format:')) churn.set(f, (churn.get(f) || 0) + 1);
list(tracked.filter(own).map((f) => [f, lines(f)]).filter(([, n]) => n > 800).sort((a, b) => b[1] * ((churn.get(b[0]) || 0) + 1) - a[1] * ((churn.get(a[0]) || 0) + 1)).map(([f, n]) => `${f}: ${n} lines, ${churn.get(f) || 0} commits`));

head('Modularize: long functions in the extension (over 150 lines)');
try {
  const acorn = createRequire(path.join(ROOT, 'package.json'))('acorn');
  const long = [];
  const walk = (n, f, name) => {
    if (!n || typeof n.type !== 'string') return;
    if (/Function/.test(n.type) && n.loc) { const len = n.loc.end.line - n.loc.start.line + 1; const id = (n.id && n.id.name) || name || '(anonymous)'; if (len > 150) long.push([len, `${f}:${n.loc.start.line} ${id}: ${len} lines`]); }
    for (const [k, v] of Object.entries(n)) { if (k === 'loc') continue; const nm = n.type === 'VariableDeclarator' ? n.id.name : n.type === 'Property' || n.type === 'MethodDefinition' ? n.key && n.key.name : undefined; if (Array.isArray(v)) v.forEach((c) => walk(c, f, nm)); else if (v && typeof v.type === 'string') walk(v, f, nm); }
  };
  for (const f of tracked.filter((x) => own(x) && x.endsWith('.js'))) { try { walk(acorn.parse(read(f), { ecmaVersion: 'latest', sourceType: 'module', locations: true }), f); } catch { /* a script that is no module */ } }
  list(long.sort((a, b) => b[0] - a[0]).map((x) => x[1]));
} catch { out('- skipped: acorn is not installed (npm install)'); }

head('Dead code: exports of the extension');
const words = new Map();
for (const [f, s] of text) for (const w of new Set(s.match(/[A-Za-z_$][A-Za-z0-9_$]*/g) || [])) { if (!words.has(w)) words.set(w, []); words.get(w).push(f); }
const dead = []; let local = 0;
for (const [f, s] of text) {
  if (!own(f) || !f.startsWith('plugin/src/') || !f.endsWith('.js')) continue;
  for (const m of s.matchAll(/^export (?:async )?(?:function\*?|const|let|class) ([A-Za-z0-9_$]+)/gm)) {
    if (words.get(m[1]).length > 1) continue;
    if (s.split(new RegExp(`(?<![A-Za-z0-9_$])${m[1].replace(/\$/g, '\\$')}(?![A-Za-z0-9_$])`)).length === 2) dead.push(`${f}: ${m[1]}`); else local++;
  }
}
out(`Never used (check, then delete): ${dead.length}`); list(dead, 30);
out(`\nUsed only in their own file (the \`export\` can go): ${local}`);
out(`Unused CSS selectors: \`node plugin/scripts/css-unused.mjs\` · unused files and packages: \`npm run knip\``);

head('Documents');
const docs = tracked.filter((f) => f.endsWith('.md') && !/node_modules|\/dist\/|THIRD_PARTY|report\.md$/.test(f));
const all = new Set(tracked);
const broken = [];
for (const f of docs.filter((d) => !/CHANGELOG|AUDIT|\/adr\//.test(d))) {
  const s = read(f);
  for (const m of s.matchAll(/\]\((?!https?:|mailto:|#)([^)\s#]+)[^)]*\)|`((?:[\w.-]+\/)+[\w.-]+\.(?:m?js|cjs|json|md|swift|lua|kt|css|html|sh|py|yml))`/g)) {
    const ref = (m[1] || m[2]).replace(/^\.\//, '');
    if (/[*<>{}$]|NN|^[\w-]+\.[\w-]+\.(eu|com)\/|^\.(cursor|vscode)\//.test(ref)) continue;
    if (ignored(ref)) continue;   // built or local-only
    const tries = [path.join(path.dirname(f), ref), ref.replace(/^\//, '')];
    if (!tries.some((t) => all.has(t) || fs.existsSync(path.join(ROOT, t))) && !tracked.some((t) => t.endsWith('/' + ref))) broken.push(`${f} → ${ref}`);
  }
}
out('Paths named in a document that do not exist:'); list([...new Set(broken)], 25);
out('\nDocuments untouched for 45 days, and dated reports (audit, report):');
list([...docs, ...tracked.filter((f) => /^[^/]+\.txt$/.test(f))].map((f) => [f, lastChange(f)]).filter(([f, d]) => d && (daysAgo(d) > 45 || /AUDIT|changelog\.txt/.test(f))).sort((a, b) => a[1].localeCompare(b[1])).map(([f, d]) => `${f} (last change ${d})`), 25);
out('\nSame file name in several places (which one is the source?):');
const by = new Map(); for (const f of docs) { const k = path.basename(f).toLowerCase(); if (k !== 'readme.md') by.set(k, [...(by.get(k) || []), f]); }
list([...by].filter(([, v]) => v.length > 1).map(([, v]) => v.join(' · ')));

head('Out of date');
const version = JSON.parse(read('current_version.json')).version;
out(`- version: current_version.json ${version}, newest CHANGELOG entry ${(read('CHANGELOG.md').match(/^## (\d+\.\d+\.\d+)/m) || [])[1] || '?'}`);
const unreleased = git('log', '--format=%h', '-1', '--grep', version, '--', 'current_version.json')[0] || git('log', '-1', '--format=%h', '--', 'current_version.json')[0];
out(`- commits since the version number last changed: ${git('rev-list', '--count', `${unreleased}..HEAD`)[0]}`);
const merged = git('branch', '--merged', 'origin/main', '--format=%(refname:short)').filter((b) => b !== 'main');
const open = git('for-each-ref', 'refs/heads', '--no-merged=origin/main', '--format=%(refname:short) %(committerdate:short)');
out(`- local branches already in main (can go): ${merged.length}`);
out(`- local branches not in main:`); list(open.map((b) => '  ' + b), 12);
out('- working trees:'); list(git('worktree', 'list').map((w) => `  ${w}`), 8);
out('- packages and vendored libraries need the network: `npm outdated`, `npm run libs:check`');

head('Loose ends');
const marks = [];
for (const f of tracked.filter(own)) read(f).split('\n').forEach((l, i) => { if (/\b(TODO|FIXME|XXX|HACK)\b/.test(l)) marks.push(`${f}:${i + 1} ${l.trim().slice(0, 90)}`); });
out(`TODO / FIXME / HACK: ${marks.length}`); list(marks, 10);
const logs = tracked.filter((f) => own(f) && f.endsWith('.js')).map((f) => [f, (read(f).match(/\bconsole\.log\(/g) || []).length]).filter(([, n]) => n).sort((a, b) => b[1] - a[1]);
out(`\nconsole.log in shipped code: ${logs.reduce((s, [, n]) => s + n, 0)}`); list(logs.map(([f, n]) => `${f}: ${n}`), 6);
const skipped = tracked.filter((f) => /tests?\//i.test(f) && /\.(mjs|cjs|js|swift)$/.test(f)).filter((f) => /\b(it|test|describe)\.(skip|only)\(|XCTSkip\(/.test(read(f)));
out('\nTest files that skip or single out tests:'); list(skipped, 10);

head('Weight and hygiene');
const sizes = tracked.map((f) => [f, fs.statSync(path.join(ROOT, f)).size]);
out(`- tracked files: ${tracked.length}, ${(sizes.reduce((s, [, n]) => s + n, 0) / 1048576).toFixed(0)} MB`);
const heavy = new Map(); for (const [f, n] of sizes) { const k = f.split('/').slice(0, 3).join('/'); heavy.set(k, (heavy.get(k) || 0) + n); }
list([...heavy].sort((a, b) => b[1] - a[1]).slice(0, 6).map(([k, n]) => `${k}: ${(n / 1048576).toFixed(1)} MB`));
const risky = tracked.filter((f) => /(^|\/)(\.env(\..*)?|.*\.(pem|p12|jks|keystore|mobileprovision)|Local\.xcconfig|credentials.*\.json)$/i.test(f) && !/example|sample/i.test(f));
out(`- tracked files that look like secrets: ${risky.join(', ') || 'none'}`);
