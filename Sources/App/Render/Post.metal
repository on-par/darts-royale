#include <metal_stdlib>
using namespace metal;

// Frame order: SceneKit draws HDR colour + depth, and now and then depth as the sun sees it -> shade (occlusion, contact shadows) -> mist (sunlight in the air)
// -> compose (sky, sea reflections, atmosphere, light rays, velocity) -> temporal resolve and upscale -> motion blur -> bloom -> tone map.

struct FrameU {
    float4x4 viewToWorld, prevViewProj, worldToView;
    float4 proj;        // P00, P11, jitter x, jitter y (in clip units)
    float4 clip;        // near, far, time, frame index
    float4 size;        // render width, height, output width, height
    float4 cam;         // position, exposure
    float4 sun;         // direction to the sun in view space, blur strength
    float4 sunW;        // direction to the sun in world space, reset flag
    uint4 opt;          // quality, moving volume count, has sea, which water has a mirror image this frame (1 the sea, 2 the pond)
    float4x4 toSun;     // world to the sun's depth image: x and y across it, z its depth
    float4 mist;        // where mist pools: x, height of the ground, z, reach
    float4 fog;         // strength of the light rays (0 is off), steps, how far the sun's depth image reaches, how strongly distance drains colour and contrast
    float4 focus;       // depth of field: distance in metres (0 is off), largest disc in pixels, aperture in pixels, samples
    float4 pond;        // the pond that can be a mirror: x, height of its surface (or of the sea when that is the mirror), z, half its width
};
struct Volume { float4x4 toLocal, toPrev; float4 ext; };       // world to local box; world now to world last frame

constexpr sampler lin(filter::linear, address::clamp_to_edge);
constexpr sampler skyS(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);

