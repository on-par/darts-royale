// Loads the game, gives it a screen, speakers and something to press, and runs the clock.
import hashes from './version.js';
import { system, unpackPeople } from './files.js';
import { Renderer } from './gl.js';
import { Sound } from './audio.js';
import { Controls, B } from './input.js';
import { HUD } from './hud.js';
import { Menus } from './menus.js';

const el = id => document.getElementById(id), stage = el('stage'), loading = el('loading'), args = new URLSearchParams(location.search), MAP = {};
const card = (title, line) => { loading.querySelector('h1').textContent = title; loading.querySelector('p').textContent = line; loading.classList.remove('gone'); }, uncover = () => loading.classList.add('gone');
let fetched = 0; const expected = 10.4e6, bar = loading.querySelector('.bar i');
/// Fetches a file, moving the bar as it arrives.
async function get(path, count = false) {
  const r = await fetch(`${path}?v=${hashes[path] ?? ''}`); if (!r.ok) throw new Error(`${path} did not load (${r.status})`); if (!count || !r.body) return r;
  const through = new TransformStream({ transform(c, t) { fetched += c.length; bar.style.width = Math.min(100, fetched / expected * 100) + '%'; t.enqueue(c); } }); return new Response(r.body.pipeThrough(through), { headers: r.headers });
}
function fail(e) { console.error(e); card("That didn't work", e.message ?? String(e)); loading.querySelector('.spin').hidden = loading.querySelector('.bar').hidden = true; window.__error = String(e?.stack ?? e); }

let x, gl, hud, menus, controls, profile, state = null, paused = false, playing = false, warm = 0, info = null, over = false;
const sound = new Sound(), mem = () => x.memory.buffer, text = (p, n) => new TextDecoder().decode(new Uint8Array(mem(), p, n)), seed = () => Math.floor(Math.random() * 2 ** 50) + 1;
let kept = null; const store = { get: k => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch { /* private window: play on without saving */ } } };

