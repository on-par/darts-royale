// Names every file by its contents in one manifest, so browsers may keep them for ever and still notice a new build.
import { readdirSync, readFileSync, writeFileSync, statSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
const dist = process.argv[2], hash = {};
const walk = d => readdirSync(join(dist, d)).flatMap(n => { const p = d ? d + '/' + n : n; return statSync(join(dist, p)).isDirectory() ? walk(p) : [p]; });
for (const p of walk('').filter(p => !/^(index\.html|_headers|version\.js|\.)/.test(p))) {
  hash[p] = createHash('sha256').update(readFileSync(join(dist, p))).digest('hex').slice(0, 10);
  const mb = statSync(join(dist, p)).size / 1048576; if (mb > 25) throw new Error(`${p} is ${mb.toFixed(1)} MB; Cloudflare Pages takes 25`);
}
const all = createHash('sha256').update(JSON.stringify(hash)).digest('hex').slice(0, 10);
const html = readFileSync(join(dist, 'index.html'), 'utf8').replace(/\?v=[\w-]*/g, '?v=' + all);
writeFileSync(join(dist, 'index.html'), html);
writeFileSync(join(dist, 'version.js'), 'export default ' + JSON.stringify(hash) + ';\n');
