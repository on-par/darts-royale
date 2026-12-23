"""Models the game's sound effects from what makes them: damped plastic, springs, air, foam on cloth, and voices.

    blender -b --factory-startup -P tools/build_sounds.py -- <output folder> [folder of recordings]

(Blender is only used for the numpy it ships with.) A recording named like a sound, for example
prime_0.wav, in the second folder replaces every modelled take of that sound.
"""
import sys, os, wave, glob, shutil
import numpy as np
A = sys.argv[sys.argv.index('--') + 1:]; OUT = A[0]; REC = A[1] if len(A) > 1 else None
SR = 44100; os.makedirs(OUT, exist_ok=True); rng = np.random.default_rng(11)
u = lambda a, b: rng.uniform(a, b)
T = lambda d: np.arange(int(d * SR)) / SR

def band(n, lo, hi, soft=.35):
    """Noise between two frequencies with gentle skirts."""
    X = np.fft.rfft(rng.standard_normal(n + 512)); f = np.maximum(np.fft.rfftfreq(n + 512, 1 / SR), 1)
    X *= 1 / (1 + (lo / f) ** (2 / soft)) / (1 + (f / hi) ** (2 / soft)); y = np.fft.irfft(X, n + 512)[:n]; return y / (np.abs(y).max() + 1e-9)
def filt(x, lo=None, hi=None, order=2):
    n = len(x); X = np.fft.rfft(x, 2 * n); f = np.maximum(np.fft.rfftfreq(2 * n, 1 / SR), 1)
    if lo: X *= 1 / np.sqrt(1 + (lo / f) ** (2 * order))
    if hi: X *= 1 / np.sqrt(1 + (f / hi) ** (2 * order))
    return np.fft.irfft(X, 2 * n)[:n]
def env(t, a, d, p=1.): return np.minimum(1, t / a) * np.exp(-(np.maximum(0, t - a) / d) ** p)
class Mix:
    def __init__(s, d): s.x = np.zeros(int(d * SR))
    def add(s, at, y, g=1.):
        i = int(at * SR); y = y[:max(0, len(s.x) - i)]; s.x[i:i + len(y)] += y * g; return s
    def out(s, peak=.9, drive=1., room=.10, lo=45):
        x = s.x / (np.abs(s.x).max() + 1e-9); x = np.tanh(x * drive) / np.tanh(drive)
        if room:   # a few dull reflections: outdoors, houses around
            w = filt(x, 200, 2600); y = x.copy()
            for dt, g in ((.011, .55), (.023, .4), (.041, .42), (.067, .28), (.103, .2)):
                k = int(dt * u(.9, 1.1) * SR)
                if k < len(x): y[k:] += w[:-k] * g * room * 2
            x = y
        x = filt(x, lo); k = min(400, len(x)); x[-k:] *= np.linspace(1, 0, k); return x / (np.abs(x).max() + 1e-9) * peak
def modes(d, fs, taus, gs, strike=.0007):
    """A struck object: many short, inharmonic, heavily damped resonances excited by a tiny noisy contact."""
    t = T(d); y = sum(g * np.exp(-t / tau) * np.sin(2 * np.pi * f * t + u(0, 6)) for f, tau, g in zip(fs, taus, gs)); n = max(4, int(strike * SR)); k = np.hanning(n * 2) * (1 + .8 * rng.standard_normal(n * 2)); return np.convolve(y, k)[:len(t)] / n
def plastic(size=1., hard=1., d=.09):
    """ABS shell. Bigger is lower; damping keeps it a clack and never a ring."""
    f = np.array([310, 540, 820, 1240, 1750, 2480, 3350, 4600, 6100]) / size * rng.uniform(.93, 1.07, 9); tau = np.array([5, 5, 4.6, 4, 3.4, 2.8, 2.2, 1.7, 1.3]) * 1e-3 * size ** .5
    y = modes(d, f, tau, np.array([.5, .75, .9, 1, .85, .7 * hard, .5 * hard, .4 * hard, .3 * hard])); t = T(d); return y / np.abs(y).max() + band(len(t), 1800, 9000) * env(t, .0002, .0022) * .7 * hard
