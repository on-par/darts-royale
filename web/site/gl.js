// Draws what the game describes. Each frame Swift hands over a list of draws (Bridge.swift); this groups them into instanced batches, then:
// shadow maps -> HDR scene with sky, sea and haze -> bloom -> ACES tone curve. The surface shaders are ports of Materials.swift and Post.metal.
import { METAL, TILES, RANGES, GLOSSES, compile, finish, forge } from './forge.js';

const SUN = [0.460, 0.738, 0.494], LOOKS = ['surface', 'flat', 'foliage', 'ground', 'sea', 'soak', 'person', 'hair', 'fuzz', 'vest', 'sign', 'glow'];
const SKINNED = new Set(['person', 'hair', 'fuzz', 'vest']);
const V = `#version 300 es
precision highp float; precision highp int;
`;
const INPUT = `
layout(location=0) in vec3 aPos; layout(location=1) in vec3 aNrm; layout(location=2) in vec4 aCol; layout(location=3) in vec2 aPat; layout(location=4) in vec4 aW; layout(location=5) in uvec4 aB;
layout(location=6) in vec4 m0; layout(location=7) in vec4 m1; layout(location=8) in vec4 m2; layout(location=9) in vec4 mx;      // mx: opacity, bone row
uniform highp sampler2D bones;
void bone(float w, uint i, inout vec4 a, inout vec4 b, inout vec4 c) { int k = (int(mx.y + 0.5) + int(i)) * 3; ivec2 t = ivec2(k % 768, k / 768); a += texelFetch(bones, t, 0) * w; b += texelFetch(bones, t + ivec2(1, 0), 0) * w; c += texelFetch(bones, t + ivec2(2, 0), 0) * w; }
void place(out vec3 p, out vec3 n) {
  vec4 a = m0, b = m1, c = m2;
#ifdef SKIN
  if (mx.y >= 0.0) { a = b = c = vec4(0.0); vec4 w = aW / dot(aW, vec4(1.0)); bone(w.x, aB.x, a, b, c); bone(w.y, aB.y, a, b, c); bone(w.z, aB.z, a, b, c); bone(w.w, aB.w, a, b, c); }     // rounded weights must still add up to one: the map is hundreds of metres wide
#endif
  vec4 q = vec4(aPos, 1.0);
#ifdef SWAY
  float sway = smoothstep(0.0, 6.0, q.y) * 0.10 + 0.02; q.x += sin(time * 1.3 + aPos.x * 0.35 + aPos.z * 0.2) * sway; q.z += cos(time * 1.1 + aPos.z * 0.33) * sway * 0.7;
#endif
  p = vec3(dot(a, q), dot(b, q), dot(c, q)); vec3 s = max(vec3(dot(vec3(a.x, b.x, c.x), vec3(a.x, b.x, c.x)), dot(vec3(a.y, b.y, c.y), vec3(a.y, b.y, c.y)), dot(vec3(a.z, b.z, c.z), vec3(a.z, b.z, c.z))), 1e-8), k = aNrm / s; n = vec3(dot(a.xyz, k), dot(b.xyz, k), dot(c.xyz, k));
}`;
const LEAF = `
float lh(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float leaves(vec2 q, vec2 seed) {        // a card of leaves: each cell holds one leaf, turned its own way. 0 is a gap
  vec2 edge = q * 2.0 - 1.0; float tone = 0.0;
  for (int k = 0; k < 2; k++) {
    vec2 g = q * (k == 0 ? 3.0 : 3.6) + float(k) * 0.47, id = floor(g), f = fract(g) - 0.5; float h = lh(id + seed * 0.01 + float(k) * 7.0), a = h * 6.2832;
    f = vec2(f.x * cos(a) - f.y * sin(a), f.x * sin(a) + f.y * cos(a)); float w = 0.21 * (1.0 - 3.6 * f.y * f.y);
    if (abs(f.x) < w && dot(edge, edge) < 1.15 - 0.5 * h) tone = (0.80 + 0.42 * h) * (0.88 + 0.24 * smoothstep(0.0, 0.03, abs(f.x)));
  }
  return tone;
}`;
const vertex = (defs) => V + defs + `
uniform mat4 viewProj; uniform float time;` + INPUT + `
out vec3 vPos, vNrm, wPos, wNrm; out vec4 vCol; out vec2 vPat; out float vFade; flat out mat3 vTurn;
void main() { vec3 p, n; place(p, n); vPos = aPos; vNrm = aNrm; wPos = p; wNrm = n; vCol = aCol * aCol * 4.0; vPat = aPat; vFade = mx.x; vTurn = transpose(mat3(m0.xyz, m1.xyz, m2.xyz)); gl_Position = viewProj * vec4(p, 1.0); }`;
const shadowVertex = defs => V + defs + `
uniform mat4 viewProj; uniform float time;` + INPUT + `
out vec2 vPat; out vec2 vSeed; void main() { vec3 p, n; place(p, n); vPat = aPat; vSeed = aNrm.xz; gl_Position = viewProj * vec4(p, 1.0); }`;
const shadowFragment = defs => V + defs + LEAF + `
in vec2 vPat; in vec2 vSeed; void main() {
#ifdef LEAFY
  if (vPat.x > 50.0 && leaves(vec2(vPat.x - 100.0, vPat.y), vSeed) <= 0.0) discard;
#endif
}`;

