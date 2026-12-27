// Keyboard and mouse, touch, and controllers. All three end up in the same place in the game (TouchState, PadMapper and the keyboard reader in GameSession).
import { icon } from './icons.js';

// In the order of GCKeyCode in System.swift
const KEYS = ['KeyD', 'KeyA', 'KeyW', 'KeyS', 'ShiftLeft', 'Space', 'KeyC', 'KeyQ', 'KeyR', 'KeyE', 'KeyG', 'KeyH', 'KeyV', 'KeyF', 'Enter', 'Digit1', 'Digit2', 'Digit3', 'ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'], bit = Object.fromEntries(KEYS.map((k, i) => [k, 1 << i]));
export const B = { fire: 0, fireLeft: 1, aim: 2, jump: 3, crouch: 4, roll: 5, reload: 6, swap: 7, gadget: 8, snack: 9, melee: 10, camera: 11, pause: 12, use: 13 };
const LABEL = { fire: 'Fire', fireLeft: 'Fire', aim: 'Aim', jump: 'Jump', crouch: 'Crouch or slide', roll: 'Dodge roll', reload: 'Reload', swap: 'Swap blaster', gadget: 'Use gadget', snack: 'Eat snack', melee: 'Pool noodle', camera: 'Switch camera', pause: 'Pause', use: 'Use' };

export class Controls {
  constructor(stage, on) {
    this.on = on; this.stage = stage; this.held = 0; this.tapped = 0; this.mouse = 0; this.clicked = 0; this.kind = matchMedia('(pointer: coarse)').matches ? 'touch' : 'mouse'; this.playing = false; this.layer = document.getElementById('touch'); this.buttons = {};
    addEventListener('keydown', e => {
      if (!this.playing || e.metaKey || e.ctrlKey || e.altKey) return; if (e.code === 'Escape' || e.code === 'KeyP') { if (!e.repeat) on.pause(); e.preventDefault(); return; } this.use('mouse');
      if (bit[e.code]) { this.held |= bit[e.code]; this.tapped |= bit[e.code]; e.preventDefault(); } else if (!e.repeat && e.code === 'KeyT') on.camera(); else if (!e.repeat && e.code === 'KeyX') on.gadget(); else if (e.code === 'KeyM' || e.code === 'Tab') { if (!e.repeat) on.map(); e.preventDefault(); }
    });
    addEventListener('keyup', e => { if (bit[e.code]) this.held &= ~bit[e.code]; });
    addEventListener('blur', () => this.clear());
    stage.addEventListener('mousedown', e => { if (!this.playing || this.kind === 'touch' && e.sourceCapabilities?.firesTouchEvents) return; this.use('mouse'); if (!this.locked) { this.lock(); return; } const b = e.button === 0 ? 1 : e.button === 2 ? 2 : 0; this.mouse |= b; this.clicked |= b; e.preventDefault(); });
    addEventListener('mouseup', e => { this.mouse &= ~(e.button === 0 ? 1 : e.button === 2 ? 2 : 0); });
    addEventListener('contextmenu', e => { if (this.playing) e.preventDefault(); });
    addEventListener('mousemove', e => { if (this.locked && this.playing) { const k = 0.42; if (Math.abs(e.movementX) < 400 && Math.abs(e.movementY) < 400) on.look(e.movementX * k, -e.movementY * k / 0.85); } });
    addEventListener('wheel', e => { if (this.locked && this.playing && Math.abs(e.deltaY) > 4 && performance.now() > (this.wheelAt ?? 0)) { this.wheelAt = performance.now() + 180; on.press(B.swap, 1); on.press(B.swap, 0); } }, { passive: true });
    document.addEventListener('pointerlockchange', () => { const was = this.locked; this.locked = document.pointerLockElement === stage; if (was && !this.locked) { this.clear(); if (this.playing && !this.letting) on.pause(); } this.letting = false; on.locked(this.locked); });
    this.build();
  }
  use(k) { if (k !== this.kind) { this.kind = k; this.on.kind(k); } }
  clear() { this.held = this.tapped = this.mouse = this.clicked = 0; }
  lock() { if (this.kind === 'mouse' && this.playing && !this.locked) { try { const p = this.stage.requestPointerLock({ unadjustedMovement: true }); p?.catch?.(e => { if (e.name === 'NotSupportedError') this.stage.requestPointerLock()?.catch?.(() => {}); }); } catch { this.stage.requestPointerLock?.(); } } }
  unlock() { if (document.pointerLockElement) { this.letting = true; document.exitPointerLock(); } }
  start(playing) { this.playing = playing; this.clear(); this.drop(); if (!playing) this.unlock(); this.layer.hidden = !playing || this.kind !== 'touch'; }
  /// Taps shorter than a frame still count.
  read(calling) { let k = this.held | this.tapped; const m = this.mouse | this.clicked; this.tapped = this.clicked = 0; if (calling && k & bit.Space) k |= bit.KeyE; return [k, m]; }