static float dist(float d, constant FrameU &u) { float n = u.clip.x, f = u.clip.y; return n * f / (d * (f - n) + n); }     // reverse depth to metres
static float3 viewAt(float2 px, float z, constant FrameU &u) { float2 n = float2(px.x / u.size.x * 2 - 1, 1 - px.y / u.size.y * 2) - u.proj.zw; return float3(n * z / u.proj.xy, -z); }
static float2 toPx(float3 v, constant FrameU &u) { float2 n = v.xy * u.proj.xy / -v.z + u.proj.zw; return float2(n.x * 0.5 + 0.5, 0.5 - n.y * 0.5) * u.size.xy; }
static float ign(float2 p, float f) { p += 5.588238 * fmod(f, 64.0); return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))); }
static float lum(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
static float2 skyUV(float3 d) { return float2(fract(atan2(d.x, -d.z) / 6.28318), 0.5 - asin(clamp(d.y, -1.0, 1.0)) / 3.14159); }

static float3 normalAt(uint2 p, float3 c, depth2d<float> dep, constant FrameU &u) {
    uint2 m = uint2(u.size.xy) - 1; float2 q = float2(p) + 0.5;
    float3 l = viewAt(q - float2(1, 0), dist(dep.read(uint2(max(int(p.x) - 1, 0), p.y)), u), u), r = viewAt(q + float2(1, 0), dist(dep.read(uint2(min(p.x + 1, m.x), p.y)), u), u);
    float3 t = viewAt(q - float2(0, 1), dist(dep.read(uint2(p.x, max(int(p.y) - 1, 0))), u), u), b = viewAt(q + float2(0, 1), dist(dep.read(uint2(p.x, min(p.y + 1, m.y))), u), u);
    float3 dx = abs(l.z - c.z) < abs(r.z - c.z) ? c - l : r - c, dy = abs(t.z - c.z) < abs(b.z - c.z) ? t - c : c - b;
    return normalize(cross(dx, dy));
}

/// Half resolution. r: ambient occlusion, g: contact shadow, b: distance, for the bilateral upsample.
kernel void shade(depth2d<float> dep [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant FrameU &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    uint2 p = min(id * 2, uint2(u.size.xy) - 1); float d = dep.read(p);
    if (d <= 0) { out.write(float4(1, 1, 1e4, 1), id); return; }
    float z = dist(d, u); float3 c = viewAt(float2(p) + 0.5, z, u), n = normalAt(p, c, dep, u); float j = ign(float2(id), u.clip.w);
    float ao = 1, con = 1; uint2 m = uint2(u.size.xy) - 1;
    if (z < 70) {
        float R = clamp(z * 0.09, 0.10, 0.85), rp = min(R * u.proj.y / z * u.size.y * 0.5, u.size.y * 0.16), s = 0; int N = u.opt.x > 1 ? 12 : 7;
        if (rp > 1.5) {
            for (int i = 0; i < N; i++) {
                float k = (float(i) + j) / float(N), a = float(i) * 2.39996 + j * 6.28318; float2 q = float2(p) + 0.5 + float2(cos(a), sin(a)) * k * rp;
                uint2 t = uint2(clamp(q, float2(0), float2(m))); float3 v = viewAt(float2(t) + 0.5, dist(dep.read(t), u), u) - c; float vv = dot(v, v);
                float f = saturate(1.0 - vv / (R * R)); s += f * max(0.0, dot(v, n) / sqrt(vv + 1e-6) - 0.10);
            }
            ao = saturate(1.0 - 2.1 * s / float(N)); ao = mix(ao, 1.0, smoothstep(45.0, 70.0, z));
        }
        // A short march towards the sun picks up the small gaps a shadow map cannot: feet, grips, stacked cans
        float ndl = dot(n, u.sun.xyz);
        if (ndl > 0.02 && z < 32) {
            int M = u.opt.x > 1 ? 14 : 8; float L = clamp(z * 0.055, 0.05, 0.55);
            for (int i = 0; i < M; i++) {
                float k = (float(i) + 0.4 + j) / float(M); float3 v = c + n * (0.002 + 0.0022 * z) + u.sun.xyz * L * k * k; if (v.z > -0.05) break;
                float2 q = toPx(v, u); if (any(q < 0) || any(q >= u.size.xy)) break;
                float gap = -v.z - dist(dep.read(uint2(q)), u);
                if (gap > 0.0015 * z + 0.002 && gap < 0.10 + 0.015 * z) { con = k * k * 0.6; break; }
            }
            con = mix(con, 1.0, max(smoothstep(22.0, 32.0, z), 1.0 - smoothstep(0.02, 0.15, ndl)));
        }
    }
    out.write(float4(ao, con, z, 1), id);
}

static float h31(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static float drift(float3 p) {
    float3 i = floor(p), k = fract(p); k = k * k * (3.0 - 2.0 * k);
    return mix(mix(mix(h31(i), h31(i + float3(1, 0, 0)), k.x), mix(h31(i + float3(0, 1, 0)), h31(i + float3(1, 1, 0)), k.x), k.y),
               mix(mix(h31(i + float3(0, 0, 1)), h31(i + float3(1, 0, 1)), k.x), mix(h31(i + float3(0, 1, 1)), h31(i + float3(1, 1, 1)), k.x), k.y), k.z);
}
/// Half resolution. Walks each view ray through the sun's depth image and the mist. r: light the mist sends back where the sun reaches it, g: the same in sun or shade,
/// b: how much of the scene still shows through, a: distance. A ray of light is a lit stretch of mist beside a shaded one.
kernel void mist(depth2d<float> dep [[texture(0)]], depth2d<float> sun [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], constant FrameU &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    uint2 p = min(id * 2, uint2(u.size.xy) - 1); float d = dep.read(p), z = d <= 0 ? 1e5 : dist(d, u);
    float3 v = viewAt(float2(p) + 0.5, 1.0, u), dir = (u.viewToWorld * float4(normalize(v), 0)).xyz; float far = min(z * length(v), 190.0), n = u.fog.y, T = 1, lit = 0, dim = 0, thin = 0, t0 = 0, j = ign(float2(id), u.clip.w);
    float2 sz = float2(sun.get_width(), sun.get_height());
    for (int i = 0; i < int(n); i++) {
        float x1 = (float(i) + 1.0) / n, t1 = far * x1 * (0.35 + 0.65 * x1), st = t1 - t0, t = t0 + st * j; t0 = t1; float3 w = u.cam.xyz + dir * t; float vis = 1;
        if (t < u.fog.z) { float3 s = (u.toSun * float4(w, 1)).xyz; if (all(s > 0.004) && all(s < 0.996)) vis = mix(s.z + 0.0005 >= sun.read(uint2(s.xy * sz)) ? 1.0 : 0.0, 1.0, smoothstep(u.fog.z * 0.8, u.fog.z, t)); }
        // Thin air everywhere shows a beam only faintly. The mist pools in one hollow, lies low, drifts, and swallows the far end of each ray
        thin += vis * exp(-max(w.y, 0.0) / 7.0) * exp(-t / 46.0) * st;
        float h = w.y - u.mist.y, pool = u.mist.w > 0 ? (1.0 - smoothstep(0.4, 1.0, distance(w.xz, u.mist.xz) / u.mist.w)) * (1.0 - smoothstep(1.0, 8.0, h)) * step(-4.0, h) : 0.0;
        if (pool > 0) { float k = 0.016 * pool * (0.55 + 0.9 * drift(float3(w.xz * 0.16, w.y * 0.35) + u.clip.z * float3(0.07, 0.05, -0.03))), a = 1.0 - exp(-k * st); lit += T * a * vis; dim += T * a; T *= 1.0 - a; }
    }
    out.write(float4(lit + thin * 0.007, dim, T, z), id);
}

static float2 waves(float2 p, float t) {
    float2 d = 0; float a = 1.0, f = 0.55; float2x2 r = float2x2(0.80, 0.60, -0.60, 0.80); float2 q = p;
    for (int i = 0; i < 5; i++) { float ph = q.x * f + t * sqrt(f * 9.8) * 0.45 + sin(q.y * f * 0.6 + float(i)); d += a * float2(cos(ph), 0.35 * cos(ph + q.y * f)) ; q = r * q; f *= 1.83; a *= 0.72; }
    return d;
}

/// Where pixel `px` finds itself in the mirror image, which is half the size and upside down. `bend` is the ripple, in screens.
static float2 mirrorUV(float2 px, float2 bend, constant FrameU &u, texture2d<float> mirror) {
    float2 uv = px / u.size.xy + bend; uv.y = 1.0 - uv.y; float2 used = floor((u.size.xy + 1.0) * 0.5), full = float2(mirror.get_width(), mirror.get_height());
    return clamp(uv * used, float2(0.5), used - 0.5) / full;
}

kernel void compose(texture2d<float> col [[texture(0)]], depth2d<float> dep [[texture(1)]], texture2d<float> sh [[texture(2)]], texture2d<float> sky [[texture(3)]],
                    texture2d<float, access::write> out [[texture(4)]], texture2d<float, access::write> vel [[texture(5)]], texture2d<float> air [[texture(6)]], texture2d<float> mirror [[texture(7)]],
                    constant FrameU &u [[buffer(0)]], constant Volume *vol [[buffer(1)]], constant float &adapt [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
    float2 px = float2(id) + 0.5; float4 c4 = col.read(id); float3 c = max(c4.rgb, 0.0); float d = dep.read(id); bool far = d <= 0; float z = far ? 5e4 : dist(d, u);
    float3 v = viewAt(px, z, u), w = (u.viewToWorld * float4(v, 1)).xyz, dir = normalize(w - u.cam.xyz);
    if (far) c += sky.sample(skyS, skyUV(dir), level(0)).rgb * saturate(1.0 - c4.a);
    else {
        if (u.opt.x > 0) { // occlusion, upsampled without bleeding across edges
            float2 h = px * 0.5 - 0.5; int2 b = int2(floor(h)), lim = int2(u.size.xy) / 2 - 1; float2 f = fract(h); float s = 0; float2 o = 0;
            for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++) { float3 t = sh.read(uint2(clamp(b + int2(x, y), int2(0), lim))).rgb; float k = ((x ? f.x : 1 - f.x) * (y ? f.y : 1 - f.y) + 0.02) / (0.02 + abs(t.z - z) / z); s += k; o += t.xy * k; }
            o /= s; float L = lum(c); float a = mix(o.x, 1.0, saturate(L * 0.10)); // strongly sunlit surfaces keep most of their light
            c *= mix(float3(a), pow(float3(a), float3(0.82, 0.92, 1.0)), 0.7) * mix(0.42, 1.0, o.y);
        }
        if (u.opt.z && w.z > 124 && abs(w.y + 0.95) < 0.22) { // the sea mirrors whatever is on screen, and the sky elsewhere
            float2 g = waves(w.xz, u.clip.z) * 0.045 / (1.0 + z * 0.018); float3 n = normalize(float3(-g.x, 1, -g.y)), r = reflect(dir, n); r.y = abs(r.y);
            float F = 0.02 + 0.98 * pow(1.0 - saturate(dot(-dir, n)), 5.0); F *= 1.0 / (1.0 + z * 0.004); float3 R = min(sky.sample(skyS, skyUV(normalize(r + float3(0, 0.02, 0))), level(1.5)).rgb, 5.0);
            if (u.opt.x > 1 && z < 160 && u.opt.w != 1) {      // without a mirror image, the sea can still show what is on screen
                float3 rv = (u.worldToView * float4(r, 0)).xyz; float st = 0.35 + z * 0.02, t = st * (0.5 + ign(px, u.clip.w));
                for (int i = 0; i < 26; i++) {
                    float3 q = v + rv * t; if (q.z > -0.1) break; float2 s = toPx(q, u); if (any(s < 1) || any(s > u.size.xy - 1)) break;
                    float sd = dep.read(uint2(s)), sz = sd <= 0 ? 1e5 : dist(sd, u), gap = -q.z - sz;
                    if (gap > 0 && gap < st * 1.6 + 0.5) { float2 e = min(s, u.size.xy - s) / (u.size.xy * 0.08); R = mix(R, min(col.read(uint2(s)).rgb, 5.0), saturate(min(e.x, e.y))); break; }
                    t += st; st *= 1.13;
                }
            }
            c = c * (1.0 - F) + R * F;
            if (u.opt.w == 1) { float4 m = mirror.sample(lin, mirrorUV(px, n.xz * 0.25, u, mirror)); c = mix(c, min(m.rgb, 5.0), saturate(m.a) * min(F * 1.6 + 0.2, 0.85)); }      // the pier and the town upside down, pushed about by the waves
            float glint = pow(saturate(dot(r, u.sunW.xyz)), 420.0) * 22.0; c += float3(1, 0.9, 0.74) * glint * (F * 4.0 + 0.1);
        }
        float3 hit = u.cam.xyz + dir * ((u.pond.y - u.cam.y) / min(dir.y, -1e-4));      // where this pixel's line of sight meets the pond's surface. The water is see-through and leaves no depth of its own
        if (u.opt.w == 2 && dir.y < 0 && w.y < u.pond.y + 0.02 && all(abs(hit.xz - u.pond.xz) < u.pond.w)) {      // the pond: what stands round it upside down, bent by the ripples
            float2 q = hit.xz * 1.7; float t = u.clip.z; float2 rip = 0.05 * float2(sin(q.x * 2.0 + t * 1.7) + sin(q.y * 3.1 - t * 1.3), cos(q.y * 2.4 + t * 1.5));
            float F = 0.04 + 0.96 * pow(1.0 - saturate(-dir.y), 5.0); float4 m = mirror.sample(lin, mirrorUV(px, rip * 0.05, u, mirror)); c = mix(c, min(m.rgb, 5.0), min(F * 1.25 + 0.06, 1.0) * saturate(m.a));
        }
        // Air: thicker near the ground, blue looking away from the sun and golden towards it
        float h0 = max(u.cam.y, 0.0), dy = dir.y * z, H = 45.0, od = 0.00125 * exp(-h0 / H) * (abs(dy) > 0.01 ? H / dy * (1.0 - exp(-dy / H)) : 1.0) * max(0.0, z - 12.0);
        float3 a = 1.0 - exp(-od * float3(0.75, 1.0, 1.45)); a = mix(a, float3(1), smoothstep(250.0, 840.0, z)); float mu = saturate(dot(dir, u.sunW.xyz));
        float3 air = sky.sample(skyS, skyUV(normalize(float3(dir.x, 0.05, dir.z))), level(6)).rgb * 0.92 + float3(1.0, 0.72, 0.42) * 0.45 * pow(mu, 6.0);
        // Distance as a painter shows it: far things lose colour first, then contrast, and take on the blue of the air in front of them
        float hazy = u.fog.w, t = hazy * (1.0 - exp(-max(z - 25.0, 0.0) / 230.0)), L = lum(c); c = mix(c, float3(L), t * 0.5); c = mix(c, float3(lum(air) * 0.6), t * 0.32);
        a = 1.0 - (1.0 - a) * (1.0 - t * float3(0.08, 0.15, 0.27)); air *= mix(float3(1.0), float3(0.80, 0.93, 1.16), min(hazy, 1.0) * (1.0 - pow(mu, 3.0)));
        c = mix(c, air, a);
    }
    if (u.fog.x > 0) { // light rays and mist, smoothed without crossing edges
        int2 b = int2(px * 0.5), lim = int2(u.size.xy + 1) / 2 - 1; float zz = min(z, 400.0), s = 0; float3 m = 0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float4 t = air.read(uint2(clamp(b + int2(x, y), int2(0), lim))); float k = float((2 - abs(x)) * (2 - abs(y))) / (0.03 + abs(min(t.a, 400.0) - zz) / zz); m += t.rgb * k; s += k; }
        m /= s; float mu = dot(dir, u.sunW.xyz), g = 0.45, ph = 0.5 * (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * mu, 1.5);
        float3 around = sky.sample(skyS, float2(fract(atan2(dir.x, -dir.z) / 6.28318), 0.47), level(6)).rgb;
        // In shade the exposure opens up, which would make the mist glow and hide what the exposure opened up to show. Its brightness on screen stays put instead.
        c = c * mix(1.0, m.z, saturate(u.fog.x)) + (float3(1.0, 0.90, 0.72) * 1.9 * ph * m.x + around * 0.22 * m.y) * u.fog.x / clamp(adapt, 0.78, 1.42);
    }
    // Where was this point last frame? Moving things carry their own answer.
    float3 pw = w;
    for (uint i = 0; i < u.opt.y; i++) { float3 l = (vol[i].toLocal * float4(w, 1)).xyz; if (all(abs(l) <= vol[i].ext.xyz)) { pw = (vol[i].toPrev * float4(w, 1)).xyz; break; } }
    float4 q = u.prevViewProj * float4(far ? u.cam.xyz + dir * 5e4 : pw, 1); float2 now = float2(px.x / u.size.x, px.y / u.size.y) - float2(u.proj.z, -u.proj.w) * 0.5, was = q.w > 0.01 ? float2(q.x / q.w * 0.5 + 0.5, 0.5 - q.y / q.w * 0.5) : now;
    out.write(float4(min(c, 100.0), 1), id); vel.write(float4(now - was, 0, 0), id);
}

// MARK: Temporal resolve

static float3 toY(float3 c) { return float3(dot(c, float3(0.25, 0.5, 0.25)), dot(c, float3(0.5, 0, -0.5)), dot(c, float3(-0.25, 0.5, -0.25))); }
static float3 fromY(float3 c) { float t = c.x - c.z; return float3(t + c.y, c.x + c.z, t - c.y); }
static float3 squash(float3 c) { return c / (1.0 + lum(c)); }
static float3 stretch(float3 c) { return c / max(1.0 - lum(c), 0.004); }
static float3 catmull(texture2d<float> t, float2 uv) { // sharp history: five bilinear taps
    float2 sz = float2(t.get_width(), t.get_height()), p = uv * sz, c = floor(p - 0.5) + 0.5, f = p - c;
    float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f), w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f), w12 = w1 + w2, o = w2 / w12;
    float2 a = (c - 1.0) / sz, b = (c + o) / sz, e = (c + 2.0) / sz;
    float4 s = float4(t.sample(lin, float2(b.x, a.y), level(0)).rgb, 1) * w12.x * w0.y + float4(t.sample(lin, float2(a.x, b.y), level(0)).rgb, 1) * w0.x * w12.y + float4(t.sample(lin, b, level(0)).rgb, 1) * w12.x * w12.y
             + float4(t.sample(lin, float2(e.x, b.y), level(0)).rgb, 1) * w3.x * w12.y + float4(t.sample(lin, float2(b.x, e.y), level(0)).rgb, 1) * w12.x * w3.y;
    return max(s.rgb / s.a, 0.0);
}
/// A wide aperture: sharp at one distance, and everything else spread into discs that grow with how far off it is.
/// A sample only counts if its own disc reaches this pixel, so what is in focus never smears onto what is behind it.
static float disc(float2 uv, depth2d<float> dep, constant FrameU &u) {
    float d = dep.read(uint2(clamp(uv, 0.0, 0.9999) * u.size.xy)), z = d <= 0 ? 1e5 : dist(d, u);
    return min(u.focus.z * max(abs(z - u.focus.x) - 0.1 * u.focus.x, 0.0) / z, u.focus.y);
}
kernel void lens(texture2d<float> src [[texture(0)]], depth2d<float> dep [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], constant FrameU &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 e = 1.0 / u.size.zw, q = (float2(id) + 0.5) * e; float3 c = src.read(id).rgb; float r = disc(q, dep, u); if (r < 0.6) { out.write(float4(c, 1), id); return; }
    float w = 1, n = u.focus.w, a = ign(float2(id), 0) * 6.2832;
    for (int i = 0; i < int(n); i++) { float k = sqrt((float(i) + 0.5) / n) * r, t = float(i) * 2.39996 + a; float2 at = q + float2(cos(t), sin(t)) * k * e; float m = smoothstep(k - 1.0, k + 1.0, disc(at, dep, u)); c += min(src.sample(lin, at, level(0)).rgb, 12.0) * m; w += m; }
    out.write(float4(c / w, 1), id);
}