const COMMON = METAL + RANGES + `
const vec2 tiles[${TILES.length}] = vec2[${TILES.length}](${TILES.map(t => `vec2(${t[0].toFixed(4)}, ${t[1].toFixed(4)})`)}); const float GLOSSES = ${GLOSSES}.0;
in vec3 vPos, vNrm, wPos, wNrm; in vec4 vCol; in vec2 vPat; in float vFade; flat in mat3 vTurn; out vec4 o;
uniform vec3 eye, sun; uniform vec4 tint, feel, extra; uniform float time;      // feel: roughness, metalness, clear coat, normal strength. extra: grain, relief, glass, level
uniform sampler2D sky, light, map, bumps; uniform highp sampler2DArray detail, hues, traits; uniform sampler2D glossy; uniform float steps, depths; uniform samplerCube town; uniform vec4 centre;      // town: the surroundings seen from centre, and how strongly they show
 uniform highp sampler2DArrayShadow shade; uniform mat4 cast0, cast1; uniform vec3 reachOf; uniform int soft;
uniform sampler2D mirror; uniform vec4 glassy; uniform float cut, hazy;      // hazy: how strongly distance drains colour and contrast. glassy: height of the water that is a mirror this frame, 1 for the sea or 2 for the pond, and one pixel of the picture. cut: nothing below this height is drawn
vec2 skyUV(vec3 d) { return vec2(fract(atan(d.x, -d.z) / 6.28318), 0.5 - asin(clamp(d.y, -1.0, 1.0)) / 3.14159); }
float dr_hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float dr_noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(dr_hash(i), dr_hash(i + vec2(1.0, 0.0)), f.x), mix(dr_hash(i + vec2(0.0, 1.0)), dr_hash(i + vec2(1.0)), f.x), f.y); }
float dr_line(float x, float w) { float f = fwidth(x), d = abs(fract(x - 0.5) - 0.5); return (1.0 - smoothstep(w, w + f * 1.5 + 0.001, d)) * (1.0 - smoothstep(0.25, 0.7, f)); }
float tap(vec3 q, float l, float spread) {
  if (soft == 0) return texture(shade, vec4(q.xy, l, q.z));
  float s = 0.0, a = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) * 6.2832; int n = soft;
  for (int i = 0; i < n; i++) { float r = sqrt((float(i) + 0.5) / float(n)), t = float(i) * 2.39996 + a; s += texture(shade, vec4(q.xy + vec2(cos(t), sin(t)) * r * spread, l, q.z)); }
  return s / float(n);
}
float sunlit(vec3 p, vec3 n) {
  float d = distance(p, eye), fade = 1.0 - smoothstep(reachOf.y * 0.85, reachOf.y, d); if (fade <= 0.0) return 1.0;
  vec3 a = (cast0 * vec4(p + n * 0.025, 1.0)).xyz, b = (cast1 * vec4(p + n * 0.09, 1.0)).xyz; vec3 e = abs(a - 0.5);
  float s = max(e.x, e.y) < 0.49 ? tap(a, 0.0, 0.0011) : all(lessThan(abs(b - 0.5), vec3(0.5))) ? tap(b, 1.0, 0.0006) : 1.0;
  return mix(1.0, s, fade);
}
// What a surface is made of beyond its colour, roughness and metalness, set before lit(). open: how much sky it sees past its own bumps. bare: how much sun gets past them. fuzz: how much of it is fine fibres that catch the light edge-on
float open = 1.0, bare = 1.0, fuzz = 0.0;
/// Walks the line of sight down into a surface's height map, so near relief hides what is behind it, then walks back up towards the sun for the shadow one bump throws on the next.
/// q: metres along the surface. V and S: to the eye and to the sun, along the surface's two directions and out of it. Returns how far to slide q.
vec2 sink(vec2 q, int lay, vec3 V, vec3 S, float fade) {
  vec2 size = tiles[lay], range = rangeOf(lay), gx = dFdx(q) / size, gy = dFdy(q) / size, slope = -V.xy / max(V.z, 0.28); float deep = (range.y - range.x) * 1.6 * fade, n = steps, d = 0.0, was = 0.0, h = 0.0, prev = 0.0; vec2 at = q;
  #define DIP(p) (deep * (1.0 - textureGrad(traits, vec3((p) / size, float(lay)), gx, gy).r))
  for (int i = 0; i < 24; i++) { h = DIP(q + slope * d); if (d >= h || float(i) >= n) break; was = d; prev = h; d += deep / n; }
  float over = d - h, under = prev - was; d = max(d > 0.0 ? mix(d, was, saturate(over / max(over + under, 1e-6))) : 0.0, 0.0); at = q + slope * d;
  if (S.z > 0.02) { vec2 up = S.xy / max(S.z, 0.2); float block = 0.0; for (int i = 1; i <= 5; i++) { float k = float(i) / 5.0 * d; block = max(block, (d - k - DIP(at + up * k)) * (1.2 - float(i) / 6.0)); } bare = 1.0 - saturate(block / deep * 5.0) * 0.85 * fade; }
  return at - q;
}
/// How much of the sky a polished layer sends on, for a colour seen straight on and one seen edge-on (after Karis).
vec2 split(float rough, float nv) { vec4 r = rough * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04); float a = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y; return vec2(-1.04, 1.04) * a + r.zw; }
/// What lies in direction r, as blurred as the surface is rough: the town, where the probe saw some, and sky behind it. The surroundings are treated as a ball at least 9 m in radius, so near walls sit about where they should.
vec3 sheen(vec3 r, float rough) {
  vec3 sky1 = textureLod(glossy, skyUV(r), rough * GLOSSES).rgb; if (centre.w <= 0.0) return sky1;
  vec3 d = wPos - centre.xyz; float b = dot(d, r), far = dot(d, d), k = far - max(81.0, far * 1.6), w = centre.w * (1.0 - smoothstep(25.0, 60.0, length(d))); if (w <= 0.0) return sky1;
  vec4 p = textureLod(town, d + r * (sqrt(b * b - k) - b), sqrt(rough) * 5.5); return mix(sky1, min(p.rgb, 6.0) + sky1 * (1.0 - p.a), w);
}
/// Sun, sky and their reflections on a surface.
vec3 lit(vec3 c, vec3 n, float rough, float metal, float coat, float through) {
  vec3 v = normalize(eye - wPos), h = normalize(v + sun), gn = normalize(wNrm); if (dot(gn, v) < 0.0) gn = -gn; float nl = saturate(dot(n, sun)), nv = max(dot(n, v), 0.02), nh = saturate(dot(n, h)), vh = saturate(dot(v, h));
  float s = nl > 0.0 || through > 0.0 ? sunlit(wPos, gn) : 0.0; vec3 nx = dFdx(n), ny = dFdy(n); rough = clamp(rough, 0.045, 1.0); float sky0 = s; s *= bare;
  float a = rough * rough; a = sqrt(saturate(a * a + min(0.5 * (dot(nx, nx) + dot(ny, ny)), 0.18))); rough = sqrt(a);      // bumps too small for a pixel spread the highlight instead of sparkling
  vec3 base = c * (1.0 - metal), f0 = mix(vec3(0.04), c, metal), day = vec3(1.0, 0.93, 0.82) * 3.3; vec2 dfg = split(rough, nv); float whole = dfg.x + dfg.y; vec3 again = 1.0 + f0 * (1.0 / max(whole, 0.2) - 1.0);      // light that bounces more than once between the facets, which rough metal needs to keep its colour
  // The sun: GGX facets that shadow and hide each other together, over a diffuse layer that brightens edge-on as it gets rougher (Burley)
  float a2 = a * a, d = nh * nh * (a2 - 1.0) + 1.0, G = 0.5 / max(nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2), 1e-4), f9 = 2.0 * vh * vh * rough - 0.5; vec3 F = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);
  vec3 direct = day * s * (nl * (base * (1.0 - F) * (1.0 + f9 * pow(1.0 - nl, 5.0)) * (1.0 + f9 * pow(1.0 - nv, 5.0)) + F * again * min(a2 / (d * d) * G, 40.0)) + through * c * saturate(-dot(n, sun) + 0.35) * 0.35);
  float dark = mix(0.62, 1.0, saturate(gn.y * 0.5 + 0.75)) * mix(0.80, 1.0, sky0);      // stands in for ambient occlusion: less sky under eaves and in shade
  vec3 pale = max(vec3(open), ((open * (2.0404 * c - 0.3324) + (-4.7951 * c + 0.6417)) * open + (2.7552 * c + 0.6903)) * open), sky1 = texture(light, skyUV(n)).rgb;      // pale hollows pass light between their sides, so they darken less
  vec3 r = reflect(-v, n), E = f0 * dfg.x + dfg.y; float seen = saturate(pow(nv + open, exp2(-16.0 * a - 1.0)) - 1.0 + open), rim = saturate(1.0 + dot(r, gn)); seen *= rim * rim * mix(dark * mix(0.65, 1.0, sky0), 1.0, centre.w * 0.8);
  vec3 around = sky1 * base * (1.0 - E) * dark * pale, shine = sheen(normalize(mix(r, n, a * a * 0.5)), rough) * E * again * seen;
  if (fuzz > 0.0) { float e = 1.0 - nv, k = 1.0 - nh * nh; vec3 t = mix(vec3(dot(c, vec3(0.3, 0.6, 0.1))), c, 0.6) * 0.8 + 0.08; direct += day * s * nl * fuzz * t * 0.9 * k * k / max(4.0 * (nl + nv - nl * nv), 0.2); around += sky1 * t * fuzz * dark * open * e * e * e * 0.9; }
  if (coat > 0.0) { // a clear layer on top takes its share of the light first. It is smoother than what it covers, so it follows the shape more than the grain
    vec3 cn = normalize(mix(n, gn, 0.6)), cr = reflect(-v, cn); float cv = max(dot(cn, v), 0.02), cl = saturate(dot(cn, sun)), ch = saturate(dot(cn, h)), q = 0.0081, w = ch * ch * (q * q - 1.0) + 1.0, Fc = (0.04 + 0.96 * pow(1.0 - vh, 5.0)) * coat, Fe = (0.04 + 0.96 * pow(1.0 - cv, 5.0)) * coat;
    direct = direct * (1.0 - Fc) + day * s * cl * Fc * min(q * q / (w * w) * 0.25 / max(vh * vh, 0.1), 60.0); around *= 1.0 - Fe; shine = shine * (1.0 - Fe) + sheen(cr, 0.09) * Fe * mix(dark * mix(0.75, 1.0, sky0), 1.0, centre.w * 0.8) * mix(0.5, 1.0, open);
  }
  return direct + around + shine;
}
/// Haze: thicker near the ground, blue looking away from the sun and golden towards it.
vec3 air(vec3 c) {
  vec3 to = wPos - eye; float z = length(to); vec3 dir = to / z; float h0 = max(eye.y, 0.0), dy = dir.y * z, H = 45.0, od = 0.00125 * exp(-h0 / H) * (abs(dy) > 0.01 ? H / dy * (1.0 - exp(-dy / H)) : 1.0) * max(0.0, z - 12.0);
  vec3 a = 1.0 - exp(-od * vec3(0.75, 1.0, 1.45)); a = mix(a, vec3(1.0), smoothstep(250.0, 840.0, z)); float mu = saturate(dot(dir, sun));
  vec3 hz = textureLod(sky, skyUV(normalize(vec3(dir.x, 0.05, dir.z))), 6.0).rgb * 0.92 + vec3(1.0, 0.72, 0.42) * 0.45 * pow(mu, 6.0);
  // Distance as a painter shows it: far things lose colour first, then contrast, and take on the blue of the air in front of them
  float t = hazy * (1.0 - exp(-max(z - 25.0, 0.0) / 230.0)), L = dot(c, vec3(0.2126, 0.7152, 0.0722)); c = mix(c, vec3(L), t * 0.5); c = mix(c, vec3(dot(hz, vec3(0.2126, 0.7152, 0.0722)) * 0.6), t * 0.32);
  a = 1.0 - (1.0 - a) * (1.0 - t * vec3(0.08, 0.15, 0.27)); hz *= mix(vec3(1.0), vec3(0.80, 0.93, 1.16), min(hazy, 1.0) * (1.0 - pow(mu, 3.0)));
  return mix(c, hz, a);
}
void put(vec3 c, float a) { if (wPos.y < cut) discard; a *= vFade; o = vec4(air(max(c, 0.0)) * a, a); }
vec3 bumpy(vec3 n, vec2 uv, vec3 t) {      // a normal map without stored tangents
  vec3 dx = dFdx(wPos), dy = dFdy(wPos); vec2 ux = dFdx(uv), uy = dFdy(uv); vec3 a = cross(dy, n), b = cross(n, dx), T = a * ux.x + b * uy.x, B = a * ux.y + b * uy.y; float k = max(dot(T, T), dot(B, B)); if (k < 1e-20) return n;
  k = inversesqrt(k); return normalize(T * k * t.x + B * k * t.y + n * t.z);
}`;