def metal(size=1., d=.12, ring=1.):
    f = np.array([1130, 1890, 2710, 3920, 5230, 7050]) / size * rng.uniform(.95, 1.05, 6); y = modes(d, f, np.array([13, 11, 9, 7, 5, 3]) * 1e-3 * ring, [.5, .8, 1, .8, .6, .4], .0003); return y / np.abs(y).max()
def thud(f0, f1, d, tau):
    t = T(d); f = f1 + (f0 - f1) * np.exp(-t / .012); return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(t, .0012, tau)
def scrape(d, lo, hi, grain=170, up=True):
    """Plastic rail sliding on plastic: noise chopped by stick-slip."""
    t = T(d); s = np.interp(t, np.sort(rng.uniform(0, d, max(3, int(grain * d)))), rng.uniform(.25, 1, max(3, int(grain * d)))); e = np.sin(np.pi * np.clip(t / d, 0, 1)) ** .6 * (np.linspace(.5, 1.1, len(t)) if up else np.linspace(1.1, .6, len(t))); return band(len(t), lo, hi) * s * e
def coil(d, f=1500, g=1.):
    """The spring itself: a dispersive shiver, quiet under everything else."""
    t = T(d); y = sum(np.sin(2 * np.pi * (f * k ** 1.35 * (1 + .05 * np.exp(-t / .02))) * t + u(0, 6)) * np.exp(-t / (.030 / k ** .6)) / k for k in range(1, 7)); return filt(y / np.abs(y).max(), 900) * g * (1 + .4 * band(len(t), 40, 160))
def puff(d, tau, f0, f1, wide=1.6):
    """Air leaving a barrel: noise whose pitch falls as the pressure goes."""
    t = T(d); k = np.exp(-t / (tau * 1.2)); hi = band(len(t), f0 / wide, f0 * wide); lo = band(len(t), f1 / wide, f1 * wide); return (hi * k + lo * (1 - k)) * env(t, .0015, tau)

def kachak(crisp=1., size=1.):
    """KA: the slide hits its rear stop as the spring loads. CHAK: it runs home and the catch snaps over."""
    m = Mix(.42); a = u(.050, .064); gap = u(.085, .105)
    m.add(.000, plastic(.7, .7), .30).add(.004, scrape(a, 1300, 5200), .34).add(.01, coil(a, u(900, 1100)), .06)
    m.add(a, plastic(1.45 * size, 1.0 * crisp), .95).add(a, thud(260, 125, .08, .020), .75).add(a + .003, metal(1.3), .20).add(a + .012, plastic(.9, .6), .25)
    b = a + gap; m.add(b - .044, scrape(.044, 1700, 6500, 240), .42)
    m.add(b, plastic(1.1 * size, 1.35 * crisp), 1.05).add(b, thud(330, 165, .07, .015), .7).add(b + u(.005, .008), metal(.95), .34 * crisp).add(b + u(.013, .018), plastic(.62, 1.2), .50 * crisp).add(b + .03, coil(.12, 1300), .05)
    return m.out(.88, 1.5)
def spring_shot(size=1., air=1.):
    """Catch lets go, piston slams the end of the tube, air follows the dart out."""
    m = Mix(.36); s = u(.006, .009)
    m.add(0, plastic(.6, 1.1), .35).add(0, metal(1.1), .12)
    m.add(s, thud(210 / size, 88 / size, .12, .030), 1.0).add(s, plastic(1.6 * size, .9), .8).add(s + .001, puff(.22, .034, 2100, 620), 1.05 * air).add(s + .004, puff(.12, .016, 4200, 1800), .5 * air).add(s, coil(.16, u(1050, 1250)), .10).add(s + u(.03, .04), plastic(1.1, .4), .14)
    return m.out(.92, 1.8)
def flywheel_shot():
    m = Mix(.24); m.add(0, plastic(.75, .8), .5).add(.012, puff(.13, .020, 2900, 900, 1.9), 1.0).add(.012, thud(190, 105, .07, .016), .55); t = T(.12); f = 410 - 70 * np.exp(-t / .03); ph = np.cumsum(f) / SR
    m.add(.010, filt(((ph % 1) - .5) * env(t, .004, .035) * (1 + .5 * band(len(t), 60, 300)), 200, 2400), .28).add(.055, plastic(.8, .5), .22); return m.out(.85, 1.5)
