#include <metal_stdlib>
using namespace metal;

// Everything the lighting needs is generated once at launch: a scattering sky with raymarched clouds, and a set of
// tiling normal / roughness / lightness maps with a second set for the colours a surface brings of its own. Nothing here runs during play.

// SURFACES-BEGIN: web/tools/surfaces.mjs copies everything from here to SURFACES-END into the browser version, so this part is written in what Metal and GLSL share:
// every number that is not a count has a decimal point, and nothing is passed by reference.
static float h21(float2 p) { float3 q = fract(float3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float wrap(float a, float n) { return a - n * floor(a / n); }
/// Value noise that repeats every `n` cells, so the maps tile.
static float pn(float2 p, float2 n) {
    float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float2 a = float2(wrap(i.x, n.x), wrap(i.y, n.y)), b = float2(wrap(i.x + 1.0, n.x), wrap(i.y + 1.0, n.y));
    return mix(mix(h21(a), h21(float2(b.x, a.y)), f.x), mix(h21(float2(a.x, b.y)), h21(b), f.x), f.y);
}
static float fb(float2 uv, float2 n, int oct) { float a = 0.5, s = 0.0, t = 0.0; for (int i = 0; i < oct; i++) { s += a * pn(uv * n, n); t += a; a *= 0.5; n *= 2.0; } return s / t; }
static float fb(float2 uv, float n, int oct) { return fb(uv, float2(n), oct); }
/// Distance to the nearest and second nearest cell point, and that cell's random value.
static float3 cells(float2 uv, float2 n) {
    float2 p = uv * n, i = floor(p); float3 r = float3(9.0, 9.0, 0.0);
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        float2 g = i + float2(float(x), float(y)), w = float2(wrap(g.x, n.x), wrap(g.y, n.y));
        float d = length(g + 0.15 + 0.7 * float2(h21(w), h21(w + 57.0)) - p);
        if (d < r.x) r = float3(d, r.x, h21(w + 19.0)); else if (d < r.y) r.y = d;
    }
    return r;
}
static float3 cells(float2 uv, float n) { return cells(uv, float2(n)); }
static float groove(float x, float w) { float d = abs(fract(x - 0.5) - 0.5); return 1.0 - smoothstep(w * 0.4, w, d); }
/// A thin wandering line where a band of noise crosses its middle: cracks and seams.
static float vein(float2 uv, float n, float w) { return 1.0 - smoothstep(0.0, w, abs(fb(uv, n, 5) - 0.5)); }

/// One point of a surface. h: height in metres. lum: how much lighter or darker than the object's own colour. r: roughness.
/// over: a colour of the surface's own laid over the object's (mortar, bare wood, rust, moss), already multiplied by its strength in a.
struct Surf { float h; float lum; float r; float4 over; };
static Surf surf(float h, float lum, float r, float4 over) { Surf s; s.h = h; s.lum = lum; s.r = r; s.over = over; return s; }
static float4 ov(float3 c, float a) { a = saturate(a); return float4(c * a, a); }
static float4 lay(float4 under, float4 top) { return under * (1.0 - top.a) + top; }
/// Metres that one repeat of each surface covers.
static float2 tileOf(int l) {
    if (l == 0) return float2(1.5); if (l == 1) return float2(1.6, 1.4545); if (l == 2) return float2(2.0, 1.4545); if (l == 3) return float2(2.0, 1.6); if (l == 4) return float2(2.0, 1.6); if (l == 5) return float2(2.5);
    if (l == 6) return float2(3.0); if (l == 7) return float2(1.6); if (l == 8) return float2(0.35); if (l == 9) return float2(2.6); if (l == 10) return float2(1.1); if (l == 11) return float2(2.2);
    if (l == 12) return float2(2.4); if (l == 13) return float2(2.5); if (l == 14) return float2(0.14); if (l == 15) return float2(0.4); if (l == 16) return float2(3.7); if (l == 17) return float2(2.4);
    if (l == 18) return float2(0.9, 1.8); if (l == 19) return float2(1.2); if (l == 20) return float2(2.4, 1.6); if (l == 21) return float2(0.06); return float2(0.048);
}

static Surf surfaceAt(int l, float2 uv) {
    float4 none = float4(0.0);
    if (l == 0) { // painted plaster: trowel sweeps, hairline cracks, damp patches
        float2 bent = uv + 0.05 * float2(fb(uv, 3.0, 2), fb(uv.yx, 3.0, 2));
        float a = fb(uv, 24.0, 5), b = fb(uv, 4.0, 3), sweep = fb(bent, float2(5.0, 22.0), 3), crack = vein(uv, 3.0, 0.010) * smoothstep(0.52, 0.72, fb(uv + 0.5, 2.0, 2)), damp = smoothstep(0.52, 0.82, fb(uv + 0.3, 3.0, 4));
        return surf(a * 0.0012 + sweep * 0.0016 - crack * 0.0022, (0.95 + 0.08 * b + 0.05 * (sweep - 0.5)) * (1.0 - 0.4 * crack), 0.70 + 0.28 * fb(uv, 9.0, 4) - 0.06 * damp, ov(float3(0.24, 0.21, 0.16), damp * 0.07));
    }
    if (l == 1) { // clapboard siding: each board has its own grain and tone, paint wears off the lower edge, nails and butt joints
        float v = uv.y * 8.0, f = fract(v), id = floor(v), off = h21(float2(id, 7.0)), g = fb(uv + float2(off, 0.0), float2(3.0, 160.0), 4), tone = h21(float2(id, 11.0));
        float joint = groove(uv.x + off, 0.0016), lip = smoothstep(0.88, 0.985, f), chip = smoothstep(0.76, 0.90, fb(uv + float2(off * 0.4, 0.0), float2(14.0, 6.0), 3)) * smoothstep(0.30, 0.0, f);
        float2 n0 = float2((fract((uv.x + off) * 4.0) - 0.5) * 0.4, (f - 0.16) * 0.1818); float nail = 1.0 - smoothstep(0.0018, 0.0032, length(n0));
        float blister = smoothstep(0.80, 0.92, fb(uv + 0.6, 26.0, 2)) * (1.0 - chip);
        return surf((1.0 - f) * 0.013 + g * 0.0012 - joint * 0.004 - chip * 0.0005 + blister * 0.0006 - nail * 0.0012, (0.94 + 0.12 * g) * (0.95 + 0.10 * tone) * (1.0 - 0.45 * lip) * (1.0 - 0.35 * joint),
                    0.48 + 0.26 * g + 0.30 * chip, lay(ov(float3(0.20, 0.17, 0.13) * (0.7 + 0.6 * g), chip * 0.6), ov(float3(0.07, 0.065, 0.065), nail * 0.5)));
    }
    if (l == 2) { // brick: no edge ruler-straight, corners knocked off, the odd over-fired or pale brick, sandy mortar set back
        float2 b = float2(uv.x * 8.0, uv.y * 16.0); float row = floor(b.y); b.x += 0.5 * fmod(row, 2.0);
        float2 id = float2(wrap(floor(b.x), 8.0), row), f = fract(b) - 0.5, d = (0.5 - abs(f)) * float2(0.25, 0.0909);
        float rnd = h21(id), odd = h21(id + 31.0), n = fb(uv, 48.0, 4), fine = fb(uv, 170.0, 2), wob = (fb(uv, 36.0, 2) - 0.5) * 0.005;
        float e = min(d.x, d.y) + wob - 0.0055, chip = smoothstep(0.70, 0.88, fb(uv + rnd, 28.0, 3)) * (1.0 - smoothstep(0.0, 0.022, e)), face = smoothstep(0.0, 0.004, e) * (1.0 - chip);
        float3 pc = cells(uv, 90.0); float pit = (1.0 - smoothstep(0.10, 0.30, pc.x)) * step(0.80, pc.z) * face, round_ = smoothstep(0.0, 0.012, e);
        float dark = step(0.88, odd), pale = step(odd, 0.10);
        float4 o = lay(lay(ov(float3(0.035, 0.025, 0.03), dark * face * 0.45), ov(float3(0.55, 0.42, 0.30), pale * face * 0.22)), ov(float3(0.30, 0.27, 0.23) * (0.8 + 0.4 * fine), (1.0 - face) * 0.94));
        return surf(face * (0.006 + 0.003 * round_ + 0.002 * rnd + n * 0.0026 - pit * 0.0022) + (1.0 - face) * fine * 0.0016, mix(1.0, (0.80 + 0.36 * rnd) * (0.88 + 0.24 * n) * (1.0 - 0.3 * pit), face), mix(0.94, 0.70 + 0.24 * n, face), o);
    }
    if (l == 3) { // planks: grain that bends round knots, gaps, cupped boards, nails at the butt joints, sun-silvered patches
        float v = uv.y * 8.0, id = floor(v), f = fract(v), off = h21(float2(id, 5.0)), tone = h21(float2(id, 9.0)); float2 q = float2(uv.x + off, uv.y);
        float3 k = cells(float2(uv.x + off * 0.37, uv.y), float2(5.0, 8.0)); float knot = (1.0 - smoothstep(0.04, 0.17, k.x)) * step(0.70, k.z), near = (1.0 - smoothstep(0.0, 0.5, k.x)) * step(0.70, k.z);
        float warp = fb(q, float2(2.0, 16.0), 3), g = fb(float2(q.x, q.y + near * 0.012), float2(3.0, 128.0), 4), ring = 0.5 + 0.5 * sin((f * 4.0 + warp * 3.0 + near * 2.5) * 6.2832);
        float gap = groove(v, 0.045), joint = groove(uv.x + off, 0.0013), x = fract(uv.x + off + 0.5) - 0.5;
        float2 n0 = float2((abs(x) - 0.012) * 2.0, (abs(f - 0.5) - 0.27) * 0.2); float nail = 1.0 - smoothstep(0.003, 0.0055, length(n0)), grey = smoothstep(0.45, 0.80, fb(uv + 0.2, 5.0, 3));
        float4 o = lay(lay(ov(float3(0.14, 0.135, 0.125), grey * 0.26), ov(float3(0.030, 0.018, 0.010), knot * 0.62)), ov(float3(0.035, 0.035, 0.04), nail * 0.85));
        return surf((1.0 - gap) * 0.010 + g * 0.0030 + ring * 0.0005 + abs(f - 0.5) * 0.0024 - knot * 0.0012 - joint * 0.005 - nail * 0.0016,
                    (0.74 + 0.44 * g) * (0.88 + 0.24 * tone) * (0.95 + 0.08 * ring) * (1.0 - 0.55 * gap) * (1.0 - 0.4 * joint), 0.56 + 0.36 * g + 0.10 * grey, o);
    }
    if (l == 4) { // shingles: tabs of differing tone, mineral grit, lifted corners, moss gathering under the course above
        float2 b = float2(uv.x * 6.0, uv.y * 8.0); float row = floor(b.y); b.x += 0.5 * fmod(row, 2.0) + 0.17 * h21(float2(row, 2.0));
        float f = fract(b.y), id = h21(float2(wrap(floor(b.x), 6.0), row + 3.0)), tone = h21(float2(wrap(floor(b.x), 6.0), row + 41.0)), n = fb(uv, 90.0, 3), grit = pn(uv * 300.0, float2(300.0));
        float gap = groove(b.x, 0.035) * smoothstep(0.95, 0.75, f), lift = smoothstep(0.30, 0.0, f) * smoothstep(0.30, 0.48, abs(fract(b.x) - 0.5)) * step(0.6, id), moss = smoothstep(0.58, 0.84, fb(uv + 0.2, 6.0, 4)) * smoothstep(0.35, 0.95, f);
        return surf((1.0 - f) * 0.016 + id * 0.004 + n * 0.0022 + grit * 0.0008 + lift * 0.004 - gap * 0.011, (0.82 + 0.22 * n + 0.12 * grit) * (0.84 + 0.30 * tone) * (1.0 - 0.45 * smoothstep(0.86, 1.0, f)) * (1.0 - 0.35 * gap),
                    0.84 + 0.14 * n, ov(float3(0.045, 0.085, 0.020), moss * 0.55));
    }
    if (l == 5) { // glazed tiles: pillowed faces each tilted a hair, sandy grout, the glaze pooled and crazed
        float2 b = uv * 4.0, id = floor(b), q = fract(b) - 0.5; float m = max(groove(b.x, 0.024), groove(b.y, 0.024)), n = fb(uv, 12.0, 3), fine = fb(uv, 150.0, 2);
        float2 t = float2(h21(id), h21(id + 9.0)) - 0.5; float pillow = (1.0 - pow(abs(q.x) * 2.0, 6.0)) * (1.0 - pow(abs(q.y) * 2.0, 6.0)), craze = vein(uv + h21(id + 3.0), 14.0, 0.02) * step(0.72, h21(id + 23.0));
        return surf((1.0 - m) * (0.004 + 0.0022 * pillow + dot(t, q) * 0.0026) + n * 0.0005 + m * fine * 0.0012, mix((0.93 + 0.10 * n + 0.08 * t.x) * (1.0 - 0.10 * craze), 1.0, m), mix(0.16 + 0.16 * n + 0.10 * craze, 0.90, m),
                    ov(float3(0.33, 0.30, 0.26) * (0.75 + 0.5 * fine), m * 0.90));
    }
    if (l == 6) { // concrete: board marks from the formwork, bug holes, tie holes, cracks, rain stains
        float n = fb(uv, 6.0, 5), f = fb(uv, 110.0, 3), board = fb(uv, float2(2.0, 60.0), 2), seam = groove(uv.y * 5.0, 0.012); float3 c = cells(uv, 42.0);
        float pit = (1.0 - smoothstep(0.06, 0.18, c.x)) * step(0.86, c.z); float2 tq = fract(uv * float2(2.0, 2.5)) - 0.5; float tie = 1.0 - smoothstep(0.004, 0.007, length(tq * float2(1.5, 1.2)));
        float crack = vein(uv, 2.0, 0.008) * smoothstep(0.5, 0.7, fb(uv + 0.7, 2.0, 2)), stain = smoothstep(0.5, 0.8, fb(uv + 0.4, float2(7.0, 2.0), 4));
        return surf(n * 0.0036 + f * 0.0011 + board * 0.0007 - seam * 0.0012 - pit * 0.0020 - tie * 0.0025 - crack * 0.004, (0.86 + 0.24 * n + 0.05 * (board - 0.5)) * (1.0 - 0.25 * pit) * (1.0 - 0.35 * tie) * (1.0 - 0.5 * crack) * (1.0 - 0.12 * seam),
                    0.68 + 0.26 * f, lay(ov(float3(0.10, 0.09, 0.075), stain * 0.22), ov(float3(0.75, 0.74, 0.70), smoothstep(0.66, 0.9, fb(uv + 0.15, 5.0, 4)) * 0.10)));
    }
    if (l == 7) { // corrugated sheet: lapped seams, a screw on every other crest, rust creeping from screws and cut edges
        float v = uv.x * 8.0, n = fb(uv, 14.0, 4), wave = sin(v * 6.2832), lap = groove(uv.y, 0.006);
        float2 s0 = float2((fract(v * 0.5) - 0.25) * 0.4, (fract(uv.y * 2.0) - 0.5) * 0.8); float screw = 1.0 - smoothstep(0.006, 0.010, length(s0)), halo = 1.0 - smoothstep(0.0, 0.07, length(s0 * float2(1.0, 0.45) + float2(0.0, 0.02)));
        float rust = saturate(max(halo * 0.8, smoothstep(0.90, 1.0, fract(uv.y)) * 0.9) * smoothstep(0.35, 0.65, fb(uv, 22.0, 3)) + smoothstep(0.70, 0.92, fb(uv + 0.25, float2(16.0, 3.0), 4)) * 0.7);
        float spangle = cells(uv, 60.0).z;
        return surf(0.011 * wave + n * 0.0004 + screw * 0.003 - lap * 0.002 + rust * fb(uv, 120.0, 2) * 0.0006, (0.90 + 0.10 * n + 0.07 * spangle) * (1.0 - 0.3 * lap), mix(0.26 + 0.24 * n + 0.12 * spangle, 0.92, rust),
                    lay(ov(float3(0.19, 0.065, 0.018) * (0.6 + 0.8 * fb(uv, 60.0, 2)), rust * 0.85), ov(float3(0.20, 0.20, 0.21), screw * 0.9)));
    }
    if (l == 8) { // woven cloth: over-and-under threads of uneven thickness, with slubs
        float2 t = uv * 96.0; float o = fmod(floor(t.x) + floor(t.y), 2.0); float2 q = abs(fract(t) - 0.5); float w = o < 0.5 ? (1.0 - q.y * 1.6) : (1.0 - q.x * 1.6), n = fb(uv, 5.0, 3), thick = pn(float2(floor(t.x), floor(t.y) * 0.31), float2(96.0, 29.76));
        float slub = smoothstep(0.80, 0.95, pn(uv * float2(6.0, 96.0), float2(6.0, 96.0)));
        return surf(w * (0.0006 + 0.0003 * thick) + n * 0.004 + slub * 0.0005, 0.82 + 0.18 * w + 0.05 * (thick - 0.5), 0.80 + 0.14 * n, none);
    }
    if (l == 9) { // mown grass: three directions of blades, dry and clover patches
        float s = 0.0, tone = 0.0; for (int k = 0; k < 3; k++) { float2 w = float2(fb(uv, 8.0 + float(k), 2), fb(uv.yx, 9.0 + float(k), 2)) * 0.05, p = uv + w, n = k == 0 ? float2(230.0, 46.0) : k == 1 ? float2(210.0, 40.0) : float2(150.0, 44.0);
            float b = pn((k == 0 ? p : k == 1 ? p.yx : float2(p.x + p.y, p.x - p.y)) * n, n); if (b > s) { s = b; tone = h21(float2(float(k), 4.0)); } }
        float c = fb(uv, 6.0, 4), dry = smoothstep(0.56, 0.80, fb(uv + 0.37, 4.0, 4)), clover = smoothstep(0.62, 0.80, fb(uv + 0.71, 5.0, 3)) * (1.0 - dry);
        return surf(s * 0.016 + c * 0.03, (0.36 + 0.86 * s) * (0.84 + 0.32 * c) * (0.96 + 0.08 * tone), 0.70 + 0.24 * (1.0 - s), lay(ov(float3(0.36, 0.30, 0.10) * (0.4 + 0.8 * s), dry * 0.30), ov(float3(0.03, 0.12, 0.03) * (0.5 + 0.7 * s), clover * 0.30)));
    }
    if (l == 10) { float n = fb(uv, 9.0, 4); float3 c = cells(uv, 14.0); return surf((1.0 - c.x) * 0.02 + n * 0.02, 0.74 + 0.40 * n * (1.2 - 0.5 * c.x), 0.52 + 0.30 * n, none); }      // the body of a tree's crown
    if (l == 11) { // sand: low wind ripples, grains, shell and stone fragments
        float w = fb(uv, 5.0, 4), r = 0.5 + 0.5 * sin((uv.y * 11.0 + w * 1.8) * 6.2832), g = pn(uv * 480.0, float2(480.0)), c = fb(uv, 16.0, 3); float3 k = cells(uv, 70.0);
        float bit = (1.0 - smoothstep(0.06, 0.16, k.x)) * step(0.86, k.z), shell = step(0.93, k.z);
        return surf(r * 0.0045 + c * 0.014 + g * 0.0016 + bit * 0.003, 0.88 + 0.12 * g + 0.08 * (c - 0.5) - 0.04 * (1.0 - r), 0.80 + 0.18 * g - 0.25 * bit * shell, ov(mix(float3(0.09, 0.08, 0.07), float3(0.80, 0.76, 0.68), shell), bit * 0.8));
    }
    if (l == 12) { // asphalt: two sizes of stone in dark binder, cracks, tar-filled repairs, oil
        float3 c = cells(uv, 110.0), d = cells(uv + 0.37, 62.0); float n = fb(uv, 7.0, 4), s = smoothstep(0.52, 0.18, c.x), e = smoothstep(0.45, 0.2, d.x) * step(0.6, d.z), crack = vein(uv, 4.0, 0.022);
        float tar = vein(uv + 0.43, 2.0, 0.035) * smoothstep(0.55, 0.7, fb(uv + 0.9, 2.0, 2)), oil = smoothstep(0.74, 0.92, fb(uv + 0.6, 4.0, 4));
        return surf(max(s * 0.0026, e * 0.0042) - crack * 0.005 + tar * 0.001, (0.72 + 0.42 * s * c.z + 0.5 * e * d.z) * (0.86 + 0.28 * n) * (1.0 - 0.45 * crack), mix(0.66 + 0.26 * (1.0 - s * 0.7), 0.30, max(tar * 0.8, oil * 0.6)),
                    lay(ov(float3(0.012, 0.012, 0.014), max(tar * 0.9, oil * 0.45)), ov(float3(0.40, 0.38, 0.34), e * step(0.9, d.z) * 0.5)));
    }
    if (l == 13) { // packed earth: pebbles, dried cracks, darker damp hollows
        float3 c = cells(uv, 40.0); float n = fb(uv, 10.0, 5), p = smoothstep(0.5, 0.15, c.x) * step(0.55, c.z), crack = vein(uv, 6.0, 0.018) * smoothstep(0.5, 0.7, fb(uv + 0.2, 3.0, 2));
        return surf(n * 0.010 + p * 0.005 - crack * 0.004, (0.84 + 0.28 * n) * (1.0 - 0.4 * crack), 0.78 + 0.18 * n, ov(float3(0.30, 0.28, 0.25) * (0.5 + c.z), p * 0.55));
    }
    if (l == 14) { float g = pn(uv * 170.0, float2(170.0)), s = fb(uv, float2(3.0, 90.0), 3), fl = fb(uv, float2(2.0, 14.0), 3); return surf(g * 0.000035 + fl * 0.00002, 0.985 + 0.03 * g, 0.86 + 0.16 * fb(uv, 7.0, 4) + 0.06 * smoothstep(0.72, 0.8, s) + 0.05 * (fl - 0.5), none); }      // moulded plastic: fine sparked texture and faint flow lines
    if (l == 15) { float s = pn(uv * float2(6.0, 420.0), float2(6.0, 420.0)), n = fb(uv, 6.0, 4), t = pn(uv * float2(3.0, 140.0), float2(3.0, 140.0)); return surf(s * 0.00004 + t * 0.00003, 0.94 + 0.08 * s + 0.04 * (t - 0.5), 0.70 + 0.34 * n + 0.18 * s, none); }      // brushed metal
    if (l == 16) { // wear, laid over every other surface. h: scuffs cut into it, lum: grime (stored halved), r: smears, 0.5 meaning none
        float a = pn(uv * float2(5.0, 96.0), float2(5.0, 96.0)), b = pn(uv.yx * float2(4.0, 84.0), float2(4.0, 84.0)), d = pn(float2(uv.x + uv.y, uv.x - uv.y) * float2(3.0, 70.0), float2(3.0, 70.0)), s = min(smoothstep(0.80, 0.90, a) + smoothstep(0.82, 0.90, b) + smoothstep(0.82, 0.90, d), 1.0);
        float3 c = cells(uv, 23.0); float g = max(smoothstep(0.52, 0.74, fb(uv + 0.31, 4.0, 5)) * (0.6 + 0.4 * fb(uv, 30.0, 2)), (1.0 - smoothstep(0.05, 0.16, c.x)) * step(0.7, c.z) * 0.8);
        return surf(-s * 0.0006, g * 2.0, fb(uv, 3.0, 4) * 0.6 + fb(uv, float2(2.0, 11.0), 3) * 0.4, none);
    }
    if (l == 17) { // paving: stone setts in running bond, each its own shade and tilt, sand and the odd weed in the joints
        float2 b = float2(uv.x * 6.0, uv.y * 12.0); float row = floor(b.y); b.x += 0.5 * fmod(row, 2.0);
        float2 id = float2(wrap(floor(b.x), 6.0), row), f = fract(b) - 0.5, d = (0.5 - abs(f)) * float2(0.4, 0.2);
        float rnd = h21(id), hue = h21(id + 13.0), n = fb(uv, 40.0, 4), fine = fb(uv, 180.0, 2), wob = (fb(uv, 30.0, 2) - 0.5) * 0.006, e = min(d.x, d.y) + wob - 0.006;
        float face = smoothstep(0.0, 0.006, e), round_ = smoothstep(0.0, 0.03, e), chip = smoothstep(0.74, 0.9, fb(uv + rnd, 22.0, 3)) * (1.0 - smoothstep(0.0, 0.035, e)); face *= 1.0 - chip;
        float2 t = float2(h21(id + 5.0), h21(id + 7.0)) - 0.5; float weed = (1.0 - face) * smoothstep(0.62, 0.8, fb(uv + 0.5, 9.0, 3));
        float4 o = lay(lay(ov(float3(0.30, 0.20, 0.12), face * 0.14 * step(0.6, hue)), ov(float3(0.16, 0.19, 0.24), face * 0.14 * step(hue, 0.3))), lay(ov(float3(0.20, 0.17, 0.13) * (0.7 + 0.6 * fine), (1.0 - face) * 0.9), ov(float3(0.05, 0.11, 0.03), weed * 0.7)));
        return surf(face * (0.006 + 0.004 * round_ + dot(t, f) * 0.004 + n * 0.0022) + (1.0 - face) * fine * 0.002 + weed * 0.003, mix(1.0, (0.78 + 0.36 * rnd) * (0.90 + 0.20 * n), face), mix(0.95, 0.62 + 0.26 * n, face), o);
    }
    if (l == 18) { // bark: tall plates split by deep furrows, lichen on the weather side
        float2 w = uv + float2(0.06 * fb(uv, float2(2.0, 6.0), 3), 0.0); float3 c = cells(w, float2(9.0, 3.0)); float edge = c.y - c.x, plate = smoothstep(0.02, 0.22, edge), n = fb(uv, float2(30.0, 8.0), 4), fine = fb(uv, float2(120.0, 40.0), 2);
        float lichen = smoothstep(0.66, 0.84, fb(uv + 0.3, 7.0, 4)) * plate;
        return surf(plate * (0.012 + 0.008 * c.z) + n * 0.004 + fine * 0.0012, (0.48 + 0.60 * plate) * (0.82 + 0.34 * n) * (0.9 + 0.2 * c.z), 0.84 + 0.12 * n, ov(float3(0.30, 0.36, 0.24), lichen * 0.45));
    }
    if (l == 19) { // a gravelled flat roof: stones of mixed grey bedded in felt
        float3 a = cells(uv, 46.0), b = cells(uv + 0.41, 78.0); float sa = smoothstep(0.50, 0.20, a.x), sb = smoothstep(0.5, 0.25, b.x) * (1.0 - sa), n = fb(uv, 5.0, 4);
        float st = max(sa, sb), tone = mix(b.z, a.z, sa), bare = smoothstep(0.66, 0.84, fb(uv + 0.6, 3.0, 4)); st *= 1.0 - bare * 0.85;
        return surf(sa * 0.007 + sb * 0.004 + n * 0.003, mix(0.50, 0.70 + 0.55 * tone, st) * (0.88 + 0.24 * n), mix(0.88, 0.62, st), lay(ov(float3(0.025, 0.025, 0.03), bare * (1.0 - st) * 0.6), ov(float3(0.46, 0.40, 0.33), st * step(0.82, tone) * 0.4)));
    }
    if (l == 20) { // dressed stone: courses of blocks of uneven length, faces left rough from the chisel, deep joints
        float row = floor(uv.y * 5.0), fy = fract(uv.y * 5.0), cols = 3.0 + floor(h21(float2(row, 1.0)) * 2.0), bx = uv.x * cols + h21(float2(row, 2.0)), fx = fract(bx);
        float2 id = float2(wrap(floor(bx), cols), row), d = float2((0.5 - abs(fx - 0.5)) * 2.4 / cols, (0.5 - abs(fy - 0.5)) * 0.32);
        float rnd = h21(id + 3.0), hue = h21(id + 17.0), n = fb(uv, 22.0, 5), chisel = fb(uv + rnd, float2(60.0, 14.0), 3), wob = (fb(uv, 26.0, 3) - 0.5) * 0.010, e = min(d.x, d.y) + wob - 0.008;
        float face = smoothstep(0.0, 0.008, e), round_ = smoothstep(0.0, 0.05, e), lichen = smoothstep(0.68, 0.86, fb(uv + 0.8, 6.0, 4)) * face;
        float4 o = lay(lay(ov(float3(0.34, 0.26, 0.16), face * 0.16 * step(0.62, hue)), ov(float3(0.20, 0.22, 0.25), face * 0.16 * step(hue, 0.28))), lay(ov(float3(0.16, 0.14, 0.12), (1.0 - face) * 0.9), ov(float3(0.38, 0.40, 0.22), lichen * 0.35)));
        return surf(face * (0.010 + 0.012 * round_ + 0.006 * rnd + n * 0.008 + chisel * 0.003), mix(1.0, (0.80 + 0.32 * rnd) * (0.84 + 0.30 * n), face), mix(0.96, 0.74 + 0.20 * n, face), o);
    }
    if (l == 21) { // grip: rows of small pyramids pressed into rubber
        float2 t = uv * 16.0, q = abs(fract(t + float2(0.5 * fmod(floor(t.y), 2.0), 0.0)) - 0.5); float p = saturate(1.0 - 2.2 * max(q.x, q.y));
        return surf(p * 0.0007, 0.90 + 0.14 * p, 0.86 - 0.14 * p, none);
    }
    // ribs: rounded ridges running across the first direction
    float f = abs(fract(uv.x * 8.0) - 0.5) * 2.0, rib = sqrt(saturate(1.0 - f * f * 1.6));
    return surf(rib * 0.0012, 0.84 + 0.18 * rib, 0.80 + 0.10 * (1.0 - rib), none);
}
/// The lowest and highest point of each surface, in metres. Display shaders use the difference as how deep the surface goes (`Forge.arguments` on iOS, copied out by surfaces.mjs for the page).
static float2 rangeOf(int l) {
    if (l == 0) return float2(-0.001, 0.0025); if (l == 1) return float2(0.0, 0.0143); if (l == 2) return float2(0.0, 0.0133); if (l == 3) return float2(0.002, 0.0142); if (l == 4) return float2(-0.004, 0.0245); if (l == 5) return float2(0.0, 0.007);
    if (l == 6) return float2(-0.001, 0.0045); if (l == 7) return float2(-0.013, 0.0116); if (l == 8) return float2(0.001, 0.0046); if (l == 9) return float2(0.010, 0.040); if (l == 10) return float2(0.010, 0.035); if (l == 11) return float2(0.003, 0.018);
    if (l == 12) return float2(-0.005, 0.005); if (l == 13) return float2(0.0, 0.0135); if (l == 14) return float2(0.0, 0.00005); if (l == 15) return float2(0.0, 0.00007); if (l == 16) return float2(-0.0006, 0.0); if (l == 17) return float2(0.0, 0.0127);
    if (l == 18) return float2(0.0, 0.0233); if (l == 19) return float2(0.0, 0.0096); if (l == 20) return float2(0.0, 0.036); if (l == 21) return float2(0.0, 0.0007); return float2(0.0, 0.0012);
}
/// The rest of what a physically based surface needs. x: height, 0 to 1 over its range. y: how much of the sky a point sees past its neighbours. z: how much of it is bare metal. w: how much of it lies under a clear glaze.
static float4 traitsAt(int l, float2 uv) {
    Surf c = surfaceAt(l, uv); float2 range = rangeOf(l), size = tileOf(l); float deep = range.y - range.x, open = 0.0;
    for (int k = 0; k < 8; k++) {
        float a = (float(k) + 0.5) * 0.7854, rise = 0.0; float2 d = float2(cos(a), sin(a));
        for (int j = 0; j < 2; j++) { float r = deep * (j == 0 ? 0.6 : 2.0) + 0.0005 * size.x; rise = max(rise, (surfaceAt(l, fract(uv + d * r / size + 1.0)).h - c.h) / r); }
        open += 1.0 - rise / sqrt(1.0 + rise * rise);
    }
    float rust = saturate((c.over.r - c.over.b * 2.0) * 14.0), metal = l == 15 ? 1.0 : l == 7 ? 1.0 - rust : 0.0;
    float glaze = l == 5 ? 1.0 - saturate(c.over.a * 1.15) : l == 12 ? smoothstep(0.55, 0.38, c.r) * 0.8 : 0.0;
    return float4(saturate((c.h - range.x) / deep), open / 8.0, metal, glaze);
}
// SURFACES-END

/// rg: normal, b: roughness, a: lightness at half scale. One surface at a time, so no single piece of work holds the GPU for long.
kernel void forgeMaterials(texture2d_array<float, access::write> out [[texture(0)]], constant int &layer [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    int l = layer; float2 sz = float2(out.get_width(), out.get_height()), e = 1.0 / sz, uv = (float2(id.xy) + 0.5) * e;
    Surf c = surfaceAt(l, uv);
    float dx = surfaceAt(l, fract(uv + float2(e.x, 0))).h - surfaceAt(l, fract(uv - float2(e.x, 0) + 1.0)).h, dy = surfaceAt(l, fract(uv + float2(0, e.y))).h - surfaceAt(l, fract(uv - float2(0, e.y) + 1.0)).h;
    float2 g = float2(dx, dy) / (2.0 * e * tileOf(l)); float3 n = normalize(float3(-clamp(g, -1.6, 1.6), 1.0));
    out.write(float4(n.xy * 0.5 + 0.5, saturate(c.r), saturate(c.lum * 0.5)), id.xy, uint(l));
}
/// The surface's own colours, at half the size: rgb is the colour times its strength, stored as a square root to keep the darks; a is the strength.
kernel void forgeHues(texture2d_array<float, access::write> out [[texture(0)]], constant int &layer [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    int l = layer; float2 e = 1.0 / float2(out.get_width(), out.get_height()); float4 s = float4(0.0);
    for (int k = 0; k < 4; k++) s += surfaceAt(l, (float2(id.xy) + 0.25 + 0.5 * float2(k & 1, k >> 1)) * e).over;
    s *= 0.25; out.write(float4(sqrt(s.rgb), s.a), id.xy, uint(l));
}

/// Height, occlusion, bare metal and glaze, at half the size.
kernel void forgeTraits(texture2d_array<float, access::write> out [[texture(0)]], constant int &layer [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    out.write(traitsAt(layer, (float2(id.xy) + 0.5) / float2(out.get_width(), out.get_height())), id.xy, uint(layer));
}

// MARK: Sky

static float h31(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }

kernel void forgeNoise(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) {
    float n = out.get_width(); float3 uv = (float3(id) + 0.5) / n; float s = 0, a = 0.5, c = 8;
    for (int o = 0; o < 3; o++) {
        float3 p = uv * c, i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f); float v = 0;
        for (int k = 0; k < 8; k++) { float3 g = float3(k & 1, (k >> 1) & 1, k >> 2), w = i + g; w -= c * floor(w / c); float3 t = mix(1.0 - f, f, g); v += h31(w + float(o) * 17.0) * t.x * t.y * t.z; }
        s += a * v; a *= 0.5; c *= 2;
    }
    out.write(float4(s / 0.875), id);
}

struct SkyU { float4 sun; float4 band; };       // sun direction; first row, row count, total rows

static float2 shell(float3 o, float3 d, float r) { float b = dot(o, d), c = dot(o, o) - r * r, h = b * b - c; if (h < 0) return float2(-1); h = sqrt(h); return float2(-b - h, -b + h); }
/// Single scattering through a Rayleigh and Mie atmosphere.
static float3 scatter(float3 d, float3 sun) {
    const float R = 6371e3, T = 6471e3; const float3 bR = float3(5.8e-6, 13.5e-6, 33.1e-6); const float bM = 6e-6;
    float3 o = float3(0, R + 60, 0); float end = shell(o, d, T).y, st = end / 20.0; float3 sr = 0, sm = 0; float oR = 0, oM = 0;
    for (int i = 0; i < 20; i++) {
        float3 p = o + d * (float(i) + 0.5) * st; float h = max(0.0, length(p) - R), hr = exp(-h / 8000.0) * st, hm = exp(-h / 1200.0) * st; oR += hr; oM += hm;
        float ls = shell(p, sun, T).y / 6.0, lR = 0, lM = 0;
        for (int j = 0; j < 6; j++) { float lh = max(0.0, length(p + sun * (float(j) + 0.5) * ls) - R); lR += exp(-lh / 8000.0) * ls; lM += exp(-lh / 1200.0) * ls; }
        float3 a = exp(-(bR * (oR + lR) + bM * 1.1 * (oM + lM))); sr += a * hr; sm += a * hm;
    }
    float mu = dot(d, sun), g = 0.76, pr = 0.0597 * (1.0 + mu * mu), pm = 0.1194 * ((1.0 - g * g) * (1.0 + mu * mu)) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * mu, 1.5));
    // Light scattered more than once fills the long paths near the horizon with pale haze
    float3 many = (1.0 - exp(-bR * oR * 1.6)) * float3(0.62, 0.78, 0.98) * (0.55 + 0.45 * saturate(sun.y * 1.5));
    return 11.0 * (sr * bR * pr + sm * bM * pm) + many * 0.95;
}
static float cloud(float3 p, texture3d<float> n, sampler s, bool fine) {
    float h = saturate((p.y - 1400.0) / 1100.0); if (h <= 0.0 || h >= 1.0) return 0.0;
    float cover = n.sample(s, float3(p.xz * 0.000055 + 0.13, 0.21)).x * 0.72 + n.sample(s, float3(p.xz * 0.00017 + 0.4, 0.67)).x * 0.28;
    float d = smoothstep(0.50, 0.68, cover) * smoothstep(0.0, 0.08, h) * smoothstep(1.0, 0.25, h); if (d <= 0.01) return 0.0;
    d -= (1.0 - n.sample(s, p * 0.00042).x) * 0.55; if (fine) d -= (1.0 - n.sample(s, p * 0.0017).x) * 0.24;
    return saturate(d * 2.4);
}
kernel void forgeSky(texture2d<float, access::write> out [[texture(0)]], texture3d<float> noise [[texture(1)]], constant SkyU &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    constexpr sampler s(filter::linear, address::repeat);
    uint2 q = uint2(id.x, id.y + uint(u.band.x)); float az = (float(q.x) + 0.5) / float(out.get_width()) * 6.28318, el = (0.5 - (float(q.y) + 0.5) / u.band.z) * 3.14159;
    float3 d = float3(cos(el) * sin(az), sin(el), -cos(el) * cos(az)), sun = u.sun.xyz, v = normalize(float3(d.x, max(d.y, 0.004), d.z));
    float3 c = scatter(v, sun); float mu = dot(d, sun);
    if (d.y > 0.02) {
        float t0 = 1400.0 / d.y, t1 = 2500.0 / d.y, st = (t1 - t0) / 30.0, T = 1.0; float3 L = 0; float j = h21(float2(q)); float3 amb = float3(0.62, 0.80, 1.05);
        float ph = 0.55 + 0.45 * pow(saturate(mu * 0.5 + 0.5), 6.0) + 1.6 * pow(saturate(mu), 24.0);
        for (int i = 0; i < 30 && T > 0.02; i++) {
            float3 p = d * (t0 + (float(i) + j) * st); float k = cloud(p, noise, s, true); if (k <= 0) continue;
            float od = 0; for (int m = 1; m <= 4; m++) od += cloud(p + sun * float(m) * 85.0, noise, s, false) * 85.0;
            float lit = exp(-od * 0.010) * 0.75 + exp(-od * 0.0025) * 0.25, h = saturate((p.y - 1400.0) / 1100.0), a = 1.0 - exp(-k * min(st, 260.0) * 0.012);
            L += T * a * (float3(2.7, 2.55, 2.32) * lit * ph + amb * (0.42 + 0.5 * h)); T *= 1.0 - a;
        }
        float far = exp(-t0 * 0.000045); L = L * far; c = c * mix(1.0, T, far) + L;
    }
    c += float3(1.0, 0.92, 0.78) * (90.0 * smoothstep(0.99988, 0.99995, mu) + 0.9 * pow(saturate(mu), 900.0));
    if (d.y < 0) c = mix(c, float3(0.30, 0.40, 0.42), smoothstep(0.0, 0.25, -d.y));
    out.write(float4(c, 1), q);
}

/// The light every object receives: the sky without the sun disc (the sun is a real light) and with ground bounce below.
kernel void forgeCube(texture2d_array<float, access::write> out [[texture(0)]], texture2d<float> sky [[texture(1)]], uint3 id [[thread_position_in_grid]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);
    float2 p = (float2(id.xy) + 0.5) / float(out.get_width()) * 2.0 - 1.0; float3 d;
    switch (id.z) { case 0: d = float3(1, -p.y, -p.x); break; case 1: d = float3(-1, -p.y, p.x); break; case 2: d = float3(p.x, 1, p.y); break; case 3: d = float3(p.x, -1, -p.y); break; case 4: d = float3(p.x, -p.y, 1); break; default: d = float3(-p.x, -p.y, -1); }
    d = normalize(d); float2 uv = float2(fract(atan2(d.x, -d.z) / 6.28318), 0.5 - asin(clamp(d.y, -1.0, 1.0)) / 3.14159);
    float3 c = min(sky.sample(s, uv, level(2)).rgb, float3(6.0));
    c = mix(c, float3(0.50, 0.49, 0.38), smoothstep(-0.02, -0.22, d.y));
    out.write(float4(c, 1), id.xy, id.z);
}