const FRAGMENTS = {
  surface: LEAF + `uniform float wear;
void main() {
  vec3 an = abs(vNrm); vec2 uv = an.y > 0.7 ? vPos.xz : (an.x > an.z ? vPos.zy : vPos.xy); int pat = int(vPat.x + 0.5); vec3 c = vCol.rgb * tint.rgb; float through = 0.0;
#ifdef LEAFY
  if (vPat.x > 50.0) { float k = leaves(vec2(vPat.x - 100.0, vPat.y), vNrm.xz); if (k <= 0.0) discard; c *= k; pat = 0; through = 1.0; }
#endif
  float sh = 1.0, acc = vPat.y; vec3 accent = vec3(floor(acc / 256.0), floor(mod(acc, 256.0) / 16.0), mod(acc, 16.0)) / 15.0; accent *= accent;
  if (pat == 0) sh = 0.97 + 0.05 * dr_noise(uv * 4.0);
  else if (pat == 8) { float v = (an.x > an.z && an.y < 0.7 ? vPos.z : vPos.x) * 1.6; c = mix(c, vec3(0.93, 0.9, 0.84), smoothstep(-0.05, 0.05, sin(v * 6.2832))); }
  else if (pat == 10) sh = 0.72 + 0.6 * (dr_noise(uv * 5.0) * 0.6 + dr_noise(uv * 13.0) * 0.4);
  else if (pat == 11) { vec2 b = floor(uv * 0.9); sh = mod(abs(b.x + b.y), 2.0) < 0.5 ? 1.0 : 0.86; }
  else if (pat == 20) c = mix(c, accent, step(0.0, sin((vPos.z + vPos.y) * 90.0)));
  else if (pat == 21) c = mix(c, accent, smoothstep(0.52, 0.56, dr_noise(vPos.zy * 26.0) * 0.65 + dr_noise(vPos.zy * 61.0 + vPos.x * 30.0) * 0.35));
  else if (pat == 22) c = mix(c, accent, smoothstep(-0.35, 0.15, vPos.z));
  else if (pat == 23) { vec2 b = floor(vPos.zy * 28.0); c = mix(c, accent, step(0.5, mod(abs(b.x + b.y), 2.0))); }
  else if (pat == 24) { float n = dr_noise(vPos.zy * 14.0); c = mix(c * 0.35, accent, n * n * 1.3); c += step(0.985, dr_hash(floor(vPos.zy * 160.0))) * 0.9; }
  c *= sh; vec3 n = normalize(wNrm); float rough = feel.x, metal = feel.y, coat = feel.z;
  if (extra.z > 0.5) { vec2 q = vPos.xz * 1.7; n = normalize(n + 0.05 * vec3(sin(q.x * 2.0 + time * 1.7) + sin(q.y * 3.1 - time * 1.3), 0.0, cos(q.y * 2.4 + time * 1.5))); }
  if (vPat.x < 50.0) { // shared detail maps: normals, roughness and fine colour on the same grid as the pattern
    bool stuff = pat == 18 || pat == 19 || (pat >= 25 && pat <= 29);
    int lay = pat >= 1 && pat <= 8 ? pat : pat == 10 ? 10 : pat == 11 ? 5 : pat >= 12 && pat <= 17 ? pat + 5 : pat == 19 || pat == 27 || pat == 28 ? 15 : stuff ? 14 : int(extra.x + 0.5); bool thing = lay == 14 || lay == 15 || lay >= 21;      // a thing you hold, not a thing that stands in the weather
    vec3 T = an.y > 0.7 ? vec3(1.0, 0.0, 0.0) : (an.x > an.z ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)), B = an.y > 0.7 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0); vec2 q = uv;
    if ((pat == 3 || pat == 17) && an.y > 0.7) { q = uv.yx; vec3 t = T; T = B; B = t; }
    if (pat == 4) { bool side = an.x > an.z; q = vec2(side ? vPos.z : vPos.x, vPos.y); T = side ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0); B = vec3(0.0, 1.0, 0.0); }
    // What this part is made of, where that is not the finish of the whole mesh (Stuff in Mesh.swift): roughness, metalness, clear coat
    if (stuff) { vec3 made = pat == 18 ? vec3(0.06, 0.0, 1.0) : pat == 19 ? vec3(0.12, 1.0, 0.0) : pat == 25 ? vec3(0.42, 0.45, 1.0) : pat == 26 ? vec3(0.80, 0.0, 0.0) : pat == 27 ? vec3(0.30, 1.0, 0.0) : pat == 28 ? vec3(0.24, 1.0, 0.0) : vec3(0.95, 0.0, 0.0); rough = made.x; metal = made.y; coat = made.z; }
    vec3 on = normalize(vNrm); vec2 size = tiles[lay], gx = dFdx(q) / size, gy = dFdy(q) / size; float near = 1.0 - smoothstep(14.0, 26.0, distance(eye, wPos));
    if (steps > 0.0 && near > 0.0 && lay > 0 && lay != 8 && lay != 10 && lay < 21 && !thing) { vec3 V = normalize((eye - wPos) * vTurn), S = normalize(sun * vTurn); q += sink(q, lay, vec3(dot(V, T), dot(V, B), dot(V, on)), vec3(dot(S, T), dot(S, B), dot(S, on)), near); }
    vec3 at = vec3(q / size, float(lay)); vec4 dt = textureGrad(detail, at, gx, gy), tr = textureGrad(traits, at, gx, gy); vec2 nn = (dt.xy * 2.0 - 1.0) * extra.y; nn *= step(0.006, abs(nn)); vec3 bend = T * nn.x + B * nn.y; open = mix(1.0, tr.g, min(extra.y, 1.0) * depths); coat = max(coat, tr.a * depths); fuzz = pat == 8 || pat == 29 ? 0.6 : 0.0;
    vec4 hu = textureGrad(hues, at, gx, gy); c = c * dt.a * 2.0 * (1.0 - hu.a) + hu.rgb * hu.rgb;      // mortar, bare wood, rust, moss: colours the surface brings of its own
    rough = stuff || lay == int(extra.x + 0.5) ? saturate(rough * dt.b * 1.18) : (rough < 0.5 ? dt.b * 0.62 : dt.b);
    if (lay == 7) {      // sheet with no colour to speak of is bare galvanised steel between its rust. Coloured sheet is painted
      float pale = tr.b * (1.0 - smoothstep(0.16, 0.40, (max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b))) / max(max(c.r, max(c.g, c.b)), 0.02) * (1.0 - hu.a))) * depths * 0.7; metal = max(metal, pale); c = mix(c, mix(c, vec3(0.46, 0.48, 0.50) * dt.a * 2.0, 0.55), pale);
    }
    if (pat == 25) { vec2 f = vec2(dr_hash(floor(q * 260.0)), dr_hash(floor(q * 260.0) + 7.0)) - 0.5; bend += (T * f.x + B * f.y) * 0.10 * (1.0 - smoothstep(0.3, 1.0, (abs(gx.x) + abs(gy.x)) * size.x * 260.0)); }      // flakes of metal in car paint
    if (!thing && lay != 10 && wear > 0.0) {      // no wall is one colour: patches a few metres across hide the repeat, and rain leaves runs down anything upright
      c *= 1.0 + wear * 0.22 * (dr_noise(uv * 0.23 + 3.1) * 0.6 + dr_noise(uv * 0.71) * 0.4 - 0.5);
      if (an.y < 0.7) { float run = smoothstep(0.26, 0.60, dr_noise(vec2(uv.x * 2.6, uv.y * 0.22)) * dr_noise(vec2(uv.x * 9.0, uv.y * 0.5 + 7.0))) * wear; c *= 1.0 - 0.17 * run; rough = min(1.0, rough + 0.10 * run); }
    }
    if (wear > 0.0 && extra.z < 0.5 && pat != 10) { // nothing is clean: one map of wear, turned off the pattern's grid so the two never line up
      float worn = wear * (pat == 18 || pat == 19 || pat == 25 ? 0.2 : 1.0);      // paint, chrome and window glass get polished: at full strength the grime reads as camouflage
      vec4 w = texture(detail, vec3(vec2(q.x * 0.8 + q.y * 0.6, q.y * 0.8 - q.x * 0.6) / (thing ? 0.35 : 3.7), 16.0)); float shiny = 1.0 - smoothstep(0.3, 0.62, rough), grime = w.a * worn, smear = (w.b - 0.5) * worn;
      vec2 sc = (w.xy * 2.0 - 1.0) * worn * (0.25 + shiny); sc *= step(0.006, abs(sc)); bend += (T * 0.8 + B * 0.6) * sc.x + (B * 0.8 - T * 0.6) * sc.y;      // scuffs show most on what shines
      rough = clamp(rough + smear * mix(0.14, 0.36, shiny) + grime * mix(0.06, 0.30, shiny), 0.045, 1.0);      // smears and dirt dull a polished surface far more than a rough one
      c = mix(c, c * vec3(0.60, 0.50, 0.40), grime * metal * 0.5) * (1.0 - grime * mix(0.12, 0.26, metal)); metal *= 1.0 - grime * 0.6;      // where metal has tarnished it is no longer bare metal
    }
    bend -= on * dot(on, bend); n = normalize(n + vTurn * bend / max(length(vTurn * on), 0.0001));
  }
  if (!gl_FrontFacing && through == 0.0) n = -n;
  vec3 col = lit(c, n, rough, metal, coat, through); float al = tint.a;
  if (extra.z > 0.5 && glassy.y == 2.0 && abs(wPos.y - glassy.x) < 0.06 && wNrm.y > 0.9) {      // the pond: what stands round it upside down, bent by the ripples
    float F = 0.04 + 0.96 * pow(1.0 - saturate(normalize(eye - wPos).y), 5.0); vec4 m = texture(mirror, gl_FragCoord.xy * glassy.zw + n.xz * 0.05); F = min(F * 1.25 + 0.06, 1.0) * m.a; col = mix(col, min(m.rgb, 5.0), F); al = mix(al, 1.0, F);
  }
  put(col, al);
}`,
  ground: `
void main() {
  vec3 c = texture(map, vPat).rgb; vec2 p = vPos.xz; float near = 1.0 - smoothstep(0.02, 0.12, fwidth(p.x) + fwidth(p.y)), g = saturate((c.g - max(c.r, c.b)) * 5.0);
  float fine = dr_noise(p * vec2(26.0, 11.0)) * 0.6 + dr_noise(p * 47.0) * 0.4, broad = dr_noise(p * 0.45) * 0.6 + dr_noise(p * 1.9) * 0.4;
  float grey = 1.0 - smoothstep(0.02, 0.07, max(abs(c.r - c.g), abs(c.g - c.b))); grey *= 1.0 - smoothstep(0.16, 0.26, c.g); vec2 ps = vec2(p.x * 0.81 + p.y * 0.59, p.y * 0.81 - p.x * 0.59);
  float stone = near > 0.0 && grey > 0.0 ? smoothstep(0.62, 0.86, dr_noise(ps * 61.0 + dr_noise(p * 23.0) * 3.0)) * 0.45 - smoothstep(0.55, 0.9, dr_noise(ps.yx * 43.0 + dr_noise(p * 17.0) * 3.0)) * 0.26 : 0.0, seam = 1.0 - smoothstep(0.0, 0.035, abs(dr_noise(p * 0.55 + dr_noise(p * 2.3) * 0.35) - 0.5));
  c *= 1.0 + grey * (near * stone - seam * 0.32 * smoothstep(0.35, 0.6, dr_noise(p * 0.13))); c *= mix(1.0, 0.92 + 0.16 * fine, near) * (0.88 + 0.24 * broad);
  // A second painting says where the ground is paved and where it is beach
  vec3 kd = texture(bumps, vPat).rgb; float paved = kd.r * (1.0 - grey) * (1.0 - g), sandy = kd.g * (1.0 - g) * (1.0 - grey) * (1.0 - paved); vec2 pr = vec2(p.x * 0.866 - p.y * 0.5, p.x * 0.5 + p.y * 0.866); float mx = smoothstep(0.35, 0.65, dr_noise(p * 0.31));
  // Whichever is on top here decides how deep the ground goes and what colours it brings, both fading out where one kind gives way to another
  float top = max(max(g, grey), max(paved, sandy)), earth = (1.0 - g) * (1.0 - grey) * (1.0 - paved) * (1.0 - sandy); int on = g >= top ? 9 : grey >= top ? 12 : paved >= top ? 17 : 11; if (earth > top) { on = 13; top = earth; } top = smoothstep(0.5, 0.8, top);
  vec2 gx = dFdx(p), gy = dFdy(p); float close = (1.0 - smoothstep(14.0, 26.0, distance(eye, wPos))) * top; if (steps > 0.0 && close > 0.02) { vec3 V = normalize(eye - wPos); p += sink(p, on, V.xzy, sun.xzy, close); pr = vec2(p.x * 0.866 - p.y * 0.5, p.x * 0.5 + p.y * 0.866); }
  #define LAY(t, q, s, l) textureGrad(t, vec3((q) / s, l), gx / s, gy / s)
  vec4 dg = mix(LAY(detail, p, 2.6, 9.0), LAY(detail, pr, 3.7, 9.0), mx), da = LAY(detail, p, 2.4, 12.0), ds = mix(LAY(detail, p, 2.2, 11.0), LAY(detail, pr, 3.1, 11.0), mx), de = LAY(detail, p, 2.5, 13.0), dp = LAY(detail, p, 2.4, 17.0);
  vec4 dt = mix(mix(mix(mix(de, ds, sandy), dp, paved), da, grey), dg, g); vec2 nn = dt.xy * 2.0 - 1.0; c *= dt.a * 2.0;
  float size = tiles[on].x; vec4 hu = LAY(hues, p, size, float(on)) * top, tr = LAY(traits, p, size, float(on)); c = c * (1.0 - hu.a) + hu.rgb * hu.rgb; open = mix(1.0, tr.g, top * depths);
  put(lit(c, normalize(normalize(wNrm) + vec3(nn.x, 0.0, nn.y)), dt.b, 0.0, tr.a * top * depths, 0.0), 1.0);
}`,
  sea: `
vec2 waves(vec2 p, float t) { vec2 d = vec2(0.0), q = p; float a = 1.0, f = 0.55; mat2 r = mat2(0.80, 0.60, -0.60, 0.80); for (int i = 0; i < 5; i++) { float ph = q.x * f + t * sqrt(f * 9.8) * 0.45 + sin(q.y * f * 0.6 + float(i)); d += a * vec2(cos(ph), 0.35 * cos(ph + q.y * f)); q = r * q; f *= 1.83; a *= 0.72; } return d; }
void main() {
  vec2 p = wPos.xz; float shore = smoothstep(148.0, 128.0, p.y) * step(-160.0, p.x) * step(p.x, 160.0), foam = smoothstep(0.72, 1.0, sin(p.y * 0.8 + time * 0.8 + sin(p.x * 0.25) * 1.5) * 0.5 + 0.5) * shore;
  vec3 c = mix(mix(tint.rgb, vec3(0.16, 0.66, 0.68), shore), vec3(0.95), foam * 0.7), up = vec3(0.0, 1.0, 0.0); c = lit(c, up, 0.9, 0.0, 0.0, 0.0);
  vec3 dir = normalize(wPos - eye); float z = distance(wPos, eye); vec2 g = waves(p, time) * 0.045 / (1.0 + z * 0.018); vec3 n = normalize(vec3(-g.x, 1.0, -g.y)), r = reflect(dir, n); r.y = abs(r.y);
  float F = 0.02 + 0.98 * pow(1.0 - saturate(dot(-dir, n)), 5.0); F *= 1.0 / (1.0 + z * 0.004); vec3 R = min(textureLod(sky, skyUV(normalize(r + vec3(0.0, 0.02, 0.0))), 1.5).rgb, 5.0);
  c = c * (1.0 - F) + R * F;
  if (glassy.y == 1.0) { vec4 m = texture(mirror, gl_FragCoord.xy * glassy.zw + n.xz * 0.25); c = mix(c, min(m.rgb, 5.0), m.a * min(F * 1.6 + 0.2, 0.85)); }      // the pier and the town upside down, pushed about by the waves
  c += vec3(1.0, 0.9, 0.74) * pow(saturate(dot(r, sun)), 420.0) * 22.0 * (F * 4.0 + 0.1); put(c, 1.0);
}`,
  soak: `
void main() {
  float t = time, h = wPos.y, a = (wPos.x + wPos.z) * 0.6 + (wPos.x - wPos.z) * 0.35, s = 0.5 + 0.5 * sin(a * 2.4 + sin(h * 0.7 - t * 5.0) * 1.2); s *= 0.55 + 0.45 * sin(h * 3.0 - t * 14.0 + a * 1.7);
  float fall = 1.0 - smoothstep(2.0, 26.0, h), band = smoothstep(7.0, 9.0, h) * (1.0 - smoothstep(14.0, 17.0, h)); vec3 rain = 0.5 + 0.5 * cos(6.2832 * (h * 0.09 + vec3(0.0, 0.33, 0.67))), c = mix(vec3(0.62, 0.88, 1.0) + s * 0.25, rain, band * 0.45);
  float al = (0.20 + 0.34 * s) * fall + 0.25 * (1.0 - smoothstep(0.0, 1.8, h)); o = vec4(c * al, al);
}`,
  flat: `void main() { float a = tint.a * vFade; o = vec4(air(vCol.rgb * tint.rgb) * a, a * (1.0 - extra.z)); }`,
  glow: `void main() { put(vCol.rgb * 3.2, 1.0); }`,
  sign: `void main() { float a = texture(map, vec2(vPat.x, 1.0 - vPat.y)).a; if (a < 0.5) discard; put(lit(tint.rgb, normalize(wNrm), 0.45, 0.0, 0.0, 0.0), 1.0); }`,
  vest: `void main() { put(tint.rgb * (vPat.x <= extra.w + 0.5 ? 1.6 : 0.05), 1.0); }`,
  person: `
void main() {
  vec4 t = texture(map, vPat); vec3 c = t.rgb * vCol.rgb * tint.rgb, n = normalize(wNrm); if (feel.w > 0.0) { vec3 k = texture(bumps, vPat).xyz * 2.0 - 1.0; k.y = -k.y; n = bumpy(n, vPat, vec3(k.xy * feel.w, k.z)); }
  vec4 dt = texture(detail, vec3(vPat * 9.0, floor(extra.x + 0.5))); float rough = saturate(feel.x * (0.72 + 0.34 * dt.b)); vec3 glow = vec3(0.0); fuzz = feel.w > 0.0 ? 0.55 : 0.0;
#ifdef SKINTONE
  fuzz = 0.0;
  float e = 1.0 - saturate(dot(normalize(eye - wPos), n)); glow = c * vec3(0.085, 0.030, 0.018) * (0.6 + e); rough = mix(rough, 0.36, e * e);
#endif
  put(lit(c, n, rough, 0.0, 0.0, 0.0) + glow, tint.a);
}`,
  hair: `void main() { vec4 t = texture(map, vPat); if (t.a * vCol.a < 0.35) discard; vec3 n = normalize(wNrm); if (!gl_FrontFacing) n = -n; put(lit(t.rgb * vCol.rgb, n, feel.x, 0.0, 0.0, 0.0), 1.0); }`,
  fuzz: `void main() { vec4 t = texture(map, vPat); if (t.a * vCol.a < 0.35) discard; put(lit(t.rgb * vCol.rgb, normalize(wNrm), feel.x, 0.0, 0.0, 0.0), 1.0); }`,
};
FRAGMENTS.foliage = FRAGMENTS.surface;

