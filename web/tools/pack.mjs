// Packs the cast and the sounds for the web: node pack.mjs <bundle> <out> <scratch>
// People: the two lighter detail levels, quantised. files.js puts them back into the layout People.swift reads.
// Sounds: every take end to end in one lossless file, with an index. Lossless so the takes stay exactly where the index says.
import { readFileSync, writeFileSync, readdirSync, mkdirSync, rmSync, copyFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';
import { gzipSync } from 'node:zlib';
const [src, out, tmp] = process.argv.slice(2);

// MARK: People
const dir = join(src, 'people'), j = JSON.parse(readFileSync(join(dir, 'people.json'))), bin = readFileSync(join(dir, 'people.bin'));
const f = new Float32Array(bin.buffer.slice(bin.byteOffset, bin.byteOffset + bin.length));
const LODS = [1, 2], VERT = 28, chunks = [], index = { ...j, people: [] };
let at = 0;
const push = b => { const pad = (4 - (b.length % 4)) % 4; chunks.push(b, Buffer.alloc(pad)); const o = at; at += b.length + pad; return o; };
const clamp = (v, a, b) => Math.min(Math.max(v, a), b);
for (const p of j.people) {
  const pieces = {};
  for (const [name, lods] of Object.entries(p.pieces)) pieces[name] = LODS.map(k => {
    const l = lods[k], v = Buffer.alloc(l.n * VERT);
    const lo = [1e9, 1e9, 1e9, 1e9, 1e9], hi = lo.map(x => -x), src = [0, 1, 2, 6, 7];      // position and texture coordinate share the range trick
    let bright = 1e-6;
    for (let i = 0; i < l.n; i++) { const o = (l.verts + i * 60) / 4; src.forEach((s, q) => { lo[q] = Math.min(lo[q], f[o + s]); hi[q] = Math.max(hi[q], f[o + s]); }); for (let c = 0; c < 3; c++) bright = Math.max(bright, f[o + 8 + c]); }
    for (let i = 0; i < l.n; i++) {
      const o = (l.verts + i * 60) / 4, w = i * VERT;
      src.forEach((s, q) => v.writeUInt16LE(Math.round((f[o + s] - lo[q]) / Math.max(hi[q] - lo[q], 1e-9) * 65535), w + q * 2));
      for (let c = 0; c < 3; c++) v.writeInt8(Math.round(clamp(f[o + 3 + c], -1, 1) * 127), w + 10 + c);
      for (let c = 0; c < 3; c++) v.writeUInt16LE(Math.round(Math.sqrt(clamp(f[o + 8 + c] / bright, 0, 1)) * 65535), w + 14 + c * 2);
      for (let c = 0; c < 4; c++) v.writeUInt8(Math.round(clamp(f[o + 11 + c], 0, 1) * 255), w + 20 + c);
      for (let c = 0; c < 4; c++) v.writeUInt8(bin.readUInt16LE(l.bones + (i * 4 + c) * 2), w + 24 + c);
    }
    // Interleaved bytes compress badly; one column after another compresses well
    const t = Buffer.alloc(v.length); for (let b = 0; b < VERT; b++) for (let i = 0; i < l.n; i++) t[b * l.n + i] = v[i * VERT + b];
    if (l.n > 65535) throw new Error('too many vertices for a short index');
    return { n: l.n, verts: push(t), lo, hi, bright, parts: l.parts.map(q => {
      const x = new Uint16Array(q.count * 3); for (let i = 0; i < x.length; i++) x[i] = bin.readUInt32LE(q.at + i * 4);
      return { mat: q.mat, count: q.count, at: push(Buffer.from(x.buffer)) }; }) };
  });
  index.people.push({ ...p, pieces });
}
mkdirSync(join(out, 'people'), { recursive: true });
writeFileSync(join(out, 'people', 'people.bin.gz'), gzipSync(Buffer.concat(chunks), { level: 9 }));       // hosts do not compress unknown types themselves
 writeFileSync(join(out, 'people', 'people.json'), JSON.stringify(index));
for (const n of readdirSync(dir)) if (/\.(jpg|png)$/.test(n)) copyFileSync(join(dir, n), join(out, 'people', n));

// MARK: Sounds
const RATE = 44100, GAP = 2205, sounds = join(src, 'sounds'), takes = {}, pcm = [];
let n = 0;
for (const name of readdirSync(sounds).filter(x => x.endsWith('.wav')).sort()) {
  const raw = execFileSync('ffmpeg', ['-v', 'error', '-i', join(sounds, name), '-ac', '1', '-ar', String(RATE), '-f', 's16le', '-'], { maxBuffer: 1 << 28 });
  const [, key] = name.match(/^(.*)_\d+\.wav$/);
  (takes[key] ??= []).push([n / RATE, raw.length / 2 / RATE]);
  pcm.push(raw, Buffer.alloc(GAP * 2)); n += raw.length / 2 + GAP;
}
const pcmFile = join(tmp, 'sounds.pcm'); writeFileSync(pcmFile, Buffer.concat(pcm));
execFileSync('ffmpeg', ['-v', 'error', '-y', '-f', 's16le', '-ar', String(RATE), '-ac', '1', '-i', pcmFile, '-compression_level', '12', join(out, 'sounds.flac')]);
writeFileSync(join(out, 'sounds.json'), JSON.stringify(takes)); rmSync(pcmFile);
// The tune is written in Swift; play it once into a file.
const tune = join(tmp, 'tune.swift');
writeFileSync(tune, `import Foundation\n@main struct Tune { static func main() { let a = Synth.song(); try! a.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: CommandLine.arguments[1])) } }\n`);
execFileSync('xcrun', ['swiftc', '-O', '-parse-as-library', '-o', join(tmp, 'tune'), tune, 'Sources/App/Synth.swift', 'Sources/Core/Exact.swift', 'Sources/Core/Mathx.swift'], { stdio: 'inherit' });
execFileSync(join(tmp, 'tune'), [join(tmp, 'tune.f32')]);
execFileSync('ffmpeg', ['-v', 'error', '-y', '-f', 'f32le', '-ar', String(RATE), '-ac', '1', '-i', join(tmp, 'tune.f32'), '-b:a', '96k', join(out, 'music.mp3')]);
console.log('people', at, 'sounds', n / RATE, 's');