/// Swift draws the ground by recording canvas calls; this plays them back.
function drawing(id, px, p, n) {
  const c = document.createElement('canvas'); c.width = c.height = px; const g = c.getContext('2d'), a = new Float32Array(mem(), p, n), ink = i => `rgb(${a[i] * 255} ${a[i + 1] * 255} ${a[i + 2] * 255} / ${a[i + 3]})`; g.lineJoin = 'round'; g.lineCap = 'round'; let i = 0;
  while (i < n) switch (a[i++]) {
    case 1: g.fillStyle = ink(i); i += 4; break; case 2: g.fillRect(a[i], a[i + 1], a[i + 2], a[i + 3]); i += 4; break; case 3: g.beginPath(); g.ellipse(a[i] + a[i + 2] / 2, a[i + 1] + a[i + 3] / 2, a[i + 2] / 2, a[i + 3] / 2, 0, 0, 7); g.fill(); i += 4; break; case 4: g.strokeStyle = ink(i); i += 4; break; case 5: g.lineWidth = a[i++]; break; case 6: g.lineCap = a[i++] ? 'butt' : 'round'; break;
    case 7: { const k = a[i++]; g.setLineDash([...a.subarray(i, i + k)]); i += k; break; } case 8: g.beginPath(); break; case 9: g.moveTo(a[i], a[i + 1]); i += 2; break; case 10: g.lineTo(a[i], a[i + 1]); i += 2; break; case 11: g.stroke(); break;
    case 12: { const [X, Y, W, H, r] = a.subarray(i, i + 5); g.beginPath(); g.roundRect ? g.roundRect(X, Y, W, H, Math.min(r, W / 2, H / 2)) : g.rect(X, Y, W, H); g.fill(); i += 5; break; } case 13: g.scale(a[i], a[i + 1]); i += 2; break; case 14: g.translate(a[i], a[i + 1]); i += 2; break; default: throw new Error('Unknown drawing step');
  } return c;
}
const imports = {
  mesh_begin: (id, n) => gl.begin(id, n), mesh_source: (id, s, p, stride) => gl.source(id, s, mem(), p, stride), mesh_element: (id, i, p, n) => gl.element(id, i, mem(), p, n), mesh_free: id => gl.free(id), material: (id, p, t, n) => gl.material(id, [...new Float32Array(mem(), p, 16)], text(t, n)), level: (id, v) => { if (gl.mats[id]) gl.mats[id].extra[3] = v; },
  canvas: (id, px, p, n) => gl.drawings.set(id, drawing(id, px, p, n)), load: (k, n) => { const v = store.get(text(k, n)); if (v == null) return 0; kept = new TextEncoder().encode(v); return kept.length; }, loaded: p => new Uint8Array(mem(), p, kept.length).set(kept), save: (k, kn, p, n) => store.set(text(k, kn), text(p, n)),
  say: (p, n, pitch) => { if (!window.speechSynthesis) return; const u = new SpeechSynthesisUtterance(text(p, n)); u.pitch = pitch; u.rate = 1.05; u.volume = profile?.data.settings.volume ?? 1; speechSynthesis.speak(u); }, hush: () => window.speechSynthesis?.cancel(),
  haptic: k => { if (controls?.kind === 'touch') navigator.vibrate?.([12, 10, 40, 60, 5][k]); else if (controls?.kind === 'pad') { const [w, s, d] = [[0.2, 0.4, 50], [0.2, 0.5, 40], [0.8, 0.4, 160], [1, 0.6, 280], [0, 0.3, 20]][k]; navigator.getGamepads?.()[0]?.vibrationActuator?.playEffect?.('dual-rumble', { duration: d, strongMagnitude: w, weakMagnitude: s }).catch?.(() => {}); } },
  volume: (v, m) => sound.levels(v, m), music: on => sound.music(!!on), play: (p, n, g, at, a, b, c) => sound.play(text(p, n), g, at, a, b, c), listen: p => { const v = new Float32Array(mem(), p, 8); sound.listen(new Float32Array(mem(), p, 8 + v[7] * 4)); },
  message: (kind, p, n) => { const m = JSON.parse(text(p, n)); [k => { state = k; }, k => finished(k), k => { profile = menus.profile = k; applied(); if (['home', 'locker', 'setup'].includes(menus.screen)) menus.show(menus.screen); }, k => { menus.cat = k; hud.balls = k.balls; }, null, k => { info = k; }][kind]?.(m); },
};
function applied() { const s = profile.data.settings; hud.captions = s.subtitles; gl.quality = gl.slow ? 0 : s.quality; controls.layout(undefined, s.buttonScale, s.leftHanded); }
function save(d) { const b = new TextEncoder().encode(JSON.stringify(d)), p = x.alloc(b.length); new Uint8Array(mem(), p, b.length).set(b); x.profile(p, b.length); x.release(p); applied(); }

// MARK: Matches
const TITLES = ['Mini Royale — Solo', 'Mini Royale — Squads', 'Backyard Brawl', 'Firing Range', 'Call Your Shot'];
let mode = 2;
function begin(title, start) {
  sound.wake(); card(title, 'Priming springs, handing out snacks…'); menus.show(null); menus.inMatch = true; over = false; paused = false; controls.playing = true; controls.lock(); if (controls.kind === 'touch' && !document.fullscreenElement) document.documentElement.requestFullscreen?.({ navigationUI: 'hide' }).then(() => screen.orientation?.lock?.('landscape')).catch(() => {});
  setTimeout(() => { try { state = null; start(); hud.start(info, gl.drawings.get(info.image)); el('hud').hidden = false; playing = true; warm = 4; controls.start(true); } catch (e) { fail(e); } }, 60);
}
const play = (m, arena = 0, c = { people: 1, bots: 1, quick: false, twists: true, place: 0 }) => { mode = m; begin(TITLES[m], () => x.start(m, arena, c.people, c.bots, c.quick ? 1 : 0, profile.data.settings.aimLine ?? 0, c.place, c.twists ? 1 : 0, +(args.get('seed') ?? seed()))); };
function pause(on = true) { if (!playing || over || warm) return; if (on === paused) return; paused = on; x.command(on ? 0 : 1); if (on) { controls.start(false); menus.show('paused'); } else { menus.show(null); controls.start(true); controls.lock(); } el('hud').hidden = on; }
function finished(r) { over = true; playing = true; controls.start(false); el('hud').hidden = true; hud.clear(); menus.show('results', r); }
function quit() { x.quit(); playing = paused = over = false; menus.inMatch = false; controls.start(false); el('hud').hidden = true; hud.clear(); menus.show('home'); sound.wake(); }