def cloth_hit(hard=1., body=1.):
    """Foam into a T-shirt and a vest: a dull pat with a short slap on top."""
    m = Mix(.24); m.add(0, thud(u(170, 200), u(78, 92), .11, .024 * body), 1.0).add(0, band(int(.06 * SR), 250, 1300) * env(T(.06), .001, .013), .85).add(0, band(int(.03 * SR), 1600, 4800) * env(T(.03), .0004, .0042), .55 * hard).add(.016, band(int(.10 * SR), 700, 3200) * env(T(.10), .012, .028), .13); return m.out(.92, 1.7, .06)
def tup(lo, hi, tau, body=None, bg=.6, d=.16):
    """A light foam tip on something. `body` is what it hit."""
    m = Mix(d); m.add(0, band(int(.05 * SR), lo, hi) * env(T(.05), .0006, tau), 1.0).add(0, thud(260, 150, .05, .010), .45)
    if body is not None: m.add(.0005, body, bg)
    m.add(u(.045, .07), band(int(.03 * SR), 400, 2500) * env(T(.03), .001, .006), .12); return m.out(.8, 1.3, .08)
def panel(f, tau, d=.13, n=7):
    fs = f * np.array([1, 1.58, 2.21, 2.93, 3.9, 5.1, 6.6])[:n] * rng.uniform(.94, 1.06, n); y = modes(d, fs, tau * np.array([1, .8, .6, .5, .4, .3, .2])[:n], np.array([1, .8, .7, .5, .4, .25, .15])[:n]); return y / np.abs(y).max()
def step(kind):
    m = Mix(.26); heel, toe = 0, u(.055, .075)
    if kind == 'grass':
        for at, g in ((heel, 1), (toe, .7)):
            m.add(at, band(int(.09 * SR), 700, 5200) * env(T(.09), .006, .022) * (1 + .8 * band(int(.09 * SR), 90, 500)), .6 * g).add(at, thud(120, 70, .06, .015), .6 * g)
    elif kind == 'sand':
        for at, g in ((heel, 1), (toe, .8)): m.add(at, band(int(.11 * SR), 1400, 7500) * env(T(.11), .012, .030) * (1 + .9 * band(int(.11 * SR), 150, 900)), .7 * g).add(at, thud(100, 62, .06, .016), .4 * g)
    elif kind == 'wood': m.add(heel, panel(u(120, 145), .020), .9).add(heel, thud(150, 85, .08, .024), .9).add(toe, panel(u(160, 190), .012), .45).add(heel, band(int(.03 * SR), 900, 3600) * env(T(.03), .001, .006), .35)
    else:
        m.add(heel, thud(150, 90, .05, .011), .7).add(heel, band(int(.05 * SR), 450, 2800) * env(T(.05), .001, .009), .8).add(toe, band(int(.06 * SR), 1100, 5200) * env(T(.06), .006, .013), .42)
    return m.out(.7, 1.2, .05)

