// Marks a test build's Safari extension (copy-extension.sh): its name in Safari's menus, and the app icon of that build
// ("DEV", "BETA") in the sizes the manifest asks for. Only the copy inside the app is changed.
//     node mark-extension.mjs <extension folder> <name> <icon of 1024 px>
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const [dir, name, icon] = process.argv.slice(2);
if (!dir || !name || !fs.existsSync(icon || '')) { console.error('Usage: node mark-extension.mjs <extension folder> <name> <icon>'); process.exit(1); }
const file = path.join(dir, 'manifest.json'), manifest = JSON.parse(fs.readFileSync(file, 'utf8'));
manifest.name = name;
if (manifest.short_name) manifest.short_name = name;
if (manifest.action) manifest.action.default_title = name;
for (const set of [manifest.icons, manifest.action && manifest.action.default_icon]) {
    for (const [size, target] of Object.entries(set || {})) execFileSync('sips', ['-z', size, size, icon, '--out', path.join(dir, target)], { stdio: 'ignore' });
}
fs.writeFileSync(file, JSON.stringify(manifest, null, 2) + '\n');
console.log(`marked the extension as ${name}`);
