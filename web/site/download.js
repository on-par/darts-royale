// Downloads that get past a bad connection.
// A browser sends every request to this site down one connection. Now and then that connection crawls, and a retry joins the same queue.
// Requests without cookies travel on a connection of their own, and this game has no cookies. So when downloads crawl, we try that way for a moment, and move everything over if it is clearly faster.
const SLOW = 300e3, LOOK = 3000, TRY = 2500, BETTER = 3, TRIES = 4;       // bytes a second, ms, ms, times faster, attempts after an error
const pause = ms => new Promise(r => setTimeout(r, ms));

export class Downloads {
  constructor(moved = () => {}, ask = (u, o) => fetch(u, o)) { this.moved = moved; this.ask = ask; this.other = false; this.files = new Set(); this.bytes = 0; this.seen = []; this.next = 0; this.gap = 5000; }
  way(other, again) { return { credentials: other ? 'omit' : 'same-origin', cache: again ? 'reload' : 'default' }; }

  /// Like fetch, but the body carries on by itself when the download has to start again. The files never change under a given address, so what already arrived is skipped.
  get(url, count = false) {
    return new Promise((ready, failed) => {
      const f = { url, stop: null, move: false }; this.files.add(f); let sent = 0, out = null, body = null;
      const run = async () => {
        for (let bad = 0, again = false; ; again = true) {
          const stop = f.stop = new AbortController(); f.move = false;
          try {
            const r = await this.ask(url, { ...this.way(this.other, again), signal: stop.signal });
            if (!r.ok) { const e = new Error(`${url.split('?')[0]} did not load (${r.status})`); e.final = r.status < 500; throw e; }
            if (!body) { body = new ReadableStream({ start: c => { out = c; }, cancel: () => { f.gone = true; stop.abort(); } }); ready(new Response(body, { headers: r.headers })); }
            let at = 0; const from = r.body.getReader();
            for (;;) { const { done, value } = await from.read(); if (done) break; this.bytes += value.length; const fresh = value.subarray(Math.max(0, sent - at)); at += value.length; if (fresh.length) { sent += fresh.length; if (count) this.moved(fresh.length); out.enqueue(fresh); } }
            out.close(); return;
          } catch (e) {
            if (f.gone) return; if (f.move) continue;
            if (e.final || ++bad >= TRIES) { if (out) out.error(e); else failed(e); return; }
            this.other = !this.other; await pause(400 * bad);
          }
        }
      };
      run().finally(() => this.files.delete(f)); this.watch();
    });
  }
  async watch() {
    if (this.watching) return; this.watching = true; this.seen = []; this.next = 0;
    while (this.files.size) {
      const now = performance.now(); this.seen.push([now, this.bytes]); while (this.seen.length > 1 && now - this.seen[1][0] >= LOOK) this.seen.shift();
      const [t, b] = this.seen[0], took = now - t;
      if (took >= LOOK && now >= this.next && (this.bytes - b) / took * 1000 < SLOW) { await this.compare(); this.next = performance.now() + this.gap; this.gap = Math.min(60e3, this.gap * 2); this.seen = []; }
      await pause(250);
    }
    this.watching = false;
  }
  /// Fetches the oldest waiting file the other way for a moment, beside the downloads already running.
  async compare() {
    const [f] = this.files; if (!f) return; const stop = new AbortController(), b0 = this.bytes, end = setTimeout(() => stop.abort(), TRY); let got = 0, whole = false;
    try { const r = await this.ask(f.url, { ...this.way(!this.other, true), cache: 'no-store', signal: stop.signal }); if (!r.ok) return; const from = r.body.getReader(); for (;;) { const { done, value } = await from.read(); if (whole = done) break; got += value.length; } } catch { /* out of time, or no better */ } finally { clearTimeout(end); }
    if (got < Math.max(whole ? 1 : 32e3, BETTER * (this.bytes - b0))) return;
    this.other = !this.other; for (const w of this.files) { w.move = true; w.stop?.abort(); }
  }
}