# --- voices --------------------------------------------------------------------------------------------------------
V = dict(ah=(730, 1140, 2500), oh=(500, 880, 2450), ow=(700, 1100, 2450), oo=(340, 850, 2250), uh=(620, 1180, 2500), ae=(690, 1700, 2500), eh=(560, 1800, 2550), m=(260, 1050, 2200))
#        pitch, tract size (longer tube, lower formants), breath
WHO = [(208, .885, .20), (118, 1.03, .16), (232, .855, .24), (99, 1.08, .20), (190, .92, .17), (134, .99, .22)]
def voice(who, path, dur, pitch, effort=1., onset=.012, tail=.09, breath=1., creak=0.):
    """A buzzing glottis through a moving mouth. `path` is [(time 0..1, vowel)], `pitch` [(time 0..1, ratio)]."""
    f0b, size, br = WHO[who]; t = T(dur); n = len(t); x = t / dur
    f0 = f0b * np.interp(x, *zip(*pitch)) * u(.96, 1.04); jit = np.interp(t, np.arange(0, dur + .02, .012), rng.normal(0, .010 + .016 * creak, len(np.arange(0, dur + .02, .012)))); f0 = f0 * (1 + jit) * (1 + .012 * np.sin(2 * np.pi * 5.3 * t + u(0, 6)))
    F = [np.interp(x, [p for p, _ in path], [V[v][k] / size for _, v in path]) for k in range(3)] + [np.full(n, 3550 / size), np.full(n, 4550 / size)]; BW = [95, 115, 150, 230, 300]
    amp = np.minimum(1, t / onset) ** .7 * np.clip((dur - t) / tail, 0, 1) ** 1.3 * (1 - .35 * x); shim = 1 + np.interp(t, np.arange(0, dur + .02, .009), rng.normal(0, .06 + .12 * creak, len(np.arange(0, dur + .02, .009))))
    ph = 2 * np.pi * np.cumsum(f0) / SR
    def tract(f):
        s = 1j * f; h = 1.
        for Fk, bw in zip(F, BW): h = h * (Fk ** 2 + (bw / 2) ** 2) / ((s + bw / 2) ** 2 + Fk ** 2)
        return h
    y = np.zeros(n); open_ = 1.15 - .30 * effort
    for k in range(1, int(9000 / f0.min())):
        f = k * f0; g = k ** -open_ * (f < 9500); a = tract(f) * f / 500     # lip radiation brightens
        y += np.real(a * np.exp(1j * (k * ph + .15 * k ** .5))) * g / k ** .35
    y /= np.abs(y).max()
    # Breath through the same mouth, strongest as the voice starts and lets go
    nz = np.zeros(n); W = 1024; hop = 256; win = np.hanning(W); src = rng.standard_normal(n + W); fr = np.maximum(np.fft.rfftfreq(W, 1 / SR), 20)
    for i in range(0, n, hop):
        c = min(n - 1, i); h = 1.
        for Fk, bw in zip(F, BW): h = h * Fk[c] ** 2 / (np.sqrt((Fk[c] ** 2 - fr ** 2) ** 2 + (bw * 2.2 * fr) ** 2))
        sg = np.fft.irfft(np.fft.rfft(src[i:i + W] * win) * h * (fr / (fr + 900)), W); e = min(n, i + W); nz[i:e] += sg[:e - i]
    nz /= np.abs(nz).max(); gate = .5 + .5 * np.cos(ph)
    out = (y * shim * (1 - .5 * br) + nz * br * breath * (.55 + .45 * gate) * (1 + 1.6 * np.exp(-t / .03) + 1.8 * smooth(x, .6, 1))) * amp
    m = Mix(dur + .12); m.add(0, out); return m.out(.85, 1.35 + .5 * effort, .07, 90)
def smooth(x, a, b): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def hurt(w, k):
    a = [lambda: voice(w, [(0, 'ae'), (.35, 'ah'), (1, 'oo')], u(.30, .36), [(0, 1.25), (.18, 1.62), (1, .95)], 1.1),                 # "ow!"
         lambda: voice(w, [(0, 'oh'), (1, 'oh')], u(.20, .25), [(0, 1.45), (.3, 1.38), (1, 1.02)], .9),                              # "oh!"
         lambda: voice(w, [(0, 'uh'), (.5, 'oo'), (1, 'oo')], u(.18, .22), [(0, 1.18), (1, .82)], 1.0, .006, .08, 2.6, .5),            # "oof"
         lambda: voice(w, [(0, 'ah'), (1, 'uh')], u(.17, .22), [(0, 1.55), (.2, 1.72), (1, 1.2)], 1.2, .005, .07, 1.5),                # "ah!"
         lambda: voice(w, [(0, 'oh'), (.4, 'ow'), (1, 'oo')], u(.36, .44), [(0, 1.1), (.25, 1.5), (.6, 1.25), (1, .85)], .9),          # "ohw"
         lambda: voice(w, [(0, 'uh'), (1, 'uh')], u(.13, .16), [(0, 1.2), (1, .9)], .9, .004, .07, 3.0, .8)]                           # "ugh"
    return a[k]()
def beaten(w, k):
    return voice(w, [(0, 'ah'), (.3, 'ow'), (.75, 'oh'), (1, 'oo')], u(.62, .74), [(0, 1.15), (.15, 1.48), (.55, 1.12), (1, .72)], .85, .02, .22, 1.3, .3) if k == 0 else voice(w, [(0, 'oh'), (.5, 'oh'), (1, 'm')], u(.55, .65), [(0, 1.28), (.4, 1.08), (1, .70)], .75, .02, .2, 1.4, .4)
