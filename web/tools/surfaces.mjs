// The surface maps are written once, in Sources/App/Render/Forge.metal, in what Metal and GLSL have in common. This copies that part out for the page.
import { readFileSync, writeFileSync } from 'node:fs';
const [, , from, to] = process.argv, src = readFileSync(from, 'utf8'), a = src.indexOf('// SURFACES-BEGIN'), b = src.indexOf('// SURFACES-END');
if (a < 0 || b < a) throw new Error(`${from} has no SURFACES-BEGIN … SURFACES-END part`);
const body = src.slice(src.indexOf('\n', a) + 1, b).replace(/^\s*\/\/.*$/gm, '').replace(/\bstatic /g, '').replace(/`|\$\{/g, '');
// The page's own shaders need the depth of each surface too
const range = body.match(/float2 rangeOf[\s\S]*?\n}/)[0];
writeFileSync(to, '// Made by web/tools/surfaces.mjs from Sources/App/Render/Forge.metal. Change it there.\nexport const SURFACES = `\n' + body + '`;\nexport const RANGES = `' + range + '`;\n');