kernel void temporal(texture2d<float> cur [[texture(0)]], depth2d<float> dep [[texture(1)]], texture2d<float> vel [[texture(2)]], texture2d<float> hist [[texture(3)]], texture2d<float, access::write> out [[texture(4)]],
                     constant FrameU &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / u.size.zw, p = uv * u.size.xy, j = float2(u.proj.z, -u.proj.w) * 0.5 * u.size.xy; int2 b = int2(floor(p + j)), lim = int2(u.size.xy) - 1;
    float3 m1 = 0, m2 = 0, s = 0, lo = 1e5, hi = -1e5; float ws = 0, wm = 0, near = -1; uint2 np = uint2(clamp(b, int2(0), lim)); float sharp = u.size.z / u.size.x;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        uint2 q = uint2(clamp(b + int2(x, y), int2(0), lim)); float3 c = toY(squash(cur.read(q).rgb)); m1 += c; m2 += c * c; lo = min(lo, c); hi = max(hi, c);
        float2 o = (float2(b + int2(x, y)) + 0.5 - j - p) * sharp; float w = exp(-1.9 * dot(o, o)); s += c * w; ws += w; wm = max(wm, w);
        float d = dep.read(q); if (d > near) { near = d; np = q; }
    }
    float3 c = s / max(ws, 1e-4); if (ws < 1e-3) c = toY(squash(cur.read(uint2(clamp(b, int2(0), lim))).rgb));
    float2 mv = vel.read(np).xy, hu = uv - mv; float speed = length(mv * u.size.zw);
    if (u.sunW.w > 0.5 || any(hu < 0) || any(hu > 1)) { out.write(float4(stretch(max(fromY(c), 0.0)), 1), id); return; }
    float3 mean = m1 / 9.0, dev = sqrt(max(m2 / 9.0 - mean * mean, 0.0)) * mix(1.5, 1.0, saturate(speed * 0.1)); float3 a = max(lo, mean - dev), z = min(hi, mean + dev);
    float3 h = toY(squash(catmull(hist, hu))), e = (z - a) * 0.5 + 1e-4, o = h - (a + z) * 0.5, k = abs(o / e); float mx = max(k.x, max(k.y, k.z)); if (mx > 1.0) h = (a + z) * 0.5 + o / mx;
    float t = mix(0.055, 0.13, saturate(speed * 0.06)) * mix(0.35, 1.0, wm); t = max(t, saturate(mx - 1.0) * 0.06);
    out.write(float4(min(stretch(clamp(fromY(mix(h, c, t)), 0.0, 0.995)), 100.0), 1), id);
}