// MARK: The clock
let dead = false, last = 0, slow = 0, quick = 0, ema = 16, passing = false;
function tick(t) {
  if (dead) return; requestAnimationFrame(tick); const now = t / 1000, raw = last ? now - last : 1 / 60, dt = Math.min(0.1, raw); last = now; if (document.hidden) return;
  try {
    const p = controls.pad(), [keys, mouse] = controls.read(mode === 4);
    if (playing && !paused && !over && !passing) { x.keys(keys, mouse); p ? x.pad(...p) : x.pad(-1, 0, 0, 0, 0, 0, 0); } else { x.keys(0, 0); x.pad(-1, 0, 0, 0, 0, 0, 0); if (p && menus.screen) menus.pad(p[0], p[1], p[2], p[4]); }
    const n = x.frame(dt, now, innerWidth, innerHeight); if (playing && !over && !paused && x.command(99)) { paused = false; x.command(1); pause(true); }
    if (!(paused && warm === 0 && menus.screen === 'paused' && now % 0.25 > 0.05)) { const m = mem(); gl.draw(n, new Int32Array(m, x.buffer(0), n * 6), new Float32Array(m, x.buffer(1), n * 13), new Float32Array(m, x.buffer(2), x.buffer(4)), new Float32Array(m, x.buffer(3), 16), now % 3600); }
    if (warm > 0 && --warm === 0) { x.ready(); uncover(); } if (state && playing && !paused && !over) { overlay(state); state = null; } pace(raw); if (fps) fps.textContent = `${(1000 / ema).toFixed(0)} fps  ${gl.stats.calls} calls  ${(gl.stats.tris / 1e6).toFixed(2)}M tris  ${gl.stats.size}`;
  } catch (e) { dead = true; fail(e); }
}
function overlay(s) {
  hud.update(s, controls.kind, menus.cat.tiers); hud.hold.hidden = controls.kind !== 'mouse' || controls.locked || passing;
  const to = s.call?.passTo; if (!!to !== passing) { passing = !!to; if (to) { controls.unlock(); menus.show('pass', { name: to, why: s.call.passWhy }); } else menus.show(null); el('touch').hidden = passing || controls.kind !== 'touch'; }
  if (controls.kind === 'touch' && !passing) { const c = s.call, key = [s.life, s.drop?.canThrow, !!s.prompt, c?.phase, c?.mine].join(); if (key !== overlay.key) { overlay.key = key; controls.layout(s.life);
    const b = c ? (!c.mine ? ['pause'] : c.phase === 'plan' ? ['pause', 'camera', 'fire', 'aim', 'swap', ...(s.prompt ? ['use'] : [])] : c.phase === 'attempt' ? ['pause', 'camera', 'fire', 'aim'] : ['pause']) : s.life === 'aboard' ? ['pause', 'use', ...(s.drop?.canThrow ? ['swap'] : [])] : s.life !== 'active' ? ['pause'] : ['pause', 'camera', 'fire', 'fireLeft', 'aim', 'jump', 'crouch', 'roll', 'reload', 'swap', 'gadget', 'snack', 'melee', ...(s.prompt ? ['use'] : [])]; controls.show(b, s.life === 'aboard' ? { use: 'Launch', swap: 'Not yet' } : c ? { use: 'Call it' } : {}); } controls.buttons.aim.classList.toggle('on', s.aiming); }
}
/// Gives up resolution before it gives up smoothness, and takes it back when there is room.
function pace(raw) {
  const ms = Math.min(raw * 1000, 100); ema += (ms - ema) * 0.05; if (args.has('fixed')) return; if (ema > 21 && gl.zoom > 0.5) { if (++slow > 40) { gl.zoom = Math.max(0.5, gl.zoom * 0.86); slow = 0; quick = -900; } } else slow = 0; if (ema < 17.4 && gl.zoom < 1) { if (++quick > 300) { gl.zoom = Math.min(1, gl.zoom * 1.1); quick = 0; } } else if (quick > 0) quick = 0;
}
let fps = null; if (args.has('fps')) { fps = document.createElement('div'); fps.className = 'fps'; document.body.append(fps); fps.style.cssText = 'position:fixed;z-index:8'; }