const FULL = V + `out vec2 q; void main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); q = p; gl_Position = vec4(p * 2.0 - 1.0, 1.0, 1.0); }`;
const SKYF = V + METAL + `in vec2 q; out vec4 o; uniform sampler2D sky; uniform vec3 f, r, u, sun; void main() { vec2 p = q * 2.0 - 1.0; vec3 d = normalize(f + r * p.x + u * p.y); vec2 a = vec2(fract(atan(d.x, -d.z) / 6.28318), 0.5 - asin(clamp(d.y, -1.0, 1.0)) / 3.14159);
  o = vec4(textureLod(sky, a, 0.0).rgb + vec3(1.0, 0.92, 0.78) * 60.0 * smoothstep(0.99985, 0.99995, dot(d, sun)), 1.0); }`;
const DOWN = V + `in vec2 q; out vec4 o; uniform sampler2D src; uniform vec2 e; uniform float first; void main() { vec3 s = vec3(0.0); float w = 0.0; for (int i = 0; i < 5; i++) { vec2 d = i == 0 ? vec2(0.0) : vec2(i < 3 ? -1.0 : 1.0, (i & 1) == 1 ? -1.0 : 1.0); vec3 c = min(textureLod(src, q + d * e, 0.0).rgb, 50.0); float k = (i == 0 ? 2.0 : 1.0) * (first > 0.0 ? 1.0 / (1.0 + dot(c, vec3(0.2126, 0.7152, 0.0722))) : 1.0); s += c * k; w += k; } o = vec4(s / w, 1.0); }`;
const UP = V + `in vec2 q; out vec4 o; uniform sampler2D src; uniform vec2 e; void main() { vec3 s = vec3(0.0); for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) s += textureLod(src, q + vec2(x, y) * e, 0.0).rgb * float((2 - abs(x)) * (2 - abs(y))) / 16.0; o = vec4(s, 0.62); }`;
const TONE = V + METAL + `in vec2 q; out vec4 o; uniform sampler2D src, bloom; uniform vec2 e; uniform float seed;
vec3 aces(vec3 c) { c = vec3(dot(vec3(0.59719, 0.35458, 0.04823), c), dot(vec3(0.07600, 0.90834, 0.01566), c), dot(vec3(0.02840, 0.13383, 0.83777), c)); c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081); return saturate(vec3(dot(vec3(1.60475, -0.53108, -0.07367), c), dot(vec3(-0.10208, 1.10813, -0.00605), c), dot(vec3(-0.00327, -0.07276, 1.07602), c))); }
float T(vec3 c) { float l = dot(c, vec3(0.2126, 0.7152, 0.0722)); return sqrt(l / (1.0 + l)); }
void main() {
  vec3 c = texture(src, q).rgb; float nw = T(texture(src, q + e * vec2(-1.0)).rgb), ne = T(texture(src, q + e * vec2(1.0, -1.0)).rgb), sw = T(texture(src, q + e * vec2(-1.0, 1.0)).rgb), se = T(texture(src, q + e).rgb), m = T(c);
  float low = min(m, min(min(nw, ne), min(sw, se))), high = max(m, max(max(nw, ne), max(sw, se))), edge = smoothstep(0.06, 0.16, (high - low) / (high + 0.05));
  if (edge > 0.0) { vec2 g = vec2(-((nw + ne) - (sw + se)), (nw + sw) - (ne + se)); g = clamp(g / (min(abs(g.x), abs(g.y)) + max((nw + ne + sw + se) * 0.03, 0.008)), -7.0, 7.0) * e;
    vec3 n2 = 0.5 * (texture(src, q - g / 6.0).rgb + texture(src, q + g / 6.0).rgb), n4 = n2 * 0.5 + 0.25 * (texture(src, q - g * 0.5).rgb + texture(src, q + g * 0.5).rgb); float t = T(n4); c = mix(c, t < low || t > high ? n2 : n4, edge); }
  c = mix(c, texture(bloom, q).rgb, 0.045); vec2 v = q - 0.5; c *= 1.0 - 0.32 * dot(v, v); c = aces(c * 0.88); float l = dot(c, vec3(0.2126, 0.7152, 0.0722)); c = max(mix(vec3(l), c, 1.10), 0.0);
  c = mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, vec3(lessThan(c, vec3(0.0031308)))); c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy + seed, vec2(0.06711056, 0.00583715)))) - 0.5) * 0.006; o = vec4(c, 1.0); }`;

