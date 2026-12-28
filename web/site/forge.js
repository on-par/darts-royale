// Port of Forge.metal: a scattering sky with raymarched clouds and sixteen tiling surface maps and one of wear, made once on the graphics card.

export const METAL = `
#define float2 vec2
#define float3 vec3
#define float4 vec4
#define saturate(x) clamp(x, 0.0, 1.0)
#define fmod mod
`;
const HEAD = `#version 300 es
precision highp float; precision highp int; precision highp sampler3D;
${METAL}
float h21(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float h31(vec3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
float wrap(float a, float n) { return a - n * floor(a / n); }
in vec2 q; `;
const VERT = `#version 300 es
out vec2 q; void main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); q = p; gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); }`;

const MATERIALS = HEAD + `
uniform int layer; uniform float side; out vec4 o;
float pn(vec2 p, vec2 n) {
  vec2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  vec2 a = vec2(wrap(i.x, n.x), wrap(i.y, n.y)), b = vec2(wrap(i.x + 1.0, n.x), wrap(i.y + 1.0, n.y));
  return mix(mix(h21(a), h21(vec2(b.x, a.y)), f.x), mix(h21(vec2(a.x, b.y)), h21(b), f.x), f.y);
}
float pn(vec2 p, float n) { return pn(p, vec2(n)); }
float fb(vec2 uv, vec2 n, int oct) { float a = 0.5, s = 0.0, t = 0.0; for (int i = 0; i < oct; i++) { s += a * pn(uv * n, n); t += a; a *= 0.5; n *= 2.0; } return s / t; }
float fb(vec2 uv, float n, int oct) { return fb(uv, vec2(n), oct); }
vec3 cells(vec2 uv, float n) {
  vec2 p = uv * n, i = floor(p); vec3 r = vec3(9.0, 9.0, 0.0);
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
    vec2 g = i + vec2(x, y), w = vec2(wrap(g.x, n), wrap(g.y, n));
    float d = length(g + 0.15 + 0.7 * vec2(h21(w), h21(w + 57.0)) - p);
    if (d < r.x) r = vec3(d, r.x, h21(w + 19.0)); else if (d < r.y) r.y = d;
  }
  return r;
}
float groove(float x, float w) { float d = abs(fract(x - 0.5) - 0.5); return 1.0 - smoothstep(w * 0.4, w, d); }
vec3 surfaceAt(int l, vec2 uv) {
  if (l == 0) { float a = fb(uv, 24.0, 4), b = fb(uv, 4.0, 3); return vec3(a * 0.0011, 0.96 + 0.08 * b, 0.70 + 0.32 * fb(uv, 9.0, 4)); }
  if (l == 1) { float v = uv.y * 8.0, f = fract(v), id = floor(v), g = fb(uv + vec2(id * 0.37, 0.0), vec2(3.0, 150.0), 3); return vec3((1.0 - f) * 0.013 + g * 0.0013, (0.93 + 0.13 * g) * (1.0 - 0.45 * smoothstep(0.90, 1.0, f)), 0.52 + 0.30 * g); }
  if (l == 2) { vec2 b = vec2(uv.x * 8.0, uv.y * 16.0); b.x += 0.5 * mod(floor(b.y), 2.0); float m = max(groove(b.x, 0.045), groove(b.y, 0.10)), n = fb(uv, 48.0, 4), id = h21(vec2(wrap(floor(b.x), 8.0), floor(b.y)));
    return vec3((1.0 - m) * (0.007 + 0.003 * id) + n * 0.0032, (0.86 + 0.28 * n) * (1.0 - 0.25 * m), 0.74 + 0.22 * n); }
  if (l == 3) { float v = uv.y * 8.0, id = floor(v), g = fb(uv + vec2(h21(vec2(id, 5.0)), 0.0), vec2(3.0, 128.0), 4), k = fb(uv, vec2(4.0, 24.0), 3), gap = groove(v, 0.05), nail = 1.0 - smoothstep(0.004, 0.008, length(vec2(fract(uv.x * 2.0) - 0.06, (fract(v) - 0.5) * 0.2)));
    return vec3((1.0 - gap) * 0.010 + g * 0.0030 - nail * 0.002, (0.74 + 0.44 * g) * (0.90 + 0.2 * k) * (1.0 - 0.5 * gap) * (1.0 - 0.4 * nail), 0.56 + 0.36 * g); }
  if (l == 4) { vec2 b = vec2(uv.x * 6.0, uv.y * 8.0); b.x += 0.5 * mod(floor(b.y), 2.0); float f = fract(b.y), id = h21(vec2(wrap(floor(b.x), 6.0), floor(b.y) + 3.0)), n = fb(uv, 90.0, 3);
    return vec3((1.0 - f) * 0.016 + id * 0.005 + n * 0.0025 - groove(b.x, 0.045) * 0.010, (0.82 + 0.34 * n) * (1.0 - 0.4 * smoothstep(0.88, 1.0, f)), 0.82 + 0.14 * n); }
  if (l == 5) { vec2 b = uv * 4.0; float m = max(groove(b.x, 0.022), groove(b.y, 0.022)), n = fb(uv, 12.0, 3); vec2 t = vec2(h21(floor(b)), h21(floor(b) + 9.0)) - 0.5, k = fract(b) - 0.5;
    return vec3((1.0 - m) * 0.005 + dot(t, k) * 0.0025 + n * 0.0006, (0.95 + 0.09 * n) * (1.0 - 0.3 * m), mix(0.20 + 0.16 * n, 0.85, m)); }
  if (l == 6) { float n = fb(uv, 6.0, 5), f = fb(uv, 110.0, 2); vec3 c = cells(uv, 42.0); float pit = (1.0 - smoothstep(0.10, 0.22, c.x)) * step(0.78, c.z); return vec3(n * 0.004 + f * 0.0010 - pit * 0.0030, (0.86 + 0.26 * n) * (1.0 - 0.35 * pit), 0.70 + 0.26 * f); }
  if (l == 7) { float v = uv.x * 8.0, n = fb(uv, 14.0, 4); return vec3(0.011 * sin(v * 6.2832) + n * 0.0004, 0.92 + 0.14 * n, 0.30 + 0.30 * n); }
  if (l == 8) { vec2 t = uv * 96.0; float w0 = mod(floor(t.x) + floor(t.y), 2.0); vec2 k = abs(fract(t) - 0.5); float w = w0 < 0.5 ? (1.0 - k.y * 1.6) : (1.0 - k.x * 1.6), n = fb(uv, 5.0, 3); return vec3(w * 0.0006 + n * 0.004, 0.84 + 0.18 * w, 0.82 + 0.12 * n); }
  if (l == 9) { float s = 0.0, tone = 0.0; for (int k = 0; k < 3; k++) { vec2 w = vec2(fb(uv, 8.0 + float(k), 2), fb(uv.yx, 9.0 + float(k), 2)) * 0.05, p = uv + w, n = k == 0 ? vec2(230.0, 46.0) : k == 1 ? vec2(210.0, 40.0) : vec2(150.0, 44.0);
      float b = pn((k == 0 ? p : k == 1 ? p.yx : vec2(p.x + p.y, p.x - p.y)) * n, n); if (b > s) { s = b; tone = h21(vec2(float(k), 4.0)); } }
    float c = fb(uv, 6.0, 4); return vec3(s * 0.016 + c * 0.03, (0.36 + 0.86 * s) * (0.84 + 0.32 * c) * (0.96 + 0.08 * tone), 0.70 + 0.24 * (1.0 - s)); }
  if (l == 10) { float n = fb(uv, 9.0, 4); vec3 c = cells(uv, 14.0); return vec3((1.0 - c.x) * 0.02 + n * 0.02, 0.74 + 0.40 * n * (1.2 - 0.5 * c.x), 0.52 + 0.30 * n); }
  if (l == 11) { float w = fb(uv, 5.0, 4), r = 0.5 + 0.5 * sin((uv.y * 11.0 + w * 1.5) * 6.2832), g = pn(uv * 480.0, 480.0), c = fb(uv, 16.0, 3); return vec3(r * 0.0075 + c * 0.018 + g * 0.0016, 0.86 + 0.14 * g + 0.08 * (c - 0.5) - 0.05 * (1.0 - r), 0.80 + 0.18 * g); }
  if (l == 12) { vec3 c = cells(uv, 110.0), d = cells(uv + 0.37, 62.0); float n = fb(uv, 7.0, 4), s = smoothstep(0.52, 0.18, c.x), e = smoothstep(0.45, 0.2, d.x) * step(0.6, d.z), crack = 1.0 - smoothstep(0.0, 0.03, abs(fb(uv, 4.0, 5) - 0.5));
    return vec3(max(s * 0.0026, e * 0.0042) - crack * 0.005, (0.72 + 0.42 * s * c.z + 0.5 * e * d.z) * (0.86 + 0.28 * n) * (1.0 - 0.45 * crack), 0.66 + 0.26 * (1.0 - s * 0.7)); }
  if (l == 13) { vec3 c = cells(uv, 40.0); float n = fb(uv, 10.0, 5), p = smoothstep(0.5, 0.15, c.x) * step(0.55, c.z); return vec3(n * 0.010 + p * 0.004, 0.84 + 0.28 * n + 0.10 * p * (c.z - 0.6), 0.78 + 0.18 * n); }
  if (l == 14) { float g = pn(uv * 170.0, 170.0), s = fb(uv, vec2(3.0, 90.0), 3); return vec3(g * 0.000035, 0.985 + 0.03 * g, 0.88 + 0.16 * fb(uv, 7.0, 4) + 0.06 * smoothstep(0.72, 0.8, s)); }
  if (l == 15) { float s = pn(uv * vec2(6.0, 420.0), vec2(6.0, 420.0)), n = fb(uv, 6.0, 4); return vec3(s * 0.00004, 0.95 + 0.08 * s, 0.72 + 0.34 * n + 0.18 * s); }
  // Wear, laid over every other surface. x: scuffs cut into it, y: grime (stored halved), z: smears, 0.5 meaning none
  float a = pn(uv * vec2(5.0, 96.0), vec2(5.0, 96.0)), b = pn(uv.yx * vec2(4.0, 84.0), vec2(4.0, 84.0)), d = pn(vec2(uv.x + uv.y, uv.x - uv.y) * vec2(3.0, 70.0), vec2(3.0, 70.0)), s = min(smoothstep(0.80, 0.90, a) + smoothstep(0.82, 0.90, b) + smoothstep(0.82, 0.90, d), 1.0);
  vec3 c = cells(uv, 23.0); float g = max(smoothstep(0.52, 0.74, fb(uv + 0.31, 4.0, 5)) * (0.6 + 0.4 * fb(uv, 30.0, 2)), (1.0 - smoothstep(0.05, 0.16, c.x)) * step(0.7, c.z) * 0.8);
  return vec3(-s * 0.0006, g * 2.0, fb(uv, 3.0, 4) * 0.6 + fb(uv, vec2(2.0, 11.0), 3) * 0.4);
}
uniform vec2 tile;
void main() {
  float e = 1.0 / side; vec2 uv = gl_FragCoord.xy * e; vec3 c = surfaceAt(layer, uv);
  float dx = surfaceAt(layer, fract(uv + vec2(e, 0.0))).x - surfaceAt(layer, fract(uv - vec2(e, 0.0) + 1.0)).x, dy = surfaceAt(layer, fract(uv + vec2(0.0, e))).x - surfaceAt(layer, fract(uv - vec2(0.0, e) + 1.0)).x;
  vec2 g = vec2(dx, dy) / (2.0 * e * tile); vec3 n = normalize(vec3(-clamp(g, -1.6, 1.6), 1.0));
  o = vec4(n.xy * 0.5 + 0.5, saturate(c.z), saturate(c.y * 0.5));
}`;
export const TILES = [[1.5, 1.5], [1.6, 1.4545], [2, 1.4545], [2, 1.6], [2, 1.6], [2.5, 2.5], [3, 3], [1.6, 1.6], [0.35, 0.35], [2.6, 2.6], [1.1, 1.1], [2.2, 2.2], [2.4, 2.4], [2.5, 2.5], [0.14, 0.14], [0.4, 0.4], [3.7, 3.7]];

