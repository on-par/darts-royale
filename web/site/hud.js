// Draws the match overlay from the JSON Game.swift sends thirty times a second. Same layout and wording as HUD.swift, CallHUD.swift and DropHUD.swift.
import { icon } from './icons.js';

const $ = (tag, cls, html) => { const e = document.createElement(tag); if (cls) e.className = cls; if (html != null) e.innerHTML = html; return e; }, hex = c => '#' + c.toString(16).padStart(6, '0'), clock = t => { const v = Math.max(0, Math.ceil(t)); return `${v / 60 | 0}:${String(v % 60).padStart(2, '0')}`; };
export const safe = s => String(s ?? '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const FONT = 'ui-rounded, Nunito, system-ui, sans-serif', cap = s => s[0].toUpperCase() + s.slice(1);

export class HUD {
  constructor(root, ink) {
    this.root = root; this.ink = ink; this.c = ink.getContext('2d'); this.memo = new Map(); const add = (n, e) => (this[n] = e, root.append(e), e);
    add('wet', $('div', 'vig wet')); add('low', $('div', 'vig low')); add('mini', $('div', 'mini')); this.map = $('canvas'); this.place = $('span', 'shade'); this.mini.append(this.map, this.place); add('call', $('div', 'call')); add('top', $('div', 'top')); this.chips = $('div', 'chiprow'); this.say = $('div', 'say'); this.lesson = $('div', 'say lesson'); this.chrono = $('div', 'shade num'); this.top.append(this.chips, this.say, this.lesson, this.chrono);
    add('feed', $('div', 'feed')); add('verdict', $('div', 'verdict shade')); add('foot', $('div', 'foot')); this.note = $('div', 'note shade'); this.ask = $('div', 'ask'); this.heal = $('div', 'ask heal'); this.drop = $('div', 'drop card'); this.slots = $('div', 'slots'); this.vest = $('div', 'vest shade', `<div class="meters"><div><i></i></div><div><i></i></div></div><b class="num"></b><span class="s">${icon('snack')}<em class="num"></em></span><span class="g">${icon('burst')}<em class="num"></em></span><span class="t">${icon('ticket')}<em class="num"></em></span>`); this.foot.append(this.note, this.heal, this.ask, this.drop, this.slots, this.vest); for (const e of this.vest.querySelectorAll('em')) e.style.fontStyle = 'normal';
    add('bigMap', $('canvas', 'whole')); add('hold', $('div', 'hold', 'Click to aim with the mouse')); this.bigMap.hidden = this.hold.hidden = true;
  }
  /// Writes only what changed.
  set(el, html) { if (this.memo.get(el) !== html) { this.memo.set(el, html); el.innerHTML = html; } el.hidden = html === ''; }
  start(info, picture) { this.info = info; this.picture = picture; this.memo.clear(); this.bigMap.hidden = true; }
  resize() { const d = Math.min(devicePixelRatio || 1, 2), w = innerWidth, h = innerHeight; if (this.ink.width !== w * d | 0 || this.ink.height !== h * d | 0) { this.ink.width = w * d | 0; this.ink.height = h * d | 0; } this.c.setTransform(d, 0, 0, d, 0, 0); return [w, h, d]; }
  clear() { this.c.setTransform(1, 0, 0, 1, 0, 0); this.c.clearRect(0, 0, this.ink.width, this.ink.height); }

  update(s, kind, tiers) {
    this.s = s; const call = s.call, royale = s.mode.startsWith('royale'), key = (k, p) => kind === 'mouse' ? `<kbd>${k}</kbd>` : kind === 'pad' ? `<kbd>${p}</kbd>` : '';
    this.wet.classList.toggle('on', s.soaked); this.low.classList.toggle('on', s.vest < 35 && s.life === 'active'); this.mini.hidden = !!call; if (!call) { this.set(this.place, safe(s.place)); this.drawMap(this.map, s.pos, 58, false); if (!this.bigMap.hidden) this.drawMap(this.bigMap, [0, 0], this.info.extent > 100 ? 160 : this.info.extent, true); }
    const pill = (i, t, c) => `<div class="pill num" style="background:${c}">${icon(i)}${t}</div>`;
    this.set(this.chips, royale ? pill('people', s.alive, 'rgb(20 38 63/.88)') + pill('target', s.tags, 'rgb(240 86 43/.88)') + (s.life === 'aboard' ? '' : pill('drop', s.shrinking ? 'Moving' : clock(s.soakTimer), s.shrinking ? '#12a5b5' : '#2d6cdf')) : s.mode === 'brawl' ? pill('people', s.scores[0], '#1599c4') + `<span class="time shade num">${clock(s.clock)}</span>` + pill('people', s.scores[1], '#f0562b') : s.drill > 0 ? pill('clock', clock(s.drill), '#14263f') + pill('star', s.score, '#f0562b') + (s.combo > 1 ? pill('burst', '×' + s.combo, '#f25f9c') : '') : '');
    this.set(this.say, s.caption && this.captions !== false ? `<b>${safe(s.who)}</b>${safe(s.caption)}` : ''); this.set(this.lesson, s.lesson >= 0 ? `<b>${s.lesson + 1}/${s.lessons} ${safe(s.lessonTitle)}</b>${safe(s.lessonText)}` : ''); this.set(this.chrono, safe(s.chrono));
    this.set(this.feed, s.feed.map(f => `<div class="${f.mine ? 'me' : ''}">${safe(f.a)} ${icon(f.icon)} ${safe(f.b)}</div>`).join(''));
    let note = s.notice ? safe(s.notice) : ''; const more = t => { note += (note ? '<br>' : '') + t; };
    if (s.life === 'downed') more(`You're down<br><small>A teammate can high-five you back in · ${s.downTime | 0}s</small>`); if (s.spectating) more('Tag Cam · ' + safe(s.spectating)); if (s.life === 'out' && s.mode === 'brawl') more('Back in a moment…'); if (s.life === 'gliding') more('Look down to dive'); if (royale && s.soakDistance > 0 && s.life === 'active' && (s.shrinking || s.soakTimer < 25)) more(`Dry zone ${s.soakDistance | 0} m`);
    this.set(this.note, note); this.set(this.ask, s.prompt && s.life !== 'aboard' && !call ? key('E', 'X') + safe(s.prompt) : ''); this.set(this.heal, s.heal ? (s.snacks ? key('H', 'D-pad ↑') : '') + icon('snack') + safe(s.heal) : ''); this.board(s, key, kind); this.calling(call, kind, key);
    const fit = s.life === 'active' && !call; this.vest.hidden = !fit;
    this.set(this.slots, fit ? s.blasters.map((b, i) => `<button class="slot ${i === s.active ? 'on' : ''}" data-slot="${i}" tabindex="-1"><i style="background:${hex(tiers[b.tier])}"></i><span><small>${safe(b.name)}${b.mods ? ' ' + '+'.repeat(b.mods) : ''}</small><b class="num ${b.mag ? '' : 'none'}">${b.mag}</b><em class="num">${b.reserve > 900 ? '∞' : b.reserve}</em></span></button>`).join('') : '');
    if (fit) { const [p, v] = this.vest.querySelectorAll('.meters div'), [n1, n2, n3] = this.vest.querySelectorAll('em'); p.firstChild.style.width = s.padding + '%'; v.firstChild.style.width = s.vest + '%'; v.classList.toggle('low', s.vest < 35); this.vest.querySelector(':scope > b').textContent = Math.ceil(s.vest); n1.textContent = s.snacks; n2.textContent = s.gadgets + ' ' + (kind === 'touch' ? '' : s.gadgets ? s.gadget : ''); n3.textContent = s.tickets; this.vest.querySelector('.t').hidden = !royale; }
    this.reticle(s);
  }
  board(s, key, kind) {
    const d = s.drop; if (!d) { this.set(this.drop, ''); return; } const up = d.fuse > 0, ball = (n, c = '') => `<span class="ball num ${c}" style="--c:${hex(this.balls[n % this.balls.length])}">${n}</span>`; this.drop.classList.toggle('up', up);
    const act = kind === 'touch' ? '' : `<div class="row" style="justify-content:center">${key('Space', 'A')}<small>Launch now</small>${d.canThrow ? key('F', 'Y') + '<small>Throw it back</small>' : ''}</div>`;
    this.set(this.drop, (up ? `<div class="who">${ball(d.mine)}<div>${d.squad ? 'Your squad is up!' : 'Your number is up!'}<br><small class="num">Cannon fires in ${Math.ceil(d.fuse)}</small></div></div>` : (d.recent[0] ? `<div class="who">${ball(d.recent[0].n)}<div class="grow"><small>Now firing</small><br>${safe(d.recent[0].name)}</div>${d.recent.slice(1, 4).map(b => ball(b.n, 's')).join('')}</div>` : '<div class="who">The tumbler is warming up</div>') + `<div class="row"><b>${d.squad ? 'Your squad' : 'You'}</b>${ball(d.mine, 's')}<small>Go any time, or wait for your ball</small></div>`) + `<div class="route"><i style="width:${(d.route * 100).toFixed(0)}%"></i></div>` + act);
  }
  calling(c, kind, key) {
    this.call.hidden = !c; if (!c) { this.set(this.verdict, ''); return; } const doing = c.mine && (c.phase === 'plan' || c.phase === 'attempt');
    this.set(this.call, `<div class="card"><h2><span>${safe(c.title)}</span>${doing ? `<span class="num" style="color:${c.time < 10 ? '#f0562b' : '#14263f99'}">${Math.max(0, Math.ceil(c.time))}</span>` : ''}</h2>${c.twist ? `<div class="twist"><b>${safe(c.twist)}</b>${safe(c.rule)}</div>` : ''}${c.steps.length ? c.steps.map((t, i) => `<div class="step ${i < c.done ? 'ok' : ''}"><i>${i < c.done ? '✓' : i + 1}</i>${safe(cap(t))}</div>`).join('') : `<p>${safe(c.line)}</p>`}</div>` + c.seats.map(s => `<div class="seat ${s.up ? 'up' : ''} ${s.letters >= c.word.length ? 'out' : ''}"><span>${safe(s.name)}</span>${[...c.word].map((l, i) => `<i class="${i < s.letters ? 'on' : ''}">${l}</i>`).join('')}</div>`).join(''));
    this.set(this.verdict, c.verdict ? `<h1>${c.made ? 'MADE IT' : 'NO GOOD'}</h1><b>${safe(c.verdict)}</b>` : ''); this.verdict.classList.toggle('ok', c.made); if (!doing) return;
    const move = kind === 'mouse' ? 'W A S D' : 'Left stick', aim = kind === 'mouse' ? 'Hold right mouse' : 'Aim'; let h = '';
    if (c.watch) h += '<b class="shade" style="color:#f25f9c;font-size:17px">Remember this line</b>'; if (c.bend != null) h += `<div class="bend" style="margin:6px auto"><i style="left:${66 + c.bend * 66}px"></i></div>`;
    h += `<div class="hint shade">${c.bend != null ? (c.planted ? move + ' bends the disc' : `${aim}, then ${move} bends the disc`) : c.planted ? move + ' fine-tunes your aim' : `${safe(c.blaster)} · ${aim} to plant your feet${kind === 'mouse' ? ' · F for the next blaster' : ''}`}</div>`; this.set(this.note, h + (this.s.notice ? `<div>${safe(this.s.notice)}</div>` : ''));
    if (c.phase === 'plan') this.set(this.ask, c.problem ? safe(c.problem) : key('E', 'A') + 'Call it');
  }

  reticle(s) {
    const [w, h] = this.resize(), c = this.c, x = w / 2, y = h / 2; c.clearRect(0, 0, w, h); c.lineCap = 'round'; c.textAlign = 'center';
    const text = (t, x, y, px, col, a = 1) => { c.globalAlpha = a; c.font = `900 ${px}px ${FONT}`; c.lineWidth = 3; c.lineJoin = 'round'; c.strokeStyle = 'rgb(20 38 63 / .75)'; c.strokeText(t, x, y); c.fillStyle = col; c.fillText(t, x, y); c.globalAlpha = 1; };
    for (const m of s.markers) { let at = m.y; if (m.symbol) { const col = hex(m.color); c.fillStyle = col; c.strokeStyle = 'rgb(20 38 63 / .8)'; c.lineWidth = 2; c.beginPath(); if (m.symbol.startsWith('arrow')) { c.moveTo(m.x - 6, at); c.lineTo(m.x + 6, at); c.lineTo(m.x, at + 9); c.closePath(); } else c.arc(m.x, at + 5, 6, 0, 7); c.stroke(); c.fill(); at -= 5; } if (m.text) text(m.text, m.x, at, 12, '#fff'); }
    if (s.life !== 'active') return; const hot = s.onEnemy ? '#ff6b2c' : '#fff', k = s.aiming ? s.spread * 0.6 : s.spread, arc = (r, a, b, col, lw) => { c.strokeStyle = col; c.lineWidth = lw; c.beginPath(); c.arc(x, y, r, a, b); c.stroke(); };
    c.shadowColor = 'rgb(0 0 0 / .7)'; c.shadowBlur = 2; c.strokeStyle = hot; c.lineWidth = 2.5; c.beginPath(); for (const [a, b] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { c.moveTo(x + a * (k + 1), y + b * (k + 1)); c.lineTo(x + a * (k + 9), y + b * (k + 9)); } c.stroke(); c.fillStyle = hot; c.beginPath(); c.arc(x, y, 2, 0, 7); c.fill();
    if (s.scoped) { c.strokeStyle = 'rgb(255 255 255 / .85)'; c.lineWidth = 1.5; c.beginPath(); for (let i = 1; i < 5; i++) { const l = 11 - i * 1.5; c.moveTo(x - l, y + i * 15); c.lineTo(x + l, y + i * 15); } c.stroke(); }
    if (s.chargeKind && s.charge > 0.02 && !(s.chargeKind === 3 && s.charge >= 1)) { const a = Math.PI / 4, q = Math.PI / 2; arc(29, a, a + q, 'rgb(0 0 0 / .35)', 5); if (s.chargeKind === 3) arc(29, a + q * 0.5, a + q * 0.82, 'rgb(255 197 49 / .9)', 5); arc(29, a, a + q * s.charge, s.chargeKind === 1 && s.charge > 0.82 || s.chargeKind === 2 && s.charge > 0.97 ? '#7cf24a' : '#fff', 3); }
    for (const [v, col] of [[s.reload, '#fff'], [s.eating, '#7cf24a'], [s.reviving, '#ffc531']]) if (v > 0) arc(20, -Math.PI / 2, -Math.PI / 2 + v * 2 * Math.PI, col, 4);
    if (s.hit >= 0 && s.hit < 0.18) { c.strokeStyle = s.beacon ? '#ffc531' : '#fff'; c.lineWidth = 3; c.beginPath(); for (const [a, b] of [[1, 1], [1, -1], [-1, 1], [-1, -1]]) { c.moveTo(x + a * 7, y + b * 7); c.lineTo(x + a * 15, y + b * 15); } c.stroke(); }
    if (s.tagged >= 0 && s.tagged < 0.45) { c.globalAlpha = 1 - s.tagged / 0.45; arc(20 + s.tagged * 65, 0, 7, '#f0562b', 4); c.globalAlpha = 1; } c.shadowBlur = 0;
    for (const [a, t] of s.hurt) { c.globalAlpha = Math.max(0, 1 - t / 1.1); const m = -Math.PI / 2 - a; arc(95, m - 0.28, m + 0.28, '#f0562b', 9); } for (const [a, t] of s.sounds) { c.globalAlpha = Math.max(0, 0.8 * (1 - t / 0.9)); const m = -Math.PI / 2 - a; for (const r of [108, 114]) arc(r, m - 0.05, m + 0.05, '#fff', 2.5); } c.globalAlpha = 1; c.textAlign = 'left';
    s.pops.slice().reverse().forEach((p, i) => text(p.text, x + 56, y - 14 + i * 20, p.big ? 22 : 16, hex(p.color), Math.max(0, 1 - Math.max(0, p.age - 0.45) / 0.45)));
  }

  drawMap(el, mid, span, big) {
    const s = this.s, size = el.clientWidth || 100, d = Math.min(devicePixelRatio || 1, 2); if (el.width !== size * d | 0) el.width = el.height = size * d | 0; const c = el.getContext('2d'); c.setTransform(d, 0, 0, d, 0, 0); const k = size / (span * 2), X = v => (v - mid[0] + span) * k, Y = v => (v - mid[1] + span) * k, E = this.info.extent; c.fillStyle = '#7dae5c'; c.fillRect(0, 0, size, size); if (this.picture) c.drawImage(this.picture, X(-E), Y(-E), E * 2 * k, E * 2 * k);
    if (s.soakRadius < 900) { const r = s.soakRadius * k; c.fillStyle = 'rgb(47 168 224 / .45)'; c.beginPath(); c.rect(0, 0, size, size); c.arc(X(s.soak[0]), Y(s.soak[1]), r, 0, 7, true); c.fill('evenodd'); c.strokeStyle = '#9be8ff'; c.lineWidth = 2; c.beginPath(); c.arc(X(s.soak[0]), Y(s.soak[1]), r, 0, 7); c.stroke(); if (s.nextRadius < s.soakRadius - 0.5) { c.strokeStyle = '#fff'; c.setLineDash([5, 3]); c.beginPath(); c.arc(X(s.next[0]), Y(s.next[1]), s.nextRadius * k, 0, 7); c.stroke(); c.setLineDash([]); } }
    if (big) { c.textAlign = 'center'; c.font = `900 12px ${FONT}`; for (const p of this.info.places) { c.lineWidth = 3; c.strokeStyle = '#fff'; c.strokeText(p.name, X(p.x), Y(p.y)); c.fillStyle = '#14263f'; c.fillText(p.name, X(p.x), Y(p.y)); } }
    c.lineWidth = 1.5; for (const [x, y] of s.drops) { c.fillStyle = '#ffc531'; c.strokeStyle = '#14263f'; c.fillRect(X(x) - 5, Y(y) - 5, 10, 10); c.strokeRect(X(x) - 5, Y(y) - 5, 10, 10); } for (const [x, y] of s.mates) { c.fillStyle = '#35d0ff'; c.strokeStyle = '#fff'; c.beginPath(); c.arc(X(x), Y(y), 4, 0, 7); c.fill(); c.stroke(); }
    c.save(); c.translate(X(s.pos[0]), Y(s.pos[1])); c.rotate(-s.yaw); c.beginPath(); c.moveTo(0, -8); c.lineTo(6, 6); c.lineTo(0, 3); c.lineTo(-6, 6); c.closePath(); c.fillStyle = '#f0562b'; c.strokeStyle = '#fff'; c.fill(); c.stroke(); c.restore();
  }
}