def effort(w): return voice(w, [(0, 'uh'), (1, 'uh')], u(.12, .15), [(0, 1.15), (1, .95)], .5, .015, .07, 3.4)

def claps(d, n, g=1.):
    m = Mix(d)
    for _ in range(n):
        per, at = u(.21, .31), u(0, .35); lvl = u(.3, 1)
        while at < d - .1:
            c = u(900, 1600); m.add(at, band(int(.03 * SR), c * .6, c * 2.2) * env(T(.03), .0006, .0062), lvl * g * np.clip((d - at) / (d * .6), 0, 1)); at += per * u(.92, 1.08)
    return m.x
def reed(f, d, a=.03, r=.08):
    """An air horn: a metal diaphragm chattering in a bell."""
    t = T(d); f = f * (1 - .06 * np.exp(-t / .03)) * (1 + .003 * band(len(t), 5, 30)); ph = np.cumsum(f) / SR; p = ph % 1; y = np.where(p < .3, np.sin(np.pi * p / .3), -.35); return filt(y, 350, 4200) * np.minimum(1, t / a) * np.clip((d - t) / r, 0, 1) * (1 + .15 * band(len(t), 300, 3000))
def pea(d):
    t = T(d); tr = .5 + .5 * np.sin(2 * np.pi * 34 * t + 2 * np.sin(2 * np.pi * 3 * t)); f = 2750 + 130 * tr; return (np.sin(2 * np.pi * np.cumsum(f) / SR) + .6 * np.sin(2 * np.pi * np.cumsum(f * 1.13) / SR) + .5 * band(len(t), 2300, 4500)) * (.45 + .55 * tr) * np.minimum(1, t / .02) * np.clip((d - t) / .05, 0, 1)
def rustle(d, lo=900, hi=5200, grain=60): t = T(d); return band(len(t), lo, hi) * np.interp(t, np.linspace(0, d, max(4, int(grain * d))), rng.uniform(0, 1, max(4, int(grain * d))) ** 1.6) * np.sin(np.pi * t / d) ** .7
def whoosh(d, f0, f1, peak=.5):
    t = T(d); x = t / d; o = np.zeros(len(t))
    for c in np.geomspace(f0, f1, 7): i = np.log(c / f0) / np.log(f1 / f0); o += band(len(t), c * .75, c * 1.35) * np.exp(-((x - i) / .22) ** 2)
    return o * np.where(x < peak, (x / peak) ** 2, ((1 - x) / (1 - peak)) ** 1.3)

S = {}
def put(name, n, f):
    for k in range(n): S['%s_%d' % (name, k)] = f(k)
put('prime', 5, lambda k: kachak()); put('snap', 3, lambda k: kachak(1.5, .86))
put('spring', 5, lambda k: spring_shot()); put('flywheelShot', 6, lambda k: flywheel_shot())
put('air', 3, lambda k: Mix(.6).add(0, thud(180, 62, .3, .070), 1).add(0, puff(.5, .095, 1500, 420), 1.2).add(0, puff(.2, .03, 3800, 1400), .5).add(0, plastic(2, .8), .5).out(.95, 2.0))
def bow(k):
    t = T(.3); tw = sum(np.sin(2 * np.pi * 98 * j * (1 + .0004 * j * j) * t) * np.exp(-t / (.055 / j ** .7)) / j for j in range(1, 14)); return Mix(.38).add(0, tw * (1 + .3 * band(len(t), 30, 200)), .7).add(0, plastic(1.2, .8), .5).add(.004, whoosh(.2, 1800, 500, .12), .8).add(0, thud(160, 80, .1, .02), .5).out(.85, 1.5)