const NOISE = HEAD + `
uniform float slice; out vec4 o;
void main() {
  vec3 uv = vec3(gl_FragCoord.xy, slice + 0.5) / 64.0; float s = 0.0, a = 0.5, c = 8.0;
  for (int k = 0; k < 3; k++) {
    vec3 p = uv * c, i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f); float v = 0.0;
    for (int m = 0; m < 8; m++) { vec3 g = vec3(m & 1, (m >> 1) & 1, m >> 2), w = i + g; w -= c * floor(w / c); vec3 t = mix(1.0 - f, f, g); v += h31(w + float(k) * 17.0) * t.x * t.y * t.z; }
    s += a * v; a *= 0.5; c *= 2.0;
  }
  o = vec4(s / 0.875);
}`;

const SKY = HEAD + `
uniform vec3 sun; uniform vec2 size; uniform sampler3D noise; out vec4 o;
vec2 shell(vec3 p, vec3 d, float r) { float b = dot(p, d), c = dot(p, p) - r * r, h = b * b - c; if (h < 0.0) return vec2(-1.0); h = sqrt(h); return vec2(-b - h, -b + h); }
vec3 scatter(vec3 d) {
  const float S = 1e-3, R = 6371.0, T = 6471.0; const vec3 bR = vec3(5.8e-3, 13.5e-3, 33.1e-3); const float bM = 6e-3;       // kilometres, to keep 32-bit floats honest
  vec3 p0 = vec3(0.0, R + 0.06, 0.0); float end = shell(p0, d, T).y, st = end / 20.0; vec3 sr = vec3(0.0), sm = vec3(0.0); float oR = 0.0, oM = 0.0;
  for (int i = 0; i < 20; i++) {
    vec3 p = p0 + d * (float(i) + 0.5) * st; float h = max(0.0, length(p) - R), hr = exp(-h / 8.0) * st, hm = exp(-h / 1.2) * st; oR += hr; oM += hm;
    float ls = shell(p, sun, T).y / 6.0, lR = 0.0, lM = 0.0;
    for (int j = 0; j < 6; j++) { float lh = max(0.0, length(p + sun * (float(j) + 0.5) * ls) - R); lR += exp(-lh / 8.0) * ls; lM += exp(-lh / 1.2) * ls; }
    vec3 a = exp(-(bR * (oR + lR) + bM * 1.1 * (oM + lM))); sr += a * hr; sm += a * hm;
  }
  float mu = dot(d, sun), g = 0.76, pr = 0.0597 * (1.0 + mu * mu), pm = 0.1194 * ((1.0 - g * g) * (1.0 + mu * mu)) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * mu, 1.5));
  vec3 many = (1.0 - exp(-bR * oR * 1.6)) * vec3(0.62, 0.78, 0.98) * (0.55 + 0.45 * saturate(sun.y * 1.5));
  return 11.0 * (sr * bR * pr + sm * bM * pm) + many * 0.95;
}
float cloud(vec3 p, bool fine) {
  float h = saturate((p.y - 1400.0) / 1100.0); if (h <= 0.0 || h >= 1.0) return 0.0;
  float cover = texture(noise, vec3(p.xz * 0.000055 + 0.13, 0.21)).x * 0.72 + texture(noise, vec3(p.xz * 0.00017 + 0.4, 0.67)).x * 0.28;
  float d = smoothstep(0.50, 0.68, cover) * smoothstep(0.0, 0.08, h) * smoothstep(1.0, 0.25, h); if (d <= 0.01) return 0.0;
  d -= (1.0 - texture(noise, p * 0.00042).x) * 0.55; if (fine) d -= (1.0 - texture(noise, p * 0.0017).x) * 0.24;
  return saturate(d * 2.4);
}
void main() {
  vec2 px = gl_FragCoord.xy; float az = px.x / size.x * 6.28318, el = (0.5 - px.y / size.y) * 3.14159;       // row 0 is straight up
  vec3 d = vec3(cos(el) * sin(az), sin(el), -cos(el) * cos(az)), v = normalize(vec3(d.x, max(d.y, 0.004), d.z));
  vec3 c = scatter(v); float mu = dot(d, sun);
  if (d.y > 0.02) {
    float t0 = 1400.0 / d.y, t1 = 2500.0 / d.y, st = (t1 - t0) / 30.0, T = 1.0; vec3 L = vec3(0.0); float j = h21(floor(px)); vec3 amb = vec3(0.62, 0.80, 1.05);
    float ph = 0.55 + 0.45 * pow(saturate(mu * 0.5 + 0.5), 6.0) + 1.6 * pow(saturate(mu), 24.0);
    for (int i = 0; i < 30; i++) {
      if (T <= 0.02) break;
      vec3 p = d * (t0 + (float(i) + j) * st); float k = cloud(p, true); if (k <= 0.0) continue;
      float od = 0.0; for (int m = 1; m <= 4; m++) od += cloud(p + sun * float(m) * 85.0, false) * 85.0;
      float lit = exp(-od * 0.010) * 0.75 + exp(-od * 0.0025) * 0.25, h = saturate((p.y - 1400.0) / 1100.0), a = 1.0 - exp(-k * min(st, 260.0) * 0.012);
      L += T * a * (vec3(2.7, 2.55, 2.32) * lit * ph + amb * (0.42 + 0.5 * h)); T *= 1.0 - a;
    }
    float far = exp(-t0 * 0.000045); c = c * mix(1.0, T, far) + L * far;
  }
  c += vec3(1.0, 0.92, 0.78) * 0.9 * pow(saturate(mu), 900.0);
  if (d.y < 0.0) c = mix(c, vec3(0.30, 0.40, 0.42), smoothstep(0.0, 0.25, -d.y));
  o = vec4(c, 1.0);
}`;