// MARK: Go
async function main() {
  gl = new Renderer(stage); hud = new HUD(el('hud'), el('ink'));
  const press = (b, d) => x?.press(b, d); controls = new Controls(stage, { look: (a, b) => x?.look(a, b), stick: (a, b, s) => x?.stick(a, b, s), press, pause: () => pause(!paused), camera: () => x.command(2), gadget: () => x.command(3), map: () => { if (mode !== 3 && mode !== 4) hud.bigMap.hidden = !hud.bigMap.hidden; }, wake: () => sound.wake(), locked: () => {}, kind: k => { x?.command(k === 'mouse' ? 10 : 11); overlay.key = null; document.body.classList.toggle('touch', k === 'touch'); document.body.classList.toggle('gamepad', k === 'pad'); el('touch').hidden = !controls?.playing || k !== 'touch'; if (k !== 'mouse') controls?.unlock(); } }); document.body.classList.toggle('touch', controls.kind === 'touch');
  menus = new Menus(el('menu'), { play, save, pad: () => controls.padName, kind: () => controls.kind, sound: n => { sound.wake(); sound.play(n, 0.5); }, stage: k => x?.stage(k), surprise: () => x.surprise(seed()), resume: () => pause(false), camera: () => { x.command(2); pause(false); }, quit, again: () => begin(TITLES[mode], () => x.again(seed())), ready: () => { x.command(4); if (controls.kind === 'mouse') controls.lock(); }, full: () => document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen().catch(() => {}) });
  el('hud').addEventListener('pointerdown', e => { const s = e.target.closest('[data-slot]'); if (s) x.command(5 + +s.dataset.slot); }); for (const k of ['pointerdown', 'keydown']) addEventListener(k, () => sound.wake()); document.addEventListener('visibilitychange', () => { if (document.hidden) { sound.quiet(); pause(true); } last = 0; }); addEventListener('blur', () => pause(true));
  const wasm = get('game.wasm', true).then(async r => { try { return await WebAssembly.compileStreaming(new Response(r.body, { headers: { 'Content-Type': 'application/wasm' } })); } catch { return WebAssembly.compile(await (await get('game.wasm')).arrayBuffer()); } });
  const people = Promise.all([get('people/people.json').then(r => r.json()), get('people/people.bin.gz', true).then(async r => { const b = new Uint8Array(await r.arrayBuffer()); return b[0] === 0x1f && b[1] === 0x8b ? new Uint8Array(await new Response(new Blob([b]).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()) : b; })]).then(([j, b]) => unpackPeople(j, b));
  const pictures = ['skin.jpg', 'skin_m.jpg', 'cloth.jpg', 'eye.jpg', 'hair.png', 'fuzz.png', 'skin_n.jpg', 'cloth_n.jpg', 'weave_n.jpg'].map(n => get('people/' + n, true).then(r => r.blob()).then(b => createImageBitmap(b, { premultiplyAlpha: 'none', colorSpaceConversion: 'none' })).then(b => [n, b]));
  sound.load(get).catch(e => console.warn('No sound:', e)); document.fonts?.load('900 16px Nunito').catch(() => {});
  const [module, cast, ...images] = await Promise.all([wasm, people, ...pictures]); for (const [n, b] of images) gl.image(n, b, !n.includes('_n.')); await new Promise(r => setTimeout(r)); gl.prepare(gl.slow || matchMedia('(pointer: coarse)').matches);
  x = (await WebAssembly.instantiate(module, { game: imports, wasi_snapshot_preview1: system(() => x.memory, { 'people/people.json': cast.json, 'people/people.bin': cast.bin }) })).exports; x._initialize(); x.boot(); x.command(controls.kind === 'mouse' ? 10 : 11);
  menus.show('home'); sound.music(true); requestAnimationFrame(tick); warm = 0; setTimeout(uncover, 250); window.__game = { x, gl, play, get state() { return hud.s; }, controls, sound, get ema() { return ema; } };
  if (args.has('play')) play(+args.get('play'), +(args.get('arena') ?? 0));
}
main().catch(fail);