put('bow', 3, bow)
put('discShot', 3, lambda k: Mix(.36).add(0, plastic(1., 1.1), .8).add(0, thud(200, 110, .08, .016), .7).add(.008, whoosh(.26, 900, 2300, .15) * (1 + .7 * np.sin(2 * np.pi * 46 * T(.26))), .8).out(.85, 1.5))
put('dry', 2, lambda k: Mix(.14).add(0, plastic(.55, .8), .8).add(.022, plastic(.8, .5), .35).add(0, metal(.8, ring=.6), .12).out(.6, 1.2, .04))
put('reload', 3, lambda k: Mix(.5).add(0, plastic(.7, 1), .7).add(.03, scrape(.13, 900, 4200, 120, False), .55).add(.17, plastic(1.3, .6), .5).add(.22, rustle(.2, 700, 3800), .3).out(.75, 1.3, .05))
put('reloadDone', 3, lambda k: Mix(.4).add(0, scrape(.075, 1000, 4800, 160), .5).add(.08, plastic(1.4, 1), 1).add(.08, thud(240, 120, .08, .018), .9).add(.088, metal(1.1), .2).add(u(.15, .17), plastic(1.7, .6), .55).add(.15, thud(170, 100, .06, .014), .5).out(.85, 1.5, .06))
put('swap', 3, lambda k: Mix(.4).add(0, rustle(.16, 600, 3600), .6).add(.13, plastic(1.3, .7), .8).add(.18, plastic(.9, .6), .45).out(.7, 1.2, .05))
put('thwap', 6, lambda k: cloth_hit(u(.7, 1.2), u(.8, 1.2)))
put('padHit', 4, lambda k: Mix(.26).add(0, cloth_hit(.5, 1.5), .8).add(0, plastic(2.1, .45), .8).add(0, thud(150, 82, .1, .03), .8).out(.9, 1.5, .06))
put('beacon', 4, lambda k: Mix(.26).add(0, panel(u(430, 480), .017), 1).add(0, plastic(1.3, 1.1), .8).add(0, thud(240, 130, .06, .012), .7).add(.0, band(int(.02 * SR), 1500, 5000) * env(T(.02), .0004, .003), .5).out(.92, 1.6, .06))
def buzzer(k):
    t = T(.55); f = 172 * (1 + .01 * band(len(t), 3, 20)); p = np.cumsum(f) / SR % 1; y = filt(np.where(p < .5, 1., -1.), 220, 1700) * (1 + .2 * np.sin(2 * np.pi * 86 * t)); g = ((t < .17) | (t > .25)) * np.clip((.53 - t) / .05, 0, 1); g = np.convolve(g, np.ones(180) / 180, 'same'); return Mix(.72).add(0, cloth_hit(1.3, 1.4), 1.).add(.06, y * g, .34).out(.9, 1.4, .08)
put('tagOut', 2, buzzer)
put('impactSoft', 3, lambda k: tup(250, 1900, .008)); put('impactStone', 4, lambda k: tup(600, 4200, .005, plastic(1.6, .3), .3)); put('impactWood', 4, lambda k: tup(500, 3200, .005, panel(u(210, 300), .013), .9))
put('impactMetal', 4, lambda k: tup(500, 3600, .005, panel(u(260, 380), .030, .2), .75, .24)); put('impactGlass', 3, lambda k: tup(700, 4200, .004, panel(u(560, 760), .011), .7)); put('impactPlastic', 4, lambda k: tup(500, 3600, .005, plastic(1.8, .5), .8))
put('bounce', 4, lambda k: Mix(.16).add(0, thud(u(330, 400), 210, .07, .015), 1).add(0, band(int(.02 * SR), 700, 3500) * env(T(.02), .0005, .004), .6).out(.75, 1.4, .06))
put('pop', 2, lambda k: Mix(.9).add(0, band(int(.03 * SR), 500, 9000) * env(T(.03), .0002, .005), 1.2).add(0, thud(170, 55, .4, .09), 1.2).add(0, puff(.6, .11, 1900, 480), 1).add(.12, rustle(.7, 1500, 7000, 90), .3).out(.97, 2.4, .22))
put('puff', 2, lambda k: Mix(.3).add(0, puff(.26, .06, 1100, 500), 1).out(.6, 1, .05))
put('pickup', 3, lambda k: Mix(.3).add(0, rustle(.12, 900, 5000, 90), .7).add(.09, plastic(.8, .8), .8).add(.14, rustle(.1, 700, 3000), .35).out(.62, 1.2, .04))
put('chest', 2, lambda k: Mix(1.1).add(0, plastic(1.2, 1), .7).add(0, metal(1.2), .25).add(.09, scrape(.32, 500, 2400, 45), .5).add(.42, panel(118, .035, .2), 1).add(.42, thud(120, 65, .16, .04), .9).add(.5, rustle(.45, 900, 5200, 40), .45).add(.62, plastic(1.1, .6), .3).add(.72, plastic(.8, .6), .25).out(.88, 1.5, .1))
for kd in ('grass', 'sand', 'wood', 'hard'): put('step' + kd.capitalize(), 5, lambda k: step(kd))
put('jump', 3, lambda k: Mix(.3).add(0, rustle(.16, 500, 3200), .7).add(0, band(int(.06 * SR), 500, 2600) * env(T(.06), .003, .012), .6).add(0, thud(130, 80, .05, .012), .5).out(.55, 1.2, .04))
put('land', 3, lambda k: Mix(.4).add(0, thud(125, 58, .16, .040), 1).add(0, band(int(.07 * SR), 300, 2400) * env(T(.07), .001, .014), .8).add(.035, thud(110, 60, .1, .025), .5).add(.02, rustle(.2, 700, 3600), .3).out(.85, 1.6, .08))
put('slide', 2, lambda k: Mix(.8).add(0, band(int(.75 * SR), 450, 4200) * env(T(.75), .04, .26) * (.6 + .5 * band(int(.75 * SR), 20, 140)), 1).add(0, thud(120, 65, .1, .03), .6).out(.7, 1.2, .05))
put('roll', 2, lambda k: Mix(.6).add(0, rustle(.42, 400, 3400, 40), .8).add(.07, thud(120, 62, .12, .034), .9).add(.27, thud(105, 58, .12, .034), .8).add(.3, plastic(1.6, .3), .16).out(.78, 1.4, .06))
put('ui', 3, lambda k: Mix(.08).add(0, plastic(.62, .35, .05), 1).add(0, thud(300, 190, .04, .008), .6).out(.5, 1, 0)); put('uiBack', 2, lambda k: Mix(.09).add(0, plastic(.95, .3, .06), 1).add(0, thud(220, 140, .05, .010), .7).out(.5, 1, 0))
def crunch(k):
    m = Mix(.6)
    for c in range(3):
        at = c * .19
        for _ in range(16): m.add(at + abs(rng.normal(0, .03)), band(int(.012 * SR), u(900, 2000), u(3000, 7000)) * env(T(.012), .0003, .0026), u(.2, 1))
    return m.out(.62, 1.4, 0)
