// The same bundled sounds as on iOS, with several takes of each, placed around the listener.
export class Sound {
  constructor() { this.last = {}; this.volume = 0.9; this.tune = 0.5; this.wantMusic = false; this.live = 0; this.at = [0, 0, 0]; }
  /// Browsers only let a page make noise after you have touched it.
  wake() { if (!this.ctx) return; if (this.ctx.state !== 'running') this.ctx.resume().then(() => this.music(this.wantMusic)).catch(() => {}); }
  async load(get) {
    const Ctx = window.AudioContext ?? window.webkitAudioContext; if (!Ctx) return;
    const c = this.ctx = new Ctx({ latencyHint: 'interactive' }); this.out = c.createGain(); this.out.connect(c.destination); this.song = c.createGain(); this.song.connect(this.out); this.levels(this.volume, this.tune); if (navigator.userActivation?.hasBeenActive) this.wake();
    const [index, bank] = await Promise.all([get('sounds.json').then(r => r.json()), get('sounds.flac').then(r => r.arrayBuffer()).then(b => c.decodeAudioData(b))]);
    this.index = index; this.bank = bank; const loop = (name, to) => { const s = c.createBufferSource(), g = c.createGain(), t = index[name]?.[0]; if (!t) return null; s.buffer = bank; s.loop = true; s.loopStart = t[0]; s.loopEnd = t[0] + t[1]; g.gain.value = 0; s.connect(g); g.connect(to); s.start(0, t[0]); return { s, g }; };
    this.whirr = [0, 1, 2].map(i => { const p = i ? this.panner() : null; if (p) p.connect(this.out); const l = loop('whirr', p ?? this.out); if (l) l.p = p; return l; }); this.spray = loop('spray', this.out); this.surf = loop('surf', this.out);
    get('music.mp3').then(r => r.arrayBuffer()).then(b => c.decodeAudioData(b)).then(b => { this.songBuffer = b; this.music(this.wantMusic); }).catch(() => {});
  }
  panner() { const p = this.ctx.createPanner(); p.panningModel = 'HRTF'; p.distanceModel = 'inverse'; p.refDistance = 4; p.rolloffFactor = 1.1; return p; }
  put(p, x, y, z) { if (p.positionX) { p.positionX.value = x; p.positionY.value = y; p.positionZ.value = z; } else p.setPosition(x, y, z); }
  levels(v, m) { this.volume = v; this.tune = m; if (this.out) { this.out.gain.value = v; this.song.gain.value = m * 0.55; } }
  music(on) {
    this.wantMusic = on; if (!this.songBuffer || this.ctx.state !== 'running') return;
    if (on && !this.playing) { const s = this.playing = this.ctx.createBufferSource(); s.buffer = this.songBuffer; s.loop = true; s.connect(this.song); s.start(); } else if (!on && this.playing) { this.playing.stop(); this.playing = null; }
  }
  play(name, gain, placed, x, y, z) {
    const takes = this.index?.[name]; if (!takes || this.ctx.state !== 'running' || this.live > 26) return;
    let i = Math.random() * takes.length | 0; if (takes.length > 1 && i === this.last[name]) i = (i + 1) % takes.length; this.last[name] = i;
    const c = this.ctx, s = c.createBufferSource(), g = c.createGain(); s.buffer = this.bank; g.gain.value = gain; s.connect(g); let end = g;
    if (placed) { const p = this.panner(); this.put(p, x, y, z); g.connect(p); end = p; } end.connect(this.out); this.live++; s.onended = () => { this.live--; end.disconnect(); }; s.start(0, takes[i][0], takes[i][1]);
  }
  /// x, y, z, yaw, own flywheel, soak, sea, then other people's flywheels.
  listen(v) {
    const c = this.ctx; if (!this.whirr?.[0] || c.state !== 'running') return; const l = c.listener, [x, y, z, yaw, whine, soak, sea, n] = v, fx = -Math.sin(yaw), fz = -Math.cos(yaw), t = c.currentTime, to = (p, v) => p.setTargetAtTime(v, t, 0.03); this.at = [x, y, z];
    if (l.positionX) { l.positionX.value = x; l.positionY.value = y; l.positionZ.value = z; l.forwardX.value = fx; l.forwardZ.value = fz; l.forwardY.value = 0; l.upY.value = 1; l.upX.value = l.upZ.value = 0; } else { l.setPosition(x, y, z); l.setOrientation(fx, 0, fz, 0, 1, 0); }
    to(this.whirr[0].g.gain, whine * 0.2); to(this.whirr[0].s.playbackRate, 0.45 + whine * 1.1);
    for (let i = 0; i < 2; i++) { const w = this.whirr[i + 1]; if (i < n) { const [a, b, d, k] = v.subarray(8 + i * 4, 12 + i * 4); this.put(w.p, a, b, d); to(w.g.gain, k * 0.13 * Math.max(0, 1 - Math.hypot(a - x, b - y, d - z) / 32)); to(w.s.playbackRate, 0.45 + k * 1.1); } else to(w.g.gain, 0); }
    to(this.spray.g.gain, soak * 0.5); to(this.surf.g.gain, sea * 0.22);
  }
  quiet() { if (this.whirr?.[0]) for (const w of [...this.whirr, this.spray, this.surf]) w.g.gain.setTargetAtTime(0, this.ctx.currentTime, 0.03); }
}