// Sunlight in the air. SHAFT walks each view ray at half size, through the shadow maps and the mist, and adds up what the mist hides and how much light it sends back,
// in sun and in shade. BEAMS smooths that without crossing edges and lays it over the scene. A ray of light is a lit stretch of mist beside a shaded one.
const RAY = `uniform highp sampler2D depth; uniform vec3 eye, f, r, u, sun; uniform vec2 lens;
float metres(vec2 at) { float d = texture(depth, at).x; return d >= 1.0 ? 1e5 : lens.x / (d * 2.0 - 1.0 + lens.y); }`;
const SHAFT = V + 'precision highp sampler2DArrayShadow;' + METAL + RAY + `in vec2 q; out vec4 o; uniform highp sampler2DArrayShadow shade; uniform mat4 cast0, cast1; uniform vec4 fog, mist;      // fog: steps, reach, time, shadow reach. mist: centre x, floor, centre z, radius
float hash(vec3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
float noise(vec3 p) { vec3 i = floor(p), k = fract(p); k = k * k * (3.0 - 2.0 * k); vec2 e = vec2(0.0, 1.0);
  return mix(mix(mix(hash(i), hash(i + e.yxx), k.x), mix(hash(i + e.xyx), hash(i + e.yyx), k.x), k.y), mix(mix(hash(i + e.xxy), hash(i + e.yxy), k.x), mix(hash(i + e.xyy), hash(i + e.yyy), k.x), k.y), k.z); }
void main() {
  vec2 p = q * 2.0 - 1.0; vec3 D = f + r * p.x + u * p.y; float len = length(D), z = metres(q); vec3 dir = D / len; float far = min(z * len, fog.y), n = fog.x, T = 1.0, lit = 0.0, dim = 0.0, thin = 0.0, t0 = 0.0;
  ivec2 c = ivec2(gl_FragCoord.xy) & 3; float j = (float((c.x * 5 + c.y * 3 + (c.x ^ c.y) * 6) & 15) + 0.5) / 16.0;      // sixteen offsets in every 4 by 4 block, which BEAMS then averages away
  for (int i = 0; i < 40; i++) {
    if (float(i) >= n) break; float x1 = (float(i) + 1.0) / n, t1 = far * x1 * (0.35 + 0.65 * x1), st = t1 - t0, t = t0 + st * j; t0 = t1; vec3 w = eye + dir * t; float v = 1.0;
    if (t < fog.w) { vec3 a = (cast0 * vec4(w, 1.0)).xyz, b = (cast1 * vec4(w, 1.0)).xyz, e = abs(a - 0.5); v = max(e.x, max(e.y, e.z)) < 0.49 ? texture(shade, vec4(a.xy, 0.0, a.z)) : all(lessThan(abs(b - 0.5), vec3(0.5))) ? texture(shade, vec4(b.xy, 1.0, b.z)) : 1.0; v = mix(v, 1.0, smoothstep(fog.w * 0.8, fog.w, t)); }
    // Thin air everywhere shows a beam only faintly. The mist pools in one hollow, lies low, drifts, and swallows the far end of each ray
    thin += v * exp(-max(w.y, 0.0) / 7.0) * exp(-t / 46.0) * st;
    float h = w.y - mist.y, pool = mist.w > 0.0 ? (1.0 - smoothstep(0.4, 1.0, distance(w.xz, mist.xz) / mist.w)) * (1.0 - smoothstep(1.0, 8.0, h)) * step(-4.0, h) : 0.0;
    if (pool > 0.0) { float k = 0.016 * pool * (0.55 + 0.9 * noise(vec3(w.xz * 0.16, w.y * 0.35) + vec3(fog.z * 0.07, fog.z * 0.05, -fog.z * 0.03))), a = 1.0 - exp(-k * st); lit += T * a * v; dim += T * a; T *= 1.0 - a; }
  }
  o = vec4(lit + thin * 0.007, dim, T, z);
}`;
const BEAMS = V + METAL + RAY + `in vec2 q; out vec4 o; uniform sampler2D src, sky; uniform vec2 e; uniform float power;
void main() {
  float z = min(metres(q), 400.0), w = 0.0; vec3 s = vec3(0.0); vec2 at = (floor(q / e - 0.5) + 0.5) * e;
  for (int y = -1; y <= 2; y++) for (int x = -1; x <= 2; x++) { vec4 t = textureLod(src, at + vec2(x, y) * e, 0.0); float k = 1.0 / (0.03 + abs(min(t.a, 400.0) - z) / z); s += t.rgb * k; w += k; }
  s /= w; vec2 p = q * 2.0 - 1.0; vec3 dir = normalize(f + r * p.x + u * p.y); float mu = dot(dir, sun), g = 0.45, ph = 0.5 * (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * mu, 1.5);
  vec3 around = textureLod(sky, vec2(fract(atan(dir.x, -dir.z) / 6.28318), 0.47), 6.0).rgb;
  o = vec4((vec3(1.0, 0.90, 0.72) * 1.9 * ph * s.x + around * 0.22 * s.y) * power, mix(1.0, s.z, saturate(power)));
}`;

// A wide aperture: sharp at one distance, and everything else spread into discs that grow with how far off it is.
// A sample only counts if its own disc reaches this pixel, so what is in focus never smears onto what is behind it.
const LENS = V + METAL + RAY + `in vec2 q; out vec4 o; uniform sampler2D src; uniform vec2 e; uniform vec4 focus;      // focus: distance in metres, largest disc in pixels, aperture in pixels, samples
float disc(vec2 at) { float z = metres(at); return min(focus.z * max(abs(z - focus.x) - 0.1 * focus.x, 0.0) / z, focus.y); }
void main() {
  vec3 c = textureLod(src, q, 0.0).rgb; float r = disc(q); if (r < 0.6) { o = vec4(c, 1.0); return; }
  float w = 1.0, n = focus.w, a = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) * 6.2832;
  for (int i = 0; i < 48; i++) { if (float(i) >= n) break; float k = sqrt((float(i) + 0.5) / n) * r, t = float(i) * 2.39996 + a; vec2 at = q + vec2(cos(t), sin(t)) * k * e; float m = smoothstep(k - 1.0, k + 1.0, disc(at)); c += min(textureLod(src, at, 0.0).rgb, 12.0) * m; w += m; }
  o = vec4(c / w, 1.0);
}`;

export const QUALITY = [{ scale: 0.6, shadow: 1024, reach: [9, 34], soft: 0, samples: 0, bloom: 3, shafts: 0, mirror: 0, lens: 0, steps: 0, town: 0 }, { scale: 0.8, shadow: 1536, reach: [11, 48], soft: 5, samples: 2, bloom: 4, shafts: 16, mirror: 0.5, lens: 20, steps: 8, town: 2 }, { scale: 1, shadow: 2048, reach: [12, 60], soft: 9, samples: 4, bloom: 5, shafts: 32, mirror: 0.5, lens: 40, steps: 14, town: 1 }];