put('snack', 2, crunch)
put('trampoline', 2, lambda k: Mix(.8).add(0, thud(105, 62, .4, .11), 1.1).add(0, panel(92, .07, .4, 4), .4).add(0, coil(.35, 620), .13).add(.02, coil(.3, 480), .10).add(0, rustle(.2, 500, 2600), .35).out(.88, 1.6, .1))
put('cannon', 2, lambda k: Mix(1.2).add(0, thud(125, 42, .6, .15), 1.3).add(0, puff(1., .19, 1100, 300), 1.2).add(0, puff(.2, .03, 3600, 1500), .5).add(0, panel(75, .06, .4), .5).out(.97, 2.4, .25))
put('target', 4, lambda k: Mix(.4).add(0, panel(u(250, 290), .022, .25), 1).add(0, plastic(1.7, .9), .7).add(0, thud(190, 100, .09, .020), .8).add(u(.10, .13), plastic(1.3, .6), .25).add(u(.19, .22), plastic(1.1, .5), .12).out(.92, 1.6, .16))
put('whistle', 3, lambda k: Mix(.7).add(0, whoosh(.65, 2100, 1100, .3) * (1 + .4 * np.sin(2 * np.pi * 31 * T(.65))), 1).out(.55, 1, .05)); put('near', 5, lambda k: Mix(.26).add(0, whoosh(u(.17, .22), u(3000, 3800), u(750, 1000), .4), 1).out(.8, 1.3, .03))
put('horn', 1, lambda k: Mix(1.5).add(0, reed(277, 1.2), 1).add(.004, reed(349, 1.2), .8).add(0, band(int(1.2 * SR), 1500, 6000) * env(T(1.2), .03, 2), .10).out(.8, 1.7, .22)); put('supply', 1, lambda k: Mix(1.2).add(0, reed(330, .22), 1).add(.34, reed(330, .42), 1).out(.7, 1.6, .25)); put('bell', 1, lambda k: Mix(.75).add(0, pea(.5), 1).out(.55, 1.2, .16))
def crowd(kind):
    d = 2.6 if kind == 'win' else 1.4; m = Mix(d)
    if kind == 'win': m.add(0, claps(d, 11), .55)
    for i in range(12):
        w = i % 6; v = voice(w, [(0, 'eh'), (.3, 'ae'), (1, 'eh')], u(.8, 1.4), [(0, 1.2), (.2, u(1.7, 2.1)), (.7, u(1.6, 1.9)), (1, 1.2)], 1.1, .05, .4, 1.8) if kind == 'win' else voice(w, [(0, 'ah'), (.5, 'ow'), (1, 'oh')], u(.8, 1.0), [(0, 1.2), (.2, 1.3), (1, .78)], .7, .06, .35, 1.6); m.add(u(0, .35), filt(v, 200, 3800), u(.35, .8))
    return m.out(.8, 1.6, .3)
