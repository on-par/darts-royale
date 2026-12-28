// node --test web/tools/download.test.mjs
import test from 'node:test'; import assert from 'node:assert/strict'; import { Downloads } from '../site/download.js';
const data = Uint8Array.from({ length: 400_000 }, (_, i) => i * 7 + (i >> 8)), wait = ms => new Promise(r => setTimeout(r, ms));
/// A pretend network: `speed` gives bytes a second for each kind of connection, and `calls` lists what was asked for.
function network(speed, { breaks = 0, status = 200 } = {}) {
  const calls = [];
  return { calls, ask: async (url, o) => {
    calls.push(o.credentials + '/' + o.cache); if (status !== 200) return new Response('', { status }); const cut = breaks-- > 0, rate = speed[o.credentials]; let at = 0;
    return new Response(new ReadableStream({ async pull(c) { if (cut && at > 100_000) throw new TypeError('network error'); await wait(20); if (o.signal.aborted) throw o.signal.reason; const n = Math.max(1, Math.round(rate / 50)); if (at >= data.length) return c.close(); c.enqueue(data.slice(at, at += n)); } }));
  } };
}
const load = async n => { let bar = 0; const d = new Downloads(k => { bar += k; }, n.ask), t = performance.now(), got = new Uint8Array(await (await d.get('game.wasm?v=1', true)).arrayBuffer()); return { same: Buffer.compare(got, data) === 0, bar, ms: performance.now() - t }; };

test('a good connection is left alone', { concurrency: true }, async t => {
  await Promise.all([
    t.test('fast: one request', async () => { const n = network({ 'same-origin': 4e6, omit: 4e6 }), r = await load(n); assert.ok(r.same); assert.equal(r.bar, data.length); assert.deepEqual(n.calls, ['same-origin/default']); }),
    t.test('slow both ways: tries the other way but never starts again', async () => { const n = network({ 'same-origin': 45e3, omit: 45e3 }), r = await load(n); assert.ok(r.same); assert.equal(r.bar, data.length); assert.equal(n.calls[1], 'omit/no-store'); assert.ok(!n.calls.includes('omit/reload')); }),
    t.test('crawling: moves over and finishes with the same bytes', async () => { const n = network({ 'same-origin': 10e3, omit: 4e6 }), r = await load(n); assert.ok(r.same); assert.equal(r.bar, data.length); assert.equal(n.calls.at(-1), 'omit/reload'); assert.ok(r.ms < 8000, `${r.ms} ms`); }),
    t.test('broken half way: starts again and skips what arrived', async () => { const n = network({ 'same-origin': 4e6, omit: 4e6 }, { breaks: 2 }), r = await load(n); assert.ok(r.same); assert.equal(r.bar, data.length); assert.equal(n.calls.length, 3); }),
    t.test('missing: says so at once', async () => { const n = network({}, { status: 404 }); await assert.rejects(load(n), /game\.wasm did not load \(404\)/); assert.equal(n.calls.length, 1); }),
    t.test('server down: gives up after four', async () => { const n = network({}, { status: 503 }); await assert.rejects(load(n), /503/); assert.equal(n.calls.length, 4); }),
  ]);
});