/// Light arriving at a surface facing each way: what a matte thing sees of the whole sky, with sunlit ground below.
const IRRADIANCE = HEAD + `
uniform sampler2D sky; uniform vec2 size; out vec4 o;
void main() {
  vec2 px = gl_FragCoord.xy; float az = px.x / size.x * 6.28318, el = (0.5 - px.y / size.y) * 3.14159; vec3 n = vec3(cos(el) * sin(az), sin(el), -cos(el) * cos(az));
  vec3 s = vec3(0.0); float w = 0.0;
  for (int i = 0; i < 256; i++) {
    float y = 1.0 - (float(i) + 0.5) / 128.0, a = float(i) * 2.39996, r = sqrt(max(0.0, 1.0 - y * y)); vec3 d = vec3(cos(a) * r, y, sin(a) * r); float k = dot(d, n); if (k <= 0.0) continue;
    vec3 c = min(textureLod(sky, vec2(fract(atan(d.x, -d.z) / 6.28318), 0.5 - asin(clamp(d.y, -1.0, 1.0)) / 3.14159), 4.0).rgb, vec3(6.0)); c = mix(c, vec3(0.50, 0.49, 0.38), smoothstep(-0.02, -0.22, d.y));
    s += c * k; w += k;
  }
  o = vec4(s / w, 1.0);
}`;

