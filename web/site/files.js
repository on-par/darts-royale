// What a WebAssembly program expects from an operating system, cut down to what this game uses: a clock, random numbers, print, and a few read-only files.

const NOSYS = 52, BADF = 8, NOENT = 44, OK = 0;

export function system(memory, files) {
  const view = () => new DataView(memory().buffer), bytes = (p, n) => new Uint8Array(memory().buffer, p, n);
  const open = new Map(), dir = new TextEncoder().encode('/');
  let next = 4, line = '';
  const stat = (p, size, type) => { const v = view(); bytes(p, 64).fill(0); v.setUint8(p + 16, type); v.setBigUint64(p + 24, 1n, true); v.setBigUint64(p + 32, BigInt(size), true); return OK; };
  const read = (fd, iov, n, at) => { const f = open.get(fd); if (!f) return -1; let got = 0; const v = view();
    for (let i = 0; i < n; i++) { const p = v.getUint32(iov + i * 8, true), l = v.getUint32(iov + i * 8 + 4, true), part = f.data.subarray(at + got, at + got + l); bytes(p, part.length).set(part); got += part.length; if (part.length < l) break; }
    return got; };
  const path = (p, n) => new TextDecoder().decode(bytes(p, n).slice()).replace(/^\/+/, '');
  const calls = {
    args_sizes_get: (c, n) => { view().setUint32(c, 0, true); view().setUint32(n, 0, true); return OK; }, args_get: () => OK,
    environ_sizes_get: (c, n) => { view().setUint32(c, 0, true); view().setUint32(n, 0, true); return OK; }, environ_get: () => OK,
    clock_time_get: (id, _, p) => { view().setBigUint64(p, BigInt(Math.round((id === 0 ? Date.now() : performance.now()) * 1e6)), true); return OK; }, clock_res_get: (_, p) => { view().setBigUint64(p, 1000n, true); return OK; },
    random_get: (p, n) => { for (let i = 0; i < n; i += 65536) { const b = new Uint8Array(Math.min(65536, n - i)); crypto.getRandomValues(b); bytes(p + i, b.length).set(b); } return OK; },
    fd_prestat_get: (fd, p) => { if (fd !== 3) return BADF; view().setUint32(p, 0, true); view().setUint32(p + 4, dir.length, true); return OK; },
    fd_prestat_dir_name: (fd, p, n) => { if (fd !== 3) return BADF; bytes(p, n).set(dir.subarray(0, n)); return OK; },
    fd_fdstat_get: (fd, p) => { bytes(p, 24).fill(0); const v = view(); v.setUint8(p, fd < 3 ? 2 : fd === 3 ? 3 : 4); v.setBigUint64(p + 8, 0xffffffffffffffffn, true); v.setBigUint64(p + 16, 0xffffffffffffffffn, true); return fd <= 3 || open.has(fd) ? OK : BADF; },
    fd_filestat_get: (fd, p) => fd === 3 ? stat(p, 0, 3) : open.has(fd) ? stat(p, open.get(fd).data.length, 4) : BADF,
    path_filestat_get: (_, __, p, n, out) => { const f = path(p, n); if (files[f]) return stat(out, files[f].length, 4); return Object.keys(files).some(k => k.startsWith(f + '/')) || f === '' ? stat(out, 0, 3) : NOENT; },
    path_open: (_, __, p, n, ___, ____, _____, ______, out) => { const data = files[path(p, n)]; if (!data) return NOENT; open.set(next, { data, at: 0 }); view().setUint32(out, next++, true); return OK; },
    fd_read: (fd, iov, n, out) => { const f = open.get(fd); if (!f) return BADF; const got = read(fd, iov, n, f.at); f.at += got; view().setUint32(out, got, true); return OK; },
    fd_pread: (fd, iov, n, at, out) => { const got = read(fd, iov, n, Number(at)); if (got < 0) return BADF; view().setUint32(out, got, true); return OK; },
    fd_seek: (fd, by, from, out) => { const f = open.get(fd); if (!f) return BADF; f.at = Number(by) + (from === 0 ? 0 : from === 1 ? f.at : f.data.length); view().setBigUint64(out, BigInt(f.at), true); return OK; },
    fd_tell: (fd, out) => { const f = open.get(fd); if (!f) return BADF; view().setBigUint64(out, BigInt(f.at), true); return OK; },
    fd_close: fd => { open.delete(fd); return OK; },
    fd_write: (fd, iov, n, out) => { let t = 0; const v = view(); for (let i = 0; i < n; i++) { const p = v.getUint32(iov + i * 8, true), l = v.getUint32(iov + i * 8 + 4, true); line += new TextDecoder().decode(bytes(p, l).slice()); t += l; }
      const parts = line.split('\n'); line = parts.pop(); for (const s of parts) console[fd === 2 ? 'warn' : 'log'](s); v.setUint32(out, t, true); return OK; },
    sched_yield: () => OK, proc_exit: c => { throw new Error('The game stopped (' + c + ')'); },
  };
  return new Proxy(calls, { get: (t, k) => t[k] ?? (() => NOSYS), has: () => true });
}

/// Undoes pack.mjs: back to 60 bytes a vertex, four short bone numbers, and long indices, which is what People.swift reads.
export function unpackPeople(index, packed) {
  const VERT = 28, src = packed.buffer, base = packed.byteOffset;
  let size = 0, at = 0;
  for (const p of index.people) for (const lods of Object.values(p.pieces)) for (const l of lods) size += l.n * 68 + l.parts.reduce((s, q) => s + q.count * 12, 0);
  const out = new Uint8Array(size), f = new Float32Array(out.buffer), u32 = new Uint32Array(out.buffer), u16 = new Uint16Array(out.buffer);
  const people = index.people.map(p => ({ ...p, pieces: Object.fromEntries(Object.entries(p.pieces).map(([name, lods]) => {
    const made = lods.map(l => {
      const n = l.n, v = packed.subarray(l.verts, l.verts + n * VERT), s8 = new Int8Array(src, base + l.verts, n * VERT), verts = at, short = (c, i) => v[c * n + i] | v[(c + 1) * n + i] << 8;
      const step = l.lo.map((a, k) => (l.hi[k] - a) / 65535);
      for (let i = 0; i < n; i++) {
        const o = (at + i * 60) / 4;
        for (let k = 0; k < 3; k++) f[o + k] = l.lo[k] + short(k * 2, i) * step[k];
        for (let k = 0; k < 3; k++) f[o + 3 + k] = s8[(10 + k) * n + i] / 127;
        for (let k = 0; k < 2; k++) f[o + 6 + k] = l.lo[3 + k] + short(6 + k * 2, i) * step[3 + k];
        for (let k = 0; k < 3; k++) { const c = short(14 + k * 2, i) / 65535; f[o + 8 + k] = c * c * l.bright; }
        for (let k = 0; k < 4; k++) f[o + 11 + k] = v[(20 + k) * n + i] / 255;
      }
      at += n * 60;
      const bones = at; for (let i = 0; i < n; i++) for (let k = 0; k < 4; k++) u16[at / 2 + i * 4 + k] = v[(24 + k) * n + i];
      at += n * 8;
      const parts = l.parts.map(q => { const x = new Uint16Array(src, base + q.at, q.count * 3), here = at; u32.set(x, at / 4); at += q.count * 12; return { mat: q.mat, count: q.count, at: here }; });
      return { n, verts, bones, parts };
    });
    return [name, [made[0], made[0], made[1]]];      // the closest level is left out to keep the download small
  })) }));
  return { json: new TextEncoder().encode(JSON.stringify({ bones: index.bones, parents: index.parents, people })), bin: out };
}
