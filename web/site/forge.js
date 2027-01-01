// Port of Forge.metal: a scattering sky with raymarched clouds, made once on the graphics card, and the tiling surface maps, which come from Forge.metal itself (surfaces.js).
import { SURFACES, RANGES } from './surfaces.js';
export { RANGES };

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
float h31(vec3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
in vec2 q; `;
const VERT = `#version 300 es
out vec2 q; void main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); q = p; gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); }`;

const MATERIALS = HEAD + SURFACES + `
uniform int layer, hues; uniform float side; out vec4 o;
void main() {
  float e = 1.0 / side; vec2 uv = gl_FragCoord.xy * e;
  if (hues == 2) { o = traitsAt(layer, uv); return; }      // height, occlusion, bare metal and glaze, at half the size
  if (hues == 1) { vec4 s = vec4(0.0); for (int k = 0; k < 4; k++) s += surfaceAt(layer, (floor(gl_FragCoord.xy) + 0.25 + 0.5 * vec2(k & 1, k >> 1)) * e).over; s *= 0.25; o = vec4(sqrt(s.rgb), s.a); return; }      // the surface's own colours, at half the size
  Surf c = surfaceAt(layer, uv);
  float dx = surfaceAt(layer, fract(uv + vec2(e, 0.0))).h - surfaceAt(layer, fract(uv - vec2(e, 0.0) + 1.0)).h, dy = surfaceAt(layer, fract(uv + vec2(0.0, e))).h - surfaceAt(layer, fract(uv - vec2(0.0, e) + 1.0)).h;
  vec2 g = vec2(dx, dy) / (2.0 * e * tileOf(layer)); vec3 n = normalize(vec3(-clamp(g, -1.6, 1.6), 1.0));
  o = vec4(n.xy * 0.5 + 0.5, saturate(c.r), saturate(c.lum * 0.5));
}`;
export const TILES = [[1.5, 1.5], [1.6, 1.4545], [2, 1.4545], [2, 1.6], [2, 1.6], [2.5, 2.5], [3, 3], [1.6, 1.6], [0.35, 0.35], [2.6, 2.6], [1.1, 1.1], [2.2, 2.2], [2.4, 2.4], [2.5, 2.5], [0.14, 0.14], [0.4, 0.4], [3.7, 3.7], [2.4, 2.4], [0.9, 1.8], [1.2, 1.2], [2.4, 1.6], [0.06, 0.06], [0.048, 0.048]];

/// Levels of the glossy sky: level 0 is a mirror and this one is fully rough.
export const GLOSSES = 5;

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
float h21(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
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

/// What a surface of each roughness sees of the sky, one roughness to a level: the sky gathered over the spread of a GGX highlight, with sunlit ground below the horizon.
const GLOSSY = HEAD + `
uniform sampler2D sky; uniform vec2 size; uniform float rough; out vec4 o;
void main() {
  vec2 px = gl_FragCoord.xy; float az = px.x / size.x * 6.28318, el = (0.5 - px.y / size.y) * 3.14159, a = max(rough * rough, 0.002), w = 0.0; vec3 n = vec3(cos(el) * sin(az), sin(el), -cos(el) * cos(az)), s = vec3(0.0);
  vec3 t = normalize(cross(abs(n.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0), n)), b = cross(n, t); int count = rough > 0.0 ? 96 : 1;
  for (int i = 0; i < count; i++) {
    float u = (float(i) + 0.5) / float(count), p = float(i) * 2.39996; if (rough == 0.0) u = 0.0;
    float c = sqrt((1.0 - u) / (1.0 + (a * a - 1.0) * u)), r = sqrt(max(0.0, 1.0 - c * c)); vec3 h = t * (cos(p) * r) + b * (sin(p) * r) + n * c, d = 2.0 * c * h - n; float k = dot(d, n); if (k <= 0.0) continue;
    float q = c * c * (a * a - 1.0) + 1.0, pdf = a * a / (3.14159 * q * q) * 0.25, lod = rough == 0.0 ? 1.0 : max(0.5 * log2(float(textureSize(sky, 0).x * textureSize(sky, 0).y) / (12.566 * float(count) * pdf)) + 1.0, 1.0);
    vec3 v = min(textureLod(sky, vec2(fract(atan(d.x, -d.z) / 6.28318), 0.5 - asin(clamp(d.y, -1.0, 1.0)) / 3.14159), min(lod, 6.0)).rgb, vec3(6.0)); s += mix(v, vec3(0.50, 0.49, 0.38), smoothstep(-0.02, -0.22, d.y)) * k; w += k;
  }
  o = vec4(s / max(w, 1e-4), 1.0);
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
  const started = [compile(gl, VERT, MATERIALS, 'materials'), compile(gl, VERT, NOISE, 'noise'), compile(gl, VERT, SKY, 'sky'), compile(gl, VERT, IRRADIANCE, 'irradiance'), compile(gl, VERT, GLOSSY, 'glossy')], [mat, noi, sk, irr, glo] = started.map(c => finish(gl, c));
  const tri = () => gl.drawArrays(gl.TRIANGLES, 0, 3);
  // Surfaces: normals, roughness and lightness, then at half the size the colours each brings of its own
  const side = small ? 512 : 1024, aniso = gl.getExtension('EXT_texture_filter_anisotropic'); gl.useProgram(mat.p);
  const maps = (px, hues) => { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D_ARRAY, t); gl.texStorage3D(gl.TEXTURE_2D_ARRAY, Math.log2(px) + 1, gl.RGBA8, px, px, TILES.length); gl.viewport(0, 0, px, px); gl.uniform1f(mat.u.side, px); gl.uniform1i(mat.u.hues, hues);
    for (let i = 0; i < TILES.length; i++) { gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, t, 0, i); gl.uniform1i(mat.u.layer, i); tri(); gl.flush(); }
    gl.generateMipmap(gl.TEXTURE_2D_ARRAY); gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); if (aniso) gl.texParameterf(gl.TEXTURE_2D_ARRAY, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 4); return t; };
  const detail = maps(side, 0), hues = maps(side / 2, 1), traits = maps(side / 2, 2);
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
  const glossy = panorama(512, 256, GLOSSES + 1); gl.useProgram(glo.p); gl.bindTexture(gl.TEXTURE_2D, sky); gl.uniform1i(glo.u.sky, 0);
  for (let i = 0; i <= GLOSSES; i++) { const w = 512 >> i, h = 256 >> i; gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, glossy, i); gl.viewport(0, 0, w, h); gl.uniform2f(glo.u.size, w, h); gl.uniform1f(glo.u.rough, i / GLOSSES); tri(); gl.flush(); }
  gl.deleteTexture(noise); gl.deleteFramebuffer(fbo); for (const p of [mat, noi, sk, irr, glo]) gl.deleteProgram(p.p);
  return { detail, hues, traits, sky, light, glossy };
}