export class Renderer {
  constructor(canvas) {
    const gl = this.gl = canvas.getContext('webgl2', { antialias: false, alpha: false, depth: false, stencil: false, powerPreference: 'high-performance' });
    if (!gl) throw new Error('This browser has no WebGL 2.'); this.canvas = canvas;
    if (!gl.getExtension('EXT_color_buffer_float') && !gl.getExtension('EXT_color_buffer_half_float')) throw new Error('This graphics card cannot draw in high dynamic range.');
    this.aniso = gl.getExtension('EXT_texture_filter_anisotropic'); this.slow = /SwiftShader|llvmpipe|Software/i.test(gl.getParameter(gl.getExtension('WEBGL_debug_renderer_info')?.UNMASKED_RENDERER_WEBGL ?? gl.RENDERER));
    const l = Math.hypot(...SUN); this.sun = SUN.map(x => x / l); this.meshes = new Map(); this.mats = []; this.images = new Map(); this.drawings = new Map(); this.quality = 2; this.zoom = 1; this.stats = {}; this.fx = { shafts: 1, wear: 1, relief: 1, town: 1, mirror: 1, depth: 1, focus: 1, eye: null };      // strengths, so one effect can be turned down or off
    // Programs compile side by side while the sky is painted
    const make = (k, d = '') => { const defs = (SKINNED.has(k) ? '#define SKIN\n' : '') + (k === 'foliage' ? '#define SWAY\n#define LEAFY\n' : '') + d; return compile(gl, vertex(defs), V + 'precision highp sampler2DArray;\n' + defs + COMMON + FRAGMENTS[k], k); };
    this.pending = Object.fromEntries(LOOKS.map(k => [k, make(k)])); this.pending.skin = make('person', '#define SKINTONE\n');
    for (const [k, d] of [['cast', ''], ['castSkin', '#define SKIN\n'], ['castLeaf', '#define SWAY\n#define LEAFY\n']]) this.pending[k] = compile(gl, shadowVertex(d), shadowFragment(d), k);
    for (const [k, f] of [['back', SKYF], ['down', DOWN], ['up', UP], ['tone', TONE], ['shaft', SHAFT], ['beams', BEAMS], ['lens', LENS]]) this.pending[k] = compile(gl, FULL, f, k);
    this.instances = gl.createBuffer(); this.boneTex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, this.boneTex); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA32F, 768, 16); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
    this.white = this.solid(255, 255, 255, 255); this.flatN = this.solid(128, 128, 255, 255);
  }
  solid(...c) { const gl = this.gl, t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(c)); return t; }
  prepare(small) { const gl = this.gl, f = forge(gl, this.sun, small); Object.assign(this, f); this.prog = Object.fromEntries(Object.entries(this.pending).map(([k, c]) => [k, finish(gl, c)])); gl.bindFramebuffer(gl.FRAMEBUFFER, null); }

  // MARK: What Swift sends once
  begin(id, n) { this.meshes.set(id, { id, n, parts: [], vaos: [], buf: {} }); }
  source(id, slot, mem, p, stride) {
    const gl = this.gl, m = this.meshes.get(id), n = m.n; let a;
    if (slot === 0) { a = new Float32Array(n * 3); const s = new Float32Array(mem, 0), lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9]; for (let i = 0, o = p / 4, k = stride / 4; i < n; i++, o += k) for (let c = 0; c < 3; c++) { const v = a[i * 3 + c] = s[o + c]; if (v < lo[c]) lo[c] = v; if (v > hi[c]) hi[c] = v; }
      m.mid = lo.map((v, c) => (v + hi[c]) / 2); m.r = Math.hypot(...lo.map((v, c) => hi[c] - v)) / 2; }
    else if (slot === 1) { a = new Int8Array(n * 4); const s = new Float32Array(mem, 0); for (let i = 0, o = p / 4, k = stride / 4; i < n; i++, o += k) { a[i * 4] = s[o] * 127; a[i * 4 + 1] = s[o + 1] * 127; a[i * 4 + 2] = s[o + 2] * 127; } }
    else if (slot === 2) { a = new Uint16Array(n * 4); const s = new Float32Array(mem, 0); for (let i = 0, o = p / 4, k = stride / 4; i < n; i++, o += k) for (let c = 0; c < 4; c++) a[i * 4 + c] = Math.min(1, Math.sqrt(Math.max(0, s[o + c]) / 4)) * 65535; }
    else if (slot === 3) { a = new Float32Array(n * 2); const s = new Float32Array(mem, 0); for (let i = 0, o = p / 4, k = stride / 4; i < n; i++, o += k) { a[i * 2] = s[o]; a[i * 2 + 1] = s[o + 1]; } }
    else if (slot === 4) { a = new Uint8Array(n * 4); const s = new Float32Array(mem, 0); for (let i = 0, o = p / 4, k = stride / 4; i < n; i++, o += k) for (let c = 0; c < 4; c++) a[i * 4 + c] = Math.round(s[o + c] * 255); }
    else { a = new Uint8Array(n * 4); const s = new Uint16Array(mem, 0); for (let i = 0, o = p / 2, k = stride / 2; i < n; i++, o += k) for (let c = 0; c < 4; c++) a[i * 4 + c] = s[o + c]; }
    if (!m.buf[slot]) m.buf[slot] = gl.createBuffer(); gl.bindVertexArray(null); gl.bindBuffer(gl.ARRAY_BUFFER, m.buf[slot]); gl.bufferData(gl.ARRAY_BUFFER, a, gl.STATIC_DRAW); m.vaos = [];
  }
  element(id, i, mem, p, count) { const gl = this.gl, m = this.meshes.get(id), short = m.n < 65536, s = new Uint32Array(mem, p, count), b = gl.createBuffer(); gl.bindVertexArray(null); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, b); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, short ? new Uint16Array(s) : s, gl.STATIC_DRAW); m.parts[i] = { b, count, type: short ? gl.UNSIGNED_SHORT : gl.UNSIGNED_INT }; }
  free(id) { const gl = this.gl, m = this.meshes.get(id); if (!m) return; for (const b of Object.values(m.buf)) gl.deleteBuffer(b); for (const p of m.parts) p && gl.deleteBuffer(p.b); for (const v of m.vaos) v && gl.deleteVertexArray(v); this.meshes.delete(id); }
  vao(m, i) {
    if (m.vaos[i]) return m.vaos[i]; const gl = this.gl, v = m.vaos[i] = gl.createVertexArray(); gl.bindVertexArray(v);
    const at = (slot, size, type, norm) => { if (!m.buf[slot]) return; gl.bindBuffer(gl.ARRAY_BUFFER, m.buf[slot]); gl.enableVertexAttribArray(slot); gl.vertexAttribPointer(slot, size, type, norm, 0, 0); };
    at(0, 3, gl.FLOAT, false); at(1, 3, gl.BYTE, true); if (m.buf[1]) { gl.bindBuffer(gl.ARRAY_BUFFER, m.buf[1]); gl.vertexAttribPointer(1, 3, gl.BYTE, true, 4, 0); } at(2, 4, gl.UNSIGNED_SHORT, true); at(3, 2, gl.FLOAT, false); at(4, 4, gl.UNSIGNED_BYTE, true);
    if (m.buf[5]) { gl.bindBuffer(gl.ARRAY_BUFFER, m.buf[5]); gl.enableVertexAttribArray(5); gl.vertexAttribIPointer(5, 4, gl.UNSIGNED_BYTE, 0, 0); }
    for (let k = 6; k < 10; k++) { gl.enableVertexAttribArray(k); gl.vertexAttribDivisor(k, 1); } gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, m.parts[i].b); return v;
  }
  image(name, bitmap, color) { const gl = this.gl, t = gl.createTexture(); this.upload(t, bitmap, color, gl.REPEAT); this.images.set(name, t); }
  upload(t, src, color, wrap) { const gl = this.gl; gl.bindTexture(gl.TEXTURE_2D, t); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false); gl.texImage2D(gl.TEXTURE_2D, 0, color ? gl.SRGB8_ALPHA8 : gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, src); gl.generateMipmap(gl.TEXTURE_2D); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, wrap); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, wrap); if (this.aniso) gl.texParameterf(gl.TEXTURE_2D, this.aniso.TEXTURE_MAX_ANISOTROPY_EXT, 8); }
  material(id, v, maps) {
    const [text, bumps] = maps.split('|'), look = LOOKS[v[0]], lin = c => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4, gl = this.gl;
    const m = this.mats[id] = { id, look, tint: [lin(v[1]), lin(v[2]), lin(v[3]), v[4]], feel: [v[5], v[6], v[7], 0], extra: [v[11], v[12], v[15], this.mats[id]?.extra[3] ?? 4], add: v[8] > 0, write: v[9] > 0, both: v[10] > 0, map: null, bumps: null };
    m.prog = look === 'person' && text.startsWith('skin') ? 'skin' : look; m.cast = SKINNED.has(look) ? 'castSkin' : look === 'foliage' ? 'castLeaf' : 'cast'; if (look === 'flat' && m.add) m.extra[2] = 1;
    if (look === 'sign') { const c = document.createElement('canvas'); c.width = 1024; c.height = 96; const x = c.getContext('2d'); x.font = '900 86px ui-rounded, "SF Pro Rounded", "Arial Rounded MT Bold", Nunito, system-ui, sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle'; const w = x.measureText(text).width; x.translate(512, 52); x.scale(Math.min(1000 / w, 1.5), 1); x.fillStyle = '#fff'; x.fillText(text, 0, 0); m.map = gl.createTexture(); this.upload(m.map, c, true, gl.CLAMP_TO_EDGE); }
    else if (v[13] > 0) { m.map = gl.createTexture(); this.upload(m.map, this.drawings.get(v[13]), true, gl.CLAMP_TO_EDGE); }
    else if (text) m.map = this.images.get(text);
    if (bumps?.startsWith('#')) { m.bumps = gl.createTexture(); this.upload(m.bumps, this.drawings.get(+bumps.slice(1)), false, gl.CLAMP_TO_EDGE); }      // the ground's second painting: what kind of ground lies where
    else if (bumps) { m.bumps = this.images.get(bumps); m.feel[3] = v[14]; }
    m.clear = m.tint[3] < 0.999 || m.add || !m.write || look === 'soak';
  }

  /// Two sets of six small pictures of the surroundings: one being shown, one being painted.
  surround() {
    const gl = this.gl, side = 128, cube = () => { const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_CUBE_MAP, t); gl.texStorage2D(gl.TEXTURE_CUBE_MAP, 8, gl.RGBA16F, side, side); gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); return t; }, d = gl.createRenderbuffer(), f = gl.createFramebuffer();
    gl.bindRenderbuffer(gl.RENDERBUFFER, d); gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, side, side); gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, d); return { front: cube(), back: cube(), f, side, face: 0, at: null, seen: null };
  }

  // MARK: Every frame
  resize() {
    const gl = this.gl, q = QUALITY[this.quality], dpr = Math.min(devicePixelRatio || 1, 2), W = Math.max(1, Math.round(this.canvas.clientWidth * dpr)), H = Math.max(1, Math.round(this.canvas.clientHeight * dpr));
    const s = q.scale * this.zoom, w = Math.max(2, Math.round(W * s)), h = Math.max(2, Math.round(H * s)), key = `${W} ${H} ${w} ${h} ${this.quality}`; if (key === this.key) return; this.key = key; if (this.canvas.width !== W || this.canvas.height !== H) { this.canvas.width = W; this.canvas.height = H; }
    const t = this.targets; if (t) { gl.deleteFramebuffer(t.scene); gl.deleteRenderbuffer(t.color); gl.deleteRenderbuffer(t.depth); for (const l of [t.flat, t.far, t.air, t.lens, ...t.chain, ...(t.mirror ? [t.mirror] : [])]) { gl.deleteFramebuffer(l.f); gl.deleteTexture(l.t); } if (t.mirror) gl.deleteRenderbuffer(t.mirror.d); }
    const layer = (w, h, f) => { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texStorage2D(gl.TEXTURE_2D, 1, f, w, h); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE); const b = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, b); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); return { t, f: b, w, h }; };
    const F = gl.RGBA16F, max = Math.min(q.samples, gl.getInternalformatParameter(gl.RENDERBUFFER, F, gl.SAMPLES)[0] ?? 0), scene = gl.createFramebuffer(), color = gl.createRenderbuffer(), depth = gl.createRenderbuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, scene); gl.bindRenderbuffer(gl.RENDERBUFFER, color); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, max, F, w, h); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, color);
    gl.bindRenderbuffer(gl.RENDERBUFFER, depth); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, max, gl.DEPTH_COMPONENT32F, w, h); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, depth);
    const chain = []; for (let i = 0, a = w, b = h; i < q.bloom; i++) { a = Math.max(2, a >> 1); b = Math.max(2, b >> 1); chain.push(layer(a, b, F)); }
    // The scene's depth, copied to where shaders can read it
    const far = { t: gl.createTexture(), f: gl.createFramebuffer(), w, h }; gl.bindTexture(gl.TEXTURE_2D, far.t); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT32F, w, h); for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.NEAREST], [gl.TEXTURE_MAG_FILTER, gl.NEAREST], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
    gl.bindFramebuffer(gl.FRAMEBUFFER, far.f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, far.t, 0); gl.drawBuffers([gl.NONE]); gl.readBuffer(gl.NONE);
    this.targets = { scene, color, depth, flat: layer(w, h, F), far, air: layer(Math.max(2, w >> 1), Math.max(2, h >> 1), F), lens: layer(w, h, F), chain, w, h };
    // The world upside down, for water to show. Smaller than the screen: ripples hide the difference
    if (q.mirror > 0) { const m = this.targets.mirror = layer(Math.max(2, Math.round(w * q.mirror)), Math.max(2, Math.round(h * q.mirror)), F); m.d = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, m.d); gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, m.w, m.h); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, m.d); }
    if (this.shadowSize !== q.shadow) { this.shadowSize = q.shadow; if (this.shadow) gl.deleteTexture(this.shadow); this.shadow = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D_ARRAY, this.shadow); gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 1, gl.DEPTH_COMPONENT32F, q.shadow, q.shadow, 2);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE], [gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL]]) gl.texParameteri(gl.TEXTURE_2D_ARRAY, k, v); this.shadowFBO ??= gl.createFramebuffer(); }
  }
  /// ints: mesh, part, material, flags, bone row, order. floats: 3x4 matrix, opacity.
  draw(n, ints, floats, bones, cam, time) {
    const gl = this.gl; this.resize(); const T = this.targets, Q = QUALITY[this.quality]; let [px, py, pz, x, y, z, w, fov, near] = cam;
    let R = [1 - 2 * (y * y + z * z), 2 * (x * y + w * z), 2 * (x * z - w * y)], U = [2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x)], B = [2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y)];
    if (this.fx.eye) { const e = this.fx.eye; [px, py, pz] = e; B = norm([e[0] - e[3], e[1] - e[4], e[2] - e[5]]); R = norm(cross([0, 1, 0], B)); U = cross(B, R); if (e[6]) fov = e[6]; }      // for captures: hold the camera at one point, looking at another
    const k = 1 / Math.tan(fov * Math.PI / 360), a = T.w / T.h, far = 3000, zz = (far + near) / (near - far), zt = 2 * far * near / (near - far), dot = v => -(v[0] * px + v[1] * py + v[2] * pz);
    const view = [R[0], U[0], B[0], 0, R[1], U[1], B[1], 0, R[2], U[2], B[2], 0, dot(R), dot(U), dot(B), 1], proj = [k / a, 0, 0, 0, 0, k, 0, 0, 0, 0, zz, -1, 0, 0, zt, 0], vp = mul(proj, view);
    if (bones.length) { gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.boneTex); const rows = Math.ceil(bones.length / 4 / 768), pad = (this.pad ??= new Float32Array(768 * 4 * 16)); pad.set(bones); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, 768, Math.min(rows, 16), gl.RGBA, gl.FLOAT, pad); }

    // Two shadow maps, each a box around part of the view, moved in whole texels so edges do not crawl
    const s = this.sun, sx = norm([s[2], 0, -s[0]]), sy = cross(s, sx), boxes = Q.reach.map((r, i) => {
      const ahead = i ? r * 0.72 : r * 0.62, c = [px - B[0] * ahead, py - B[1] * ahead, pz - B[2] * ahead], step = 2 * r / Q.shadow, u = Math.round(d3(c, sx) / step) * step, v = Math.round(d3(c, sy) / step) * step, d = d3(c, s), D = 160;
      const m = [sx[0] / r, sy[0] / r, -s[0] / D, 0, sx[1] / r, sy[1] / r, -s[1] / D, 0, sx[2] / r, sy[2] / r, -s[2] / D, 0, -u / r, -v / r, d / D, 1]; return { m, u, v, r }; });
    const planes = frustum(vp);

    // Sort into batches. A batch is one mesh part in one material; its instances share a draw call.
    const main = new Map(), casts = [new Map(), new Map()], clear = [];
    const add = (map, key, mesh, part, mat, i, dist) => { let b = map.get(key); if (!b) map.set(key, b = { mesh, part, mat, list: [], dist }); b.list.push(i); if (dist < b.dist) b.dist = dist; };
    /// The ball an instance fits in: centre and radius
    const ball = i => { const o = i * 6, f = i * 13; if (ints[o + 4] >= 0) return [floats[f + 3], floats[f + 7] + 0.9, floats[f + 11], 1.8]; const mesh = this.meshes.get(ints[o]), m = mesh.mid;
      return [floats[f] * m[0] + floats[f + 1] * m[1] + floats[f + 2] * m[2] + floats[f + 3], floats[f + 4] * m[0] + floats[f + 5] * m[1] + floats[f + 6] * m[2] + floats[f + 7], floats[f + 8] * m[0] + floats[f + 9] * m[1] + floats[f + 10] * m[2] + floats[f + 11],
        mesh.r * Math.sqrt(Math.max(floats[f] ** 2 + floats[f + 4] ** 2 + floats[f + 8] ** 2, floats[f + 1] ** 2 + floats[f + 5] ** 2 + floats[f + 9] ** 2, floats[f + 2] ** 2 + floats[f + 6] ** 2 + floats[f + 10] ** 2))]; };
    for (let i = 0; i < n; i++) {
      const o = i * 6, f = i * 13, mesh = this.meshes.get(ints[o]), part = ints[o + 1], mat = this.mats[ints[o + 2]]; if (!mesh?.parts[part] || !mat) continue;
      const [cx, cy, cz, r] = ball(i);
      const key = ints[o] * 262144 + part * 65536 + mat.id, dist = Math.hypot(cx - px, cy - py, cz - pz) - r;
      if ((ints[o + 3] & 1) && !mat.clear && dist < Q.reach[1] * 2.4) for (let c = 0; c < 2; c++) { const b = boxes[c]; if (Math.abs(cx * sx[0] + cy * sx[1] + cz * sx[2] - b.u) < b.r + r && Math.abs(cx * sy[0] + cy * sy[1] + cz * sy[2] - b.v) < b.r + r && (c || dist < b.r * 1.7)) add(casts[c], key, mesh, part, mat, i, dist); }
      if (planes.some(p => p[0] * cx + p[1] * cy + p[2] * cz + p[3] < -r)) continue;
      if (mat.clear || floats[f + 12] < 0.999) clear.push({ mesh, part, mat, list: [i], dist, order: ints[o + 5] }); else add(main, key, mesh, part, mat, i, dist);
    }
    const front = [...main.values()].sort((a, b) => a.dist - b.dist); clear.sort((a, b) => a.order - b.order || b.dist - a.dist);
    // Water shows the world upside down. One stretch of water a frame gets a true mirror image: everything solid above it, drawn again from under the surface
    const level = cam[14], kind = cam[15], wet = !!T.mirror && this.fx.mirror > 0 && kind > 0 && (kind === 2 || front.some(b => b.mat.look === 'sea')), under = new Map(), mvp = wet ? mul(vp, [1, 0, 0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 0, 2 * level, 0, 1]) : null;
    if (wet) { const cutoff = frustum(mvp), ey = 2 * level - py;
      for (let i = 0; i < n; i++) { const o = i * 6, f = i * 13, mesh = this.meshes.get(ints[o]), part = ints[o + 1], mat = this.mats[ints[o + 2]]; if (!mesh?.parts[part] || !mat || mat.clear || mat.look === 'sea' || floats[f + 12] < 0.999) continue;
        const [cx, cy, cz, r] = ball(i), dist = Math.hypot(cx - px, cy - ey, cz - pz) - r; if (cy + r < level || dist > 240 || cutoff.some(p => p[0] * cx + p[1] * cy + p[2] * cz + p[3] < -r)) continue;
        add(under, ints[o] * 262144 + part * 65536 + mat.id, mesh, part, mat, i, dist); } }
    const below = [...under.values()].sort((a, b) => a.dist - b.dist);
    // The town as polished things reflect it: six views from where the camera is, one a frame, without people or anything held. Each finished set replaces the last
    const live = Q.town > 0 && this.fx.town > 0, P = this.probe ??= this.surround(), around = new Map(); let face = -1, fvp = null;
    if (live && (this.turn = (this.turn ?? 0) + 1) % Q.town === 0) {
      face = P.face; if (face === 0) P.at = [px, py, pz]; const [qx, qy, qz] = P.at, [F, up] = FACES[face], fr = cross(F, up), d = v => -(v[0] * qx + v[1] * qy + v[2] * qz), g = F.map(v => -v);
      fvp = mul([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, (400 + 0.1) / (0.1 - 400), -1, 0, 0, 80 / (0.1 - 400), 0], [fr[0], up[0], g[0], 0, fr[1], up[1], g[1], 0, fr[2], up[2], g[2], 0, d(fr), d(up), d(g), 1]); const edges = frustum(fvp);
      for (let i = 0; i < n; i++) { const o = i * 6, mesh = this.meshes.get(ints[o]), part = ints[o + 1], mat = this.mats[ints[o + 2]]; if (!mesh?.parts[part] || !mat || mat.clear || SKINNED.has(mat.look) || floats[i * 13 + 12] < 0.999) continue;
        const [cx, cy, cz, r] = ball(i), dist = Math.hypot(cx - qx, cy - qy, cz - qz); if (dist - r > 130 || dist < 1.3 && r < 1.3 || r < (dist - r) * 0.02 || edges.some(p => p[0] * cx + p[1] * cy + p[2] * cz + p[3] < -r)) continue;
        add(around, ints[o] * 262144 + part * 65536 + mat.id, mesh, part, mat, i, dist - r); }
    }
    const scenery = [...around.values()].sort((a, b) => a.dist - b.dist);
    const groups = [...casts.map(m => [...m.values()].sort((a, b) => (a.mat.cast < b.mat.cast ? -1 : a.mat.cast > b.mat.cast ? 1 : 0))), front, clear, below, scenery]; let count = 0; for (const g of groups) for (const b of g) count += b.list.length;
    if (!this.inst || this.inst.length < count * 16) this.inst = new Float32Array(Math.max(4096, count * 2) * 16); const I = this.inst; let at = 0;
    for (const g of groups) for (const b of g) { b.at = at; for (const i of b.list) { const f = i * 13, o = at * 16; for (let c = 0; c < 13; c++) I[o + c] = floats[f + c]; I[o + 13] = ints[i * 6 + 4]; at++; } }
    gl.bindBuffer(gl.ARRAY_BUFFER, this.instances); gl.bufferData(gl.ARRAY_BUFFER, I.subarray(0, Math.max(16, at * 16)), gl.STREAM_DRAW);
    let calls = 0, tris = 0;
    const go = b => { gl.bindVertexArray(this.vao(b.mesh, b.part)); gl.bindBuffer(gl.ARRAY_BUFFER, this.instances); for (let c = 0; c < 4; c++) gl.vertexAttribPointer(6 + c, 4, gl.FLOAT, false, 64, b.at * 64 + c * 16); const p = b.mesh.parts[b.part]; gl.drawElementsInstanced(gl.TRIANGLES, p.count, p.type, 0, b.list.length); calls++; tris += p.count / 3 * b.list.length; };
    const tex = (unit, target, t) => { gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(target, t); };

    gl.enable(gl.DEPTH_TEST); gl.depthMask(true); gl.depthFunc(gl.LEQUAL); gl.disable(gl.BLEND); gl.enable(gl.CULL_FACE); gl.cullFace(gl.BACK);
    tex(7, gl.TEXTURE_2D_ARRAY, null); gl.bindFramebuffer(gl.FRAMEBUFFER, this.shadowFBO); gl.viewport(0, 0, Q.shadow, Q.shadow); gl.enable(gl.POLYGON_OFFSET_FILL); gl.polygonOffset(1.5, 3); tex(0, gl.TEXTURE_2D, this.boneTex);
    for (let c = 0; c < 2; c++) {
      gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, this.shadow, 0, c); gl.clear(gl.DEPTH_BUFFER_BIT); let on = '';
      for (const b of groups[c]) { if (b.mat.cast !== on) { on = b.mat.cast; const p = this.prog[on]; gl.useProgram(p.p); gl.uniformMatrix4fv(p.u.viewProj, false, boxes[c].m); gl.uniform1f(p.u.time, time); gl.uniform1i(p.u.bones, 0); } b.mat.both ? gl.disable(gl.CULL_FACE) : gl.enable(gl.CULL_FACE); go(b); }
    }
    gl.disable(gl.POLYGON_OFFSET_FILL);

    tex(1, gl.TEXTURE_2D, this.sky); tex(2, gl.TEXTURE_2D, this.light); tex(3, gl.TEXTURE_2D_ARRAY, this.detail); tex(9, gl.TEXTURE_2D_ARRAY, this.hues); tex(10, gl.TEXTURE_2D_ARRAY, this.traits); tex(11, gl.TEXTURE_2D, this.glossy); tex(4, gl.TEXTURE_2D_ARRAY, this.shadow); const half = m => mul([0.5, 0, 0, 0, 0, 0.5, 0, 0, 0, 0, 0.5, 0, 0.5, 0.5, 0.5, 1], m), c0 = half(boxes[0].m), c1 = half(boxes[1].m), ready = new Set(); let on = null, last = null, shot = { vp, y: py, cut: -1e9, kind: wet ? kind : 0 };
    const use = m => {
      if (on !== m.prog) { on = m.prog; const { p, u } = this.prog[on]; gl.useProgram(p); if (!ready.has(on)) { ready.add(on); gl.uniformMatrix4fv(u.viewProj, false, shot.vp); gl.uniform1f(u.time, time); gl.uniform3f(u.eye, shot.x ?? px, shot.y, shot.z ?? pz); gl.uniform4f(u.centre, ...(P.seen ?? [0, 0, 0]), live && P.seen && !shot.blind ? this.fx.town : 0); gl.uniform1f(u.cut, shot.cut); gl.uniform1f(u.hazy, this.fx.depth); gl.uniform4f(u.glassy, level, shot.kind, 1 / T.w, 1 / T.h); gl.uniform3f(u.sun, ...s); gl.uniformMatrix4fv(u.cast0, false, c0); gl.uniformMatrix4fv(u.cast1, false, c1); gl.uniform3f(u.reachOf, Q.reach[0], Q.reach[1] * 1.6, 0); gl.uniform1i(u.soft, Q.soft); gl.uniform1f(u.wear, this.fx.wear); gl.uniform1f(u.depths, this.fx.relief); gl.uniform1f(u.steps, shot.cut < -1e8 && this.fx.relief > 0 ? Q.steps : 0); for (const [k, i] of [['bones', 0], ['sky', 1], ['light', 2], ['detail', 3], ['shade', 4], ['map', 5], ['bumps', 6], ['mirror', 8], ['hues', 9], ['traits', 10], ['glossy', 11], ['town', 12]]) gl.uniform1i(u[k], i); } }
      if (last !== m) { last = m; const u = this.prog[on].u; gl.uniform4f(u.tint, ...m.tint); gl.uniform4f(u.feel, ...m.feel); gl.uniform4f(u.extra, ...m.extra); if (u.map) tex(5, gl.TEXTURE_2D, m.map ?? this.white); if (u.bumps) tex(6, gl.TEXTURE_2D, m.bumps ?? this.flatN); m.both ? gl.disable(gl.CULL_FACE) : gl.enable(gl.CULL_FACE); }
    };
    tex(12, gl.TEXTURE_CUBE_MAP, P.front);
    if (face >= 0) {
      const main = shot; shot = { vp: fvp, y: P.at[1], x: P.at[0], z: P.at[2], cut: -1e7, kind: 0, blind: true }; tex(8, gl.TEXTURE_2D, this.white); gl.bindFramebuffer(gl.FRAMEBUFFER, P.f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_CUBE_MAP_POSITIVE_X + face, P.back, 0); gl.viewport(0, 0, P.side, P.side); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      for (const b of scenery) { use(b.mat); go(b); } shot = main; ready.clear(); on = last = null;
      if ((P.face = (face + 1) % 6) === 0) { [P.front, P.back] = [P.back, P.front]; P.seen = P.at; tex(12, gl.TEXTURE_CUBE_MAP, P.front); gl.generateMipmap(gl.TEXTURE_CUBE_MAP); }
    }
    if (wet) { // mirrored, so every triangle winds the other way
      const main = shot; shot = { vp: mvp, y: 2 * level - py, cut: level - 0.03, kind: 0 }; tex(8, gl.TEXTURE_2D, this.white); gl.bindFramebuffer(gl.FRAMEBUFFER, T.mirror.f); gl.viewport(0, 0, T.mirror.w, T.mirror.h); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.frontFace(gl.CW); for (const b of below) { use(b.mat); go(b); } gl.frontFace(gl.CCW); shot = main; ready.clear(); on = last = null;
    }
    tex(8, gl.TEXTURE_2D, wet ? T.mirror.t : this.white); gl.bindFramebuffer(gl.FRAMEBUFFER, T.scene); gl.viewport(0, 0, T.w, T.h); gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    for (const b of front) { use(b.mat); go(b); }
    // Sky behind everything solid, then whatever you can see through
    gl.depthMask(false); gl.disable(gl.CULL_FACE); gl.bindVertexArray(this.vaoEmpty ??= gl.createVertexArray()); const bk = this.prog.back; gl.useProgram(bk.p); gl.uniform1i(bk.u.sky, 1); gl.uniform3f(bk.u.f, -B[0], -B[1], -B[2]); gl.uniform3f(bk.u.r, R[0] * a / k, R[1] * a / k, R[2] * a / k); gl.uniform3f(bk.u.u, U[0] / k, U[1] / k, U[2] / k); gl.uniform3f(bk.u.sun, ...s); gl.drawArrays(gl.TRIANGLES, 0, 3); on = last = null;
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); for (const b of clear) { use(b.mat); gl.depthMask(b.mat.write && !b.mat.add && b.mat.look !== 'flat'); go(b); }
    gl.disable(gl.BLEND); gl.disable(gl.DEPTH_TEST); gl.disable(gl.CULL_FACE); gl.depthMask(true);
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, T.scene); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, T.flat.f); gl.blitFramebuffer(0, 0, T.w, T.h, 0, 0, T.w, T.h, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    const beams = Q.shafts > 0 && this.fx.shafts > 0, focus = Q.lens > 0 && this.fx.focus > 0 ? cam[9] : 0; if (beams || focus > 0) { gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, T.far.f); gl.blitFramebuffer(0, 0, T.w, T.h, 0, 0, T.w, T.h, gl.DEPTH_BUFFER_BIT, gl.NEAREST); }

    gl.bindVertexArray(this.vaoEmpty); const pass = (p, src, dst, more) => { gl.useProgram(p.p); gl.bindFramebuffer(gl.FRAMEBUFFER, dst?.f ?? null); gl.viewport(0, 0, dst?.w ?? this.canvas.width, dst?.h ?? this.canvas.height); tex(0, gl.TEXTURE_2D, src.t); gl.uniform1i(p.u.src, 0); gl.uniform2f(p.u.e, 1 / src.w, 1 / src.h); more?.(p.u); gl.drawArrays(gl.TRIANGLES, 0, 3); };
    if (beams) {
      const ray = u => { tex(2, gl.TEXTURE_2D, T.far.t); gl.uniform1i(u.depth, 2); gl.uniform3f(u.eye, px, py, pz); gl.uniform3f(u.f, -B[0], -B[1], -B[2]); gl.uniform3f(u.r, R[0] * a / k, R[1] * a / k, R[2] * a / k); gl.uniform3f(u.u, U[0] / k, U[1] / k, U[2] / k); gl.uniform3f(u.sun, ...s); gl.uniform2f(u.lens, zt, zz); };
      pass(this.prog.shaft, T.flat, T.air, u => { ray(u); gl.uniform1i(u.shade, 4); gl.uniformMatrix4fv(u.cast0, false, c0); gl.uniformMatrix4fv(u.cast1, false, c1); gl.uniform4f(u.fog, Q.shafts, 190, time, Q.reach[1] * 1.5); gl.uniform4f(u.mist, cam[10], cam[11], cam[12], cam[13]); });
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.SRC_ALPHA); pass(this.prog.beams, T.air, T.flat, u => { ray(u); gl.uniform1i(u.sky, 1); gl.uniform1f(u.power, this.fx.shafts); }); tex(1, gl.TEXTURE_2D, this.sky); gl.disable(gl.BLEND); tex(2, gl.TEXTURE_2D, this.light);
    }
    let flat = T.flat;
    if (focus > 0) { pass(this.prog.lens, T.flat, T.lens, u => { tex(2, gl.TEXTURE_2D, T.far.t); gl.uniform1i(u.depth, 2); gl.uniform2f(u.lens, zt, zz); gl.uniform4f(u.focus, focus, T.h * 0.011, T.h * 0.018 * this.fx.focus, Q.lens); }); tex(2, gl.TEXTURE_2D, this.light); flat = T.lens; }
    T.chain.forEach((d, i) => pass(this.prog.down, i ? T.chain[i - 1] : flat, d, u => gl.uniform1f(u.first, i ? 0 : 1)));
    gl.enable(gl.BLEND); gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA); for (let i = T.chain.length - 1; i > 0; i--) pass(this.prog.up, T.chain[i], T.chain[i - 1]); gl.disable(gl.BLEND);
    tex(1, gl.TEXTURE_2D, T.chain[0].t); pass(this.prog.tone, flat, null, u => { gl.uniform1i(u.bloom, 1); gl.uniform1f(u.seed, (time * 60 | 0) % 64 * 5.588); });
    this.stats = { calls, tris: Math.round(tris), draws: n, size: `${T.w}x${T.h}` };
  }
}
const FACES = [[[1, 0, 0], [0, -1, 0]], [[-1, 0, 0], [0, -1, 0]], [[0, 1, 0], [0, 0, 1]], [[0, -1, 0], [0, 0, -1]], [[0, 0, 1], [0, -1, 0]], [[0, 0, -1], [0, -1, 0]]];      // where each side of a cube map looks, and its up
const d3 = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2], cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]], norm = a => { const l = Math.hypot(...a); return a.map(x => x / l); };
function mul(a, b) { const o = new Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) o[c * 4 + r] = a[r] * b[c * 4] + a[4 + r] * b[c * 4 + 1] + a[8 + r] * b[c * 4 + 2] + a[12 + r] * b[c * 4 + 3]; return o; }
function frustum(m) { const row = i => [m[i], m[4 + i], m[8 + i], m[12 + i]], w = row(3); return [[0, 1], [0, -1], [1, 1], [1, -1], [2, 1]].map(([i, s]) => { const r = row(i), p = w.map((v, k) => v + s * r[k]), l = Math.hypot(p[0], p[1], p[2]); return p.map(v => v / l); }); }