  // MARK: Touch: a floating stick on the left, drag to look on the right, buttons on top
  build() {
    const L = this.layer; L.innerHTML = '<i id="ring"></i><i id="knob"></i>'; this.ring = L.firstChild; this.knob = L.children[1];
    for (const [n, i] of Object.entries(B)) { const b = document.createElement('button'); b.className = 'pad ' + n; b.innerHTML = icon(n) + (n === 'use' || n === 'swap' ? '<b></b>' : ''); b.setAttribute('aria-label', LABEL[n]); b.dataset.b = i; b.tabIndex = -1; L.append(b); this.buttons[n] = b; }
    this.fingers = new Map(); L.addEventListener('pointerdown', e => this.down(e)); L.addEventListener('pointermove', e => this.move(e)); for (const k of ['pointerup', 'pointercancel']) L.addEventListener(k, e => this.up(e)); addEventListener('touchstart', () => { if (this.playing) this.use('touch'); }, { passive: true }); addEventListener('resize', () => this.layout()); L.addEventListener('touchmove', e => e.preventDefault(), { passive: false });
  }
  layout(life = this.life, scale = this.scale ?? 1, left = this.left ?? false) {
    this.life = life; this.scale = scale; this.left = left; const w = this.layer.clientWidth, h = this.layer.clientHeight, k = scale * (h > 500 ? 1.25 : h < 390 ? 0.92 : 1), s = getComputedStyle(this.layer), i = n => parseFloat(s.getPropertyValue(n)) || 0, R = w - Math.max(i('--right'), 10), L = Math.max(i('--left'), 10), B0 = h - Math.max(i('--bottom'), 8);
    const put = (n, x, y, d) => { const b = this.buttons[n]; if (left && !['pause', 'camera'].includes(n) && (n !== 'use' || life === 'aboard')) x = w - x; b.style.cssText = `left:${x - d / 2}px;top:${y - d / 2}px;width:${d}px;height:${d}px;font-size:${d}px`; };
    for (const [n, x, y, d] of [['fire', 104, 104, 76], ['aim', 40, 172, 54], ['jump', 34, 104, 54], ['crouch', 46, 36, 50], ['roll', 108, 34, 50], ['reload', 168, 44, 46], ['swap', 178, 108, 46], ['gadget', 108, 178, 46], ['snack', 164, 166, 42]]) put(n, R - x * k, B0 - y * k, d * k);
    put('fireLeft', L + 40 * k, B0 - 190 * k, 50 * k); put('melee', L + 98 * k, B0 - 196 * k, 38 * k); put('use', w * 0.5 + 118 * k, h * 0.62, 50 * k); if (life === 'aboard') { put('use', R - 74 * k, B0 - 76 * k, 128 * k); put('swap', R - 74 * k, B0 - 188 * k, 78 * k); } put('pause', w * 0.5 + 92, 26, 36); put('camera', w * 0.5 + 136, 26, 36);
    this.k = k; this.rest = [left ? w - L - 88 * k : L + 88 * k, B0 - 82 * k]; this.ring.style.width = this.ring.style.height = 112 * k + 'px'; this.knob.style.width = this.knob.style.height = 48 * k + 'px'; if (![...this.fingers.values()].some(f => f.move)) this.stick(...this.rest, 0, 0, false);
  }
  stick(x, y, dx, dy, on) { this.ring.style.transform = `translate(${x}px,${y}px) translate(-50%,-50%)`; this.knob.style.transform = `translate(${x + dx}px,${y + dy}px) translate(-50%,-50%)`; this.layer.classList.toggle('moving', on); }
  show(names, words = {}) { for (const [n, b] of Object.entries(this.buttons)) { b.hidden = !names.includes(n); const l = b.querySelector('b'); if (l) l.textContent = words[n] ?? ''; } }
  down(e) {
    e.preventDefault(); this.on.wake(); this.layer.setPointerCapture(e.pointerId); const x = e.clientX, y = e.clientY; let best = null, near = 9;
    for (const [n, b] of Object.entries(this.buttons)) { if (b.hidden) continue; const r = b.getBoundingClientRect(), d = Math.hypot(r.left + r.width / 2 - x, r.top + r.height / 2 - y) - r.width / 2; if (d < near) { near = d; best = n; } }
    const f = { x, y, move: false, look: false, b: null }; this.fingers.set(e.pointerId, f);
    if (best === 'pause') { this.on.pause(); return; } if (best === 'camera') { this.on.camera(); return; }
    if (best) { f.b = best; f.look = best === 'fire' || best === 'aim'; this.on.press(best === 'fireLeft' ? B.fire : B[best], 1); this.buttons[best].classList.add('down'); }
    else if (![...this.fingers.values()].some(f => f.move) && (this.left ? x > innerWidth * 0.55 : x < innerWidth * 0.45)) { f.move = true; this.stick(x, y, 0, 0, true); } else f.look = true;
  }
  move(e) {
    const f = this.fingers.get(e.pointerId); if (!f) return;
    if (f.move) { const r = 56 * this.k; let dx = e.clientX - f.x, dy = e.clientY - f.y; const l = Math.hypot(dx, dy); if (l > r * 1.35) { const k = (l - r * 1.35) / l; f.x += dx * k; f.y += dy * k; } const c = l > r ? r / l : 1; dx *= c; dy *= c; this.stick(f.x, f.y, dx, dy, true); let vx = dx / r, vy = -dy / r; if (Math.hypot(vx, vy) < 0.12) vx = vy = 0; this.on.stick(vx * 1.1, vy * 1.1, l > r * 1.12 && vy > 0.55 ? 1 : 0); }
    else if (f.look) { const dx = e.clientX - f.x, dy = f.y - e.clientY, k = 1 + Math.min(0.9, Math.hypot(dx, dy) * 0.03); f.x = e.clientX; f.y = e.clientY; this.on.look(dx * k, dy * k); }
  }
  up(e) { const f = this.fingers.get(e.pointerId); if (!f) return; this.fingers.delete(e.pointerId); if (f.move) { this.on.stick(0, 0, 0); this.stick(...this.rest, 0, 0, false); } if (f.b) { this.buttons[f.b].classList.remove('down'); const n = f.b === 'fireLeft' ? 'fire' : f.b; if (![...this.fingers.values()].some(o => (o.b === 'fireLeft' ? 'fire' : o.b) === n)) this.on.press(B[n], 0); } }
  drop() { for (const f of this.fingers.values()) if (f.b) this.on.press(f.b === 'fireLeft' ? 0 : B[f.b], 0); this.fingers.clear(); this.on.stick(0, 0, 0); for (const b of Object.values(this.buttons)) b.classList.remove('down'); if (this.rest) this.stick(...this.rest, 0, 0, false); }

  // MARK: Controllers
  /// Returns [mask, lx, ly, rx, ry, lt, rt], or null when nobody is using one.
  pad() {
    const p = [...(navigator.getGamepads?.() ?? [])].find(p => p?.connected && p.mapping === 'standard'); if (!p) { if (this.kind === 'pad') this.use('mouse'); this.padName = null; return null; } this.padName = p.id.replace(/\s*\(.*$/, '');
    let m = 0; p.buttons.forEach((b, i) => { if (b.pressed) m |= 1 << i; }); const [lx, ly, rx, ry] = p.axes; if (m || [lx, ly, rx, ry].some(v => Math.abs(v) > 0.35)) this.use('pad'); return this.kind === 'pad' ? [m, lx, -ly, rx, -ry, p.buttons[6]?.value ?? 0, p.buttons[7]?.value ?? 0] : null;
  }
}
