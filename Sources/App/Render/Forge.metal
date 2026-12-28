#include <metal_stdlib>
using namespace metal;

// Everything the lighting needs is generated once at launch: a scattering sky with raymarched clouds, and a set of
// tiling normal / roughness / albedo maps. Nothing here runs during play.

static float h21(float2 p) { float3 q = fract(float3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float h31(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static float wrap(float a, float n) { return a - n * floor(a / n); }
/// Value noise that repeats every `n` cells, so the maps tile.
static float pn(float2 p, float2 n) {
    float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float2 a = float2(wrap(i.x, n.x), wrap(i.y, n.y)), b = float2(wrap(i.x + 1, n.x), wrap(i.y + 1, n.y));
    return mix(mix(h21(a), h21(float2(b.x, a.y)), f.x), mix(h21(float2(a.x, b.y)), h21(b), f.x), f.y);
}
static float fb(float2 uv, float2 n, int oct) { float a = 0.5, s = 0, t = 0; for (int i = 0; i < oct; i++) { s += a * pn(uv * n + float(i) * 0.0, n); t += a; a *= 0.5; n *= 2.0; } return s / t; }
/// Distance to the nearest and second nearest cell point, and that cell's random value.
static float3 cells(float2 uv, float2 n) {
    float2 p = uv * n, i = floor(p); float3 r = float3(9, 9, 0);
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        float2 g = i + float2(x, y), w = float2(wrap(g.x, n.x), wrap(g.y, n.y));
        float d = length(g + 0.15 + 0.7 * float2(h21(w), h21(w + 57.0)) - p);
        if (d < r.x) r = float3(d, r.x, h21(w + 19.0)); else if (d < r.y) r.y = d;
    }
    return r;
}
static float groove(float x, float w) { float d = abs(fract(x - 0.5) - 0.5); return 1.0 - smoothstep(w * 0.4, w, d); }

/// x: height in metres, y: albedo multiplier, z: roughness.
static float3 surfaceAt(int layer, float2 uv) {
    switch (layer) {
    case 0: { float a = fb(uv, 24, 4), b = fb(uv, 4, 3); return float3(a * 0.0011, 0.96 + 0.08 * b, 0.70 + 0.32 * fb(uv, 9, 4)); }        // painted plaster
    case 1: { float v = uv.y * 8.0, f = fract(v), id = floor(v), g = fb(uv + float2(id * 0.37, 0), float2(3, 150), 3); return float3((1.0 - f) * 0.013 + g * 0.0013, (0.93 + 0.13 * g) * (1.0 - 0.45 * smoothstep(0.90, 1.0, f)), 0.52 + 0.30 * g); }
    case 2: { float2 b = float2(uv.x * 8.0, uv.y * 16.0); b.x += 0.5 * fmod(floor(b.y), 2.0); float m = max(groove(b.x, 0.045), groove(b.y, 0.10)), n = fb(uv, 48, 4), id = h21(float2(wrap(floor(b.x), 8), floor(b.y)));
        return float3((1.0 - m) * (0.007 + 0.003 * id) + n * 0.0032, (0.86 + 0.28 * n) * (1.0 - 0.25 * m), 0.74 + 0.22 * n); }
    case 3: { float v = uv.y * 8.0, id = floor(v), g = fb(uv + float2(h21(float2(id, 5)), 0), float2(3, 128), 4), k = fb(uv, float2(4, 24), 3), gap = groove(v, 0.05), nail = 1.0 - smoothstep(0.004, 0.008, length(float2(fract(uv.x * 2.0) - 0.06, (fract(v) - 0.5) * 0.2) * float2(1, 1)));
        return float3((1.0 - gap) * 0.010 + g * 0.0030 - nail * 0.002, (0.74 + 0.44 * g) * (0.90 + 0.2 * k) * (1.0 - 0.5 * gap) * (1.0 - 0.4 * nail), 0.56 + 0.36 * g); }
    case 4: { float2 b = float2(uv.x * 6.0, uv.y * 8.0); b.x += 0.5 * fmod(floor(b.y), 2.0); float f = fract(b.y), id = h21(float2(wrap(floor(b.x), 6), floor(b.y) + 3)), n = fb(uv, 90, 3);
        return float3((1.0 - f) * 0.016 + id * 0.005 + n * 0.0025 - groove(b.x, 0.045) * 0.010, (0.82 + 0.34 * n) * (1.0 - 0.4 * smoothstep(0.88, 1.0, f)), 0.82 + 0.14 * n); }
    case 5: { float2 b = uv * 4.0; float m = max(groove(b.x, 0.022), groove(b.y, 0.022)), n = fb(uv, 12, 3); float2 t = float2(h21(floor(b)), h21(floor(b) + 9)) - 0.5, q = fract(b) - 0.5;
        return float3((1.0 - m) * 0.005 + dot(t, q) * 0.0025 + n * 0.0006, (0.95 + 0.09 * n) * (1.0 - 0.3 * m), mix(0.20 + 0.16 * n, 0.85, m)); }
    case 6: { float n = fb(uv, 6, 5), f = fb(uv, 110, 2); float3 c = cells(uv, 42); float pit = (1.0 - smoothstep(0.10, 0.22, c.x)) * step(0.78, c.z); return float3(n * 0.004 + f * 0.0010 - pit * 0.0030, (0.86 + 0.26 * n) * (1.0 - 0.35 * pit), 0.70 + 0.26 * f); }
    case 7: { float v = uv.x * 8.0, n = fb(uv, 14, 4); return float3(0.011 * sin(v * 6.2832) + n * 0.0004, 0.92 + 0.14 * n, 0.30 + 0.30 * n); }
    case 8: { float2 t = uv * 96.0; float o = fmod(floor(t.x) + floor(t.y), 2.0); float2 q = abs(fract(t) - 0.5); float w = o < 0.5 ? (1.0 - q.y * 1.6) : (1.0 - q.x * 1.6), n = fb(uv, 5, 3); return float3(w * 0.0006 + n * 0.004, 0.84 + 0.18 * w, 0.82 + 0.12 * n); }
    case 9: { float s = 0, tone = 0; for (int k = 0; k < 3; k++) { float a = float(k) * 1.05; float2 w = float2(fb(uv, 8 + k, 2), fb(uv.yx, 9 + k, 2)) * 0.05; float2 q = uv + w; float b = pn((k == 0 ? q : k == 1 ? q.yx : float2(q.x + q.y, q.x - q.y)) * (k == 0 ? float2(230, 46) : k == 1 ? float2(210, 40) : float2(150, 44)) + a * 0.0, k == 0 ? float2(230, 46) : k == 1 ? float2(210, 40) : float2(150, 44)); if (b > s) { s = b; tone = h21(float2(k, 4)); } }
        float c = fb(uv, 6, 4); return float3(s * 0.016 + c * 0.03, (0.36 + 0.86 * s) * (0.84 + 0.32 * c) * (0.96 + 0.08 * tone), 0.70 + 0.24 * (1.0 - s)); }
    case 10: { float n = fb(uv, 9, 4); float3 c = cells(uv, 14); return float3((1.0 - c.x) * 0.02 + n * 0.02, 0.74 + 0.40 * n * (1.2 - 0.5 * c.x), 0.52 + 0.30 * n); }
    case 11: { float w = fb(uv, 5, 4), r = 0.5 + 0.5 * sin((uv.y * 11.0 + w * 1.5) * 6.2832), g = pn(uv * 480.0, 480), c = fb(uv, 16, 3); return float3(r * 0.0075 + c * 0.018 + g * 0.0016, 0.86 + 0.14 * g + 0.08 * (c - 0.5) - 0.05 * (1.0 - r), 0.80 + 0.18 * g); }
    case 12: { float3 c = cells(uv, 110), d = cells(uv + 0.37, 62); float n = fb(uv, 7, 4), s = smoothstep(0.52, 0.18, c.x), l = smoothstep(0.45, 0.2, d.x) * step(0.6, d.z), crack = 1.0 - smoothstep(0.0, 0.03, abs(fb(uv, 4, 5) - 0.5));
        return float3(max(s * 0.0026, l * 0.0042) - crack * 0.005, (0.72 + 0.42 * s * c.z + 0.5 * l * d.z) * (0.86 + 0.28 * n) * (1.0 - 0.45 * crack), 0.66 + 0.26 * (1.0 - s * 0.7)); }
    case 13: { float3 c = cells(uv, 40); float n = fb(uv, 10, 5), p = smoothstep(0.5, 0.15, c.x) * step(0.55, c.z); return float3(n * 0.010 + p * 0.004, 0.84 + 0.28 * n + 0.10 * p * (c.z - 0.6), 0.78 + 0.18 * n); }
    case 14: { float g = pn(uv * 170.0, 170), s = fb(uv, float2(3, 90), 3); return float3(g * 0.000035, 0.985 + 0.03 * g, 0.88 + 0.16 * fb(uv, 7, 4) + 0.06 * smoothstep(0.72, 0.8, s)); }                   // moulded plastic
    case 15: { float s = pn(uv * float2(6, 420), float2(6, 420)), n = fb(uv, 6, 4); return float3(s * 0.00004, 0.95 + 0.08 * s, 0.72 + 0.34 * n + 0.18 * s); }                                                                                    // brushed metal
    default: { // wear, laid over every other surface. x: scuffs cut into it, y: grime (stored halved), z: smears, 0.5 meaning none
        float a = pn(uv * float2(5, 96), float2(5, 96)), b = pn(uv.yx * float2(4, 84), float2(4, 84)), d = pn(float2(uv.x + uv.y, uv.x - uv.y) * float2(3, 70), float2(3, 70)), s = min(smoothstep(0.80, 0.90, a) + smoothstep(0.82, 0.90, b) + smoothstep(0.82, 0.90, d), 1.0);
        float3 c = cells(uv, 23); float g = max(smoothstep(0.52, 0.74, fb(uv + 0.31, 4, 5)) * (0.6 + 0.4 * fb(uv, 30, 2)), (1.0 - smoothstep(0.05, 0.16, c.x)) * step(0.7, c.z) * 0.8);
        return float3(-s * 0.0006, g * 2.0, fb(uv, 3, 4) * 0.6 + fb(uv, float2(2, 11), 3) * 0.4); }
    }
}
constant float2 tileSize[17] = { float2(1.5), float2(1.6, 1.4545), float2(2, 1.4545), float2(2, 1.6), float2(2, 1.6), float2(2.5), float2(3), float2(1.6), float2(0.35), float2(2.6), float2(1.1), float2(2.2), float2(2.4), float2(2.5), float2(0.14), float2(0.4), float2(3.7) };

/// rg: normal, b: roughness, a: albedo multiplier at half scale.
kernel void forgeMaterials(texture2d_array<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) {
    int l = int(id.z); float2 sz = float2(out.get_width(), out.get_height()), e = 1.0 / sz, uv = (float2(id.xy) + 0.5) * e;
    float3 c = surfaceAt(l, uv);
    float dx = surfaceAt(l, fract(uv + float2(e.x, 0))).x - surfaceAt(l, fract(uv - float2(e.x, 0) + 1.0)).x, dy = surfaceAt(l, fract(uv + float2(0, e.y))).x - surfaceAt(l, fract(uv - float2(0, e.y) + 1.0)).x;
    float2 g = float2(dx, dy) / (2.0 * e * tileSize[l]); float3 n = normalize(float3(-clamp(g, -1.6, 1.6), 1.0));
    out.write(float4(n.xy * 0.5 + 0.5, saturate(c.z), saturate(c.y * 0.5)), id.xy, id.z);
}

// MARK: Sky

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