put('win', 1, lambda k: crowd('win')); put('lose', 1, lambda k: crowd('lose'))
put('noodle', 3, lambda k: Mix(.42).add(0, whoosh(.24, 400, 1500, .7), .8).add(.17, cloth_hit(1.3, 1.5), .9).out(.85, 1.4, .05))
put('fort', 1, lambda k: Mix(1.2).add(0, band(int(.95 * SR), 350, 3200) * np.minimum(1, T(.95) / .1) * np.clip((.95 - T(.95)) / .2, 0, 1), .8).add(0, rustle(1., 700, 4200, 30), .6).add(.88, thud(115, 62, .2, .05), 1).out(.8, 1.3, .1))
put('vacuum', 1, lambda k: Mix(1.2).add(0, band(int(1.1 * SR), 500, 4200) * np.sin(np.pi * T(1.1) / 1.1) ** .5, 1).add(0, filt(reed(176, 1.1, .3, .4), 100, 900), .5).out(.7, 1.2, .05))
for w in range(6): put('hurt%d' % w, 6, lambda k: hurt(w, k)); put('beaten%d' % w, 2, lambda k: beaten(w, k)); put('effort%d' % w, 2, lambda k: effort(w))
# Loops: a motor and gear whine, a sprinkler, surf
def loop(x, k): y = x[:-k].copy(); r = np.linspace(0, 1, k); y[:k] = y[:k] * np.sqrt(r) + x[-k:] * np.sqrt(1 - r); return y
def motor():
    t = T(1.4); w = 1 + .004 * band(len(t), 2, 14); y = 0
    for f, g in ((186, .5), (372, .45), (558, .3), (1116, .22), (2232, .16), (3348, .08)): y = y + g * np.sin(2 * np.pi * np.cumsum(f * w) / SR + u(0, 6)) * (1 + .35 * band(len(t), 20, 190))
    return loop(y + .55 * band(len(t), 700, 5200) * (1 + .3 * np.sin(2 * np.pi * 31 * t)), int(.3 * SR)) * .28
S['whirr_0'] = motor()
t = T(2.4); S['spray_0'] = loop(band(len(t), 1700, 8500) * (.55 + .45 * np.abs(np.sin(np.pi * 5 * t)) ** .6), int(.4 * SR)) * .6
t = T(9.); S['surf_0'] = loop(band(len(t), 160, 1900, .8) * (.3 + .7 * (.5 - .5 * np.cos(2 * np.pi * t / 8.)) ** 2) + .25 * band(len(t), 2000, 7000) * (.5 - .5 * np.cos(2 * np.pi * (t - .7) / 8.)) ** 4, SR) * .7

real = {}
if REC and os.path.isdir(REC):
    for f in sorted(glob.glob(REC + '/*_*.wav')): real.setdefault(os.path.basename(f).rsplit('_', 1)[0], []).append(f)
for f in glob.glob(OUT + '/*.wav'): os.remove(f)
for n, x in S.items():
    if n.rsplit('_', 1)[0] in real: continue
    with wave.open('%s/%s.wav' % (OUT, n), 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((np.clip(x, -1, 1) * 32700).astype('<i2').tobytes())
for fs in real.values():
    for f in fs: shutil.copy(f, OUT)
print('SOUNDS', len(S), 'modelled,', sum(map(len, real.values())), 'recorded files,', len(set(n.rsplit('_', 1)[0] for n in S)), 'kinds')
bad = [n for n, x in S.items() if not np.isfinite(x).all() or np.abs(x).max() < .1]; print('BAD', bad)