// MARK: Motion blur

kernel void tileMax(texture2d<float> vel [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant FrameU &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 m = 0; float b = 0; uint2 sz = uint2(u.size.xy);
    for (uint y = 0; y < 16; y += 2) for (uint x = 0; x < 16; x += 2) { float2 v = vel.read(min(id * 16 + uint2(x, y), sz - 1)).xy; float l = dot(v, v); if (l > b) { b = l; m = v; } }
    out.write(float4(m, 0, 0), id);
}
kernel void motionBlur(texture2d<float> src [[texture(0)]], texture2d<float> vel [[texture(1)]], texture2d<float> tiles [[texture(2)]], depth2d<float> dep [[texture(3)]], texture2d<float, access::write> out [[texture(4)]],
                       constant FrameU &u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / u.size.zw, rp = uv * u.size.xy; float3 c = src.read(id).rgb; float j = ign(float2(id), u.clip.w);
    int2 t = int2((rp + (j - 0.5) * 8.0) / 16.0), lim = int2(ceil(u.size.xy / 16.0)) - 1; float2 m = 0; float b = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 v = tiles.read(uint2(clamp(t + int2(x, y), int2(0), lim))).xy; float l = dot(v, v); if (l > b) { b = l; m = v; } }
    m *= u.sun.w; float px = length(m * u.size.zw); if (px < 1.2) { out.write(float4(c, 1), id); return; }
    m *= min(1.0, 0.032 * u.size.z / px); uint2 rl = uint2(u.size.xy) - 1; float z = dist(dep.read(min(uint2(rp), rl)), u), own = length(vel.read(min(uint2(rp), rl)).xy * u.sun.w * u.size.zw);
    float3 s = c; float w = 1.0; const int N = 8;
    for (int i = 0; i < N; i++) {
        float k = (float(i) + j) / float(N) - 0.5; float2 q = uv + m * k; if (any(q < 0) || any(q > 1)) continue;
        uint2 r = min(uint2(q * u.size.xy), rl); float sz = dist(dep.read(r), u), sp = length(vel.read(r).xy * u.sun.w * u.size.zw), off = abs(k) * px;
        float front = saturate(1.0 + (z - sz) / (0.05 * z)), back = saturate(1.0 + (sz - z) / (0.05 * z)); // smear only what is moving, over what is behind it
        float a = front * saturate(sp - off + 1.0) + back * saturate(own - off + 1.0); a = min(a, 1.0); s += src.sample(lin, q, level(0)).rgb * a; w += a;
    }
    out.write(float4(s / w, 1), id);
}