export function compile(gl, vs, fs, name = '') {
  const p = gl.createProgram();
  for (const [t, s] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]]) { const h = gl.createShader(t); gl.shaderSource(h, s); gl.compileShader(h); gl.attachShader(p, h); h.src = s; (p.parts ??= []).push(h); }
  gl.linkProgram(p);
  return { p, name, get done() { return this; } };
}
/// Asking a program for its uniforms makes the browser finish compiling it, so everything is started first and asked last.
export function finish(gl, c) {
  if (!gl.getProgramParameter(c.p, gl.LINK_STATUS)) {
    const why = c.p.parts.map(h => gl.getShaderInfoLog(h)).join('\n') + gl.getProgramInfoLog(c.p); throw new Error(`Shader ${c.name}: ${why}`);
  }
  const u = {}; for (let i = 0; i < gl.getProgramParameter(c.p, gl.ACTIVE_UNIFORMS); i++) { const n = gl.getActiveUniform(c.p, i).name.replace(/\[0\]$/, ''); u[n] = gl.getUniformLocation(c.p, n); }
  return { p: c.p, u, name: c.name };
}

export function forge(gl, sun, small) {
  const fbo = gl.createFramebuffer(), vao = gl.createVertexArray(); gl.bindVertexArray(vao); gl.bindFramebuffer(gl.FRAMEBUFFER, fbo); gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND); gl.disable(gl.CULL_FACE);
  const started = [compile(gl, VERT, MATERIALS, 'materials'), compile(gl, VERT, NOISE, 'noise'), compile(gl, VERT, SKY, 'sky'), compile(gl, VERT, IRRADIANCE, 'irradiance')], [mat, noi, sk, irr] = started.map(c => finish(gl, c));
  const tri = () => gl.drawArrays(gl.TRIANGLES, 0, 3);
  // Surfaces
  const side = small ? 256 : 512, detail = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D_ARRAY, detail);
  gl.texStorage3D(gl.TEXTURE_2D_ARRAY, Math.log2(side) + 1, gl.RGBA8, side, side, TILES.length); gl.viewport(0, 0, side, side); gl.useProgram(mat.p); gl.uniform1f(mat.u.side, side);
  for (let i = 0; i < TILES.length; i++) { gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, detail, 0, i); gl.uniform1i(mat.u.layer, i); gl.uniform2f(mat.u.tile, ...TILES[i]); tri(); }
  gl.generateMipmap(gl.TEXTURE_2D_ARRAY); gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
  const aniso = gl.getExtension('EXT_texture_filter_anisotropic'); if (aniso) gl.texParameterf(gl.TEXTURE_2D_ARRAY, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 4);
  // Cloud noise
  const noise = gl.createTexture(); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_3D, noise); gl.texStorage3D(gl.TEXTURE_3D, 1, gl.R8, 64, 64, 64);
  gl.texParameteri(gl.TEXTURE_3D, gl.TEXTURE_MIN_FILTER, gl.LINEAR); gl.viewport(0, 0, 64, 64); gl.useProgram(noi.p);
  for (let i = 0; i < 64; i++) { gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, noise, 0, i); gl.uniform1f(noi.u.slice, i); tri(); }
  // Sky, in bands so no single piece of work holds the graphics card for long
  const panorama = (w, h, mips) => { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texStorage2D(gl.TEXTURE_2D, mips, gl.RGBA16F, w, h); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, mips > 1 ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE); return t; };
  const W = small ? 1024 : 2048, H = W / 2, sky = panorama(W, H, Math.log2(W) + 1);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, sky, 0); gl.useProgram(sk.p); gl.bindTexture(gl.TEXTURE_3D, noise); gl.uniform1i(sk.u.noise, 0); gl.uniform3f(sk.u.sun, ...sun); gl.uniform2f(sk.u.size, W, H); gl.viewport(0, 0, W, H);
  gl.enable(gl.SCISSOR_TEST); for (let i = 0; i < 8; i++) { gl.scissor(0, i * H / 8, W, H / 8); tri(); gl.flush(); } gl.disable(gl.SCISSOR_TEST);
  gl.bindTexture(gl.TEXTURE_2D, sky); gl.generateMipmap(gl.TEXTURE_2D);
  const light = panorama(32, 16, 1); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, light, 0); gl.useProgram(irr.p); gl.bindTexture(gl.TEXTURE_2D, sky); gl.uniform1i(irr.u.sky, 0); gl.uniform2f(irr.u.size, 32, 16); gl.viewport(0, 0, 32, 16); tri();
  gl.deleteTexture(noise); gl.deleteFramebuffer(fbo); for (const p of [mat, noi, sk, irr]) gl.deleteProgram(p.p);
  return { detail, sky, light };
}