// MARK: Bloom and output

kernel void bloomDown(texture2d<float> src [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant uint &first [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 e = 1.0 / float2(src.get_width(), src.get_height()), uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()); float3 s = 0; float w = 0;
    const float2 o[5] = { float2(0), float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    for (int i = 0; i < 5; i++) { float3 c = src.sample(lin, uv + o[i] * e, level(0)).rgb; float k = (i == 0 ? 2.0 : 1.0) * (first ? 1.0 / (1.0 + lum(c)) : 1.0); s += c * k; w += k; }     // weighting stops single bright pixels flickering
    out.write(float4(s / w, 1), id);
}
kernel void bloomUp(texture2d<float> small [[texture(0)]], texture2d<float> same [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
    float2 e = 1.0 / float2(small.get_width(), small.get_height()), uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()); float3 s = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) s += small.sample(lin, uv + float2(x, y) * e, level(0)).rgb * float((2 - abs(x)) * (2 - abs(y))) / 16.0;
    out.write(float4(mix(same.read(id).rgb, s, 0.62), 1), id);
}
/// Eases the exposure towards the scene's average, within a narrow range so targets never sink into darkness.
kernel void meter(texture2d<float> tiny [[texture(0)]], device float *e [[buffer(0)]], constant FrameU &u [[buffer(1)]], uint id [[thread_position_in_grid]]) {
    float s = 0; for (int y = 0; y < 6; y++) for (int x = 0; x < 8; x++) s += log(max(lum(tiny.sample(lin, (float2(x, y) + 0.5) / float2(8, 6), level(0)).rgb), 0.01));
    float want = clamp(0.62 / exp(s / 48.0), 0.78, 1.42); e[0] = u.sunW.w > 0.5 || !(e[0] > 0.1) ? want : mix(e[0], want, 0.02);
}

struct V2F { float4 pos [[position]]; float2 uv; };
vertex V2F screenV(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); return { float4(p * 2.0 - 1.0, 0, 1), float2(p.x, 1 - p.y) }; }
/// ACES filmic response (Stephen Hill's fit of the reference transform).
static float3 aces(float3 c) {
    c = float3(dot(float3(0.59719, 0.35458, 0.04823), c), dot(float3(0.07600, 0.90834, 0.01566), c), dot(float3(0.02840, 0.13383, 0.83777), c));
    c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
    return saturate(float3(dot(float3(1.60475, -0.53108, -0.07367), c), dot(float3(-0.10208, 1.10813, -0.00605), c), dot(float3(-0.00327, -0.07276, 1.07602), c)));
}
static float tone(float3 c) { float l = lum(c); return sqrt(l / (1.0 + l)); }
fragment float4 screenF(V2F in [[stage_in]], texture2d<float> src [[texture(0)]], texture2d<float> bloom [[texture(1)]], constant FrameU &u [[buffer(0)]], constant float &adapt [[buffer(1)]]) {
    float2 e = 1.0 / float2(src.get_width(), src.get_height()); float3 c = src.sample(lin, in.uv).rgb;
    float3 a = src.sample(lin, in.uv + float2(e.x, 0)).rgb, b = src.sample(lin, in.uv - float2(e.x, 0)).rgb, d = src.sample(lin, in.uv + float2(0, e.y)).rgb, f = src.sample(lin, in.uv - float2(0, e.y)).rgb;
    // The outline of a turning object stands still while its surface moves, so the temporal pass cannot settle there. Smooth along those edges instead (after FXAA).
    float nw = tone(src.sample(lin, in.uv + e * float2(-1, -1)).rgb), ne = tone(src.sample(lin, in.uv + e * float2(1, -1)).rgb), sw = tone(src.sample(lin, in.uv + e * float2(-1, 1)).rgb), se = tone(src.sample(lin, in.uv + e).rgb), m = tone(c);
    float low = min(m, min(min(nw, ne), min(sw, se))), high = max(m, max(max(nw, ne), max(sw, se))), edge = smoothstep(0.06, 0.16, (high - low) / (high + 0.05));
    float3 lo = min(c, min(min(a, b), min(d, f))), hi = max(c, max(max(a, b), max(d, f))), sharp = clamp(c + (c * 4.0 - a - b - d - f) * 0.16, lo, hi);     // undo the softness of the temporal filter
    if (edge > 0.0) {
        float2 g = float2(-((nw + ne) - (sw + se)), (nw + sw) - (ne + se)); g = clamp(g / (min(abs(g.x), abs(g.y)) + max((nw + ne + sw + se) * 0.03, 0.008)), -7.0, 7.0) * e;
        float3 n2 = 0.5 * (src.sample(lin, in.uv - g / 6.0).rgb + src.sample(lin, in.uv + g / 6.0).rgb), n4 = n2 * 0.5 + 0.25 * (src.sample(lin, in.uv - g * 0.5).rgb + src.sample(lin, in.uv + g * 0.5).rgb); float t = tone(n4);
        sharp = mix(sharp, t < low || t > high ? n2 : n4, edge);
    }
    c = sharp;
    c = mix(c, bloom.sample(lin, in.uv).rgb, u.opt.x > 0 ? 0.045 : 0.03);
    float2 q = in.uv - 0.5; c *= 1.0 - 0.32 * dot(q, q);
    c = aces(c * u.cam.w * adapt); float l = lum(c); c = max(mix(float3(l), c, 1.10), 0.0);
    c = select(1.055 * pow(c, 1.0 / 2.4) - 0.055, c * 12.92, c < 0.0031308);
    c += (ign(in.pos.xy, u.clip.w) - 0.5) * (1.4 / 255.0 + 0.010 * (1.0 - l) * 0.5);
    return float4(c, 1);
}
