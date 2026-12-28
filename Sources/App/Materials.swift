import SceneKit

/// All surfaces share one procedural shader; a pattern id in the vertex data picks siding, brick, foam and so on.
enum Materials {
    static let geometryMod = """
    #pragma varyings
    float3 wpos;
    float3 wnrm;
    float2 pat;
    #pragma body
    out.wpos = _geometry.position.xyz;
    out.wnrm = _geometry.normal;
    out.pat = _geometry.texcoords[0];
    """
    static let foliageMod = """
    #pragma varyings
    float3 wpos;
    float3 wnrm;
    float2 pat;
    #pragma body
    float3 q = _geometry.position.xyz;
    float sway = smoothstep(0.0, 6.0, q.y) * 0.10 + 0.02;
    _geometry.position.x += sin(scn_frame.time * 1.3 + q.x * 0.35 + q.z * 0.2) * sway;
    _geometry.position.z += cos(scn_frame.time * 1.1 + q.z * 0.33) * sway * 0.7;
    out.wpos = q;
    out.wnrm = _geometry.normal;
    out.pat = _geometry.texcoords[0];
    """
    static let surfaceMod = """
    #pragma declaration
    float dr_hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    float dr_noise(float2 p) {
        float2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
        return mix(mix(dr_hash(i), dr_hash(i + float2(1, 0)), f.x), mix(dr_hash(i + float2(0, 1)), dr_hash(i + float2(1, 1)), f.x), f.y);
    }
    // Soft line at integer coordinates that fades out before it can shimmer.
    float dr_line(float x, float w) { float f = fwidth(x); float d = abs(fract(x - 0.5) - 0.5); return (1.0 - smoothstep(w, w + f * 1.5 + 0.001, d)) * (1.0 - smoothstep(0.25, 0.7, f)); }
    #pragma body
    {
        float3 an = abs(in.wnrm);
        float2 uv = an.y > 0.7 ? in.wpos.xz : (an.x > an.z ? in.wpos.zy : in.wpos.xy);
        int pat = int(in.pat.x + 0.5);
        float3 c = _surface.diffuse.rgb;
        if (in.pat.x > 50.0) { // a card of leaves: each cell holds one leaf, turned its own way
            float2 q = float2(in.pat.x - 100.0, in.pat.y); float2 edge = q * 2.0 - 1.0; float hit = 0.0, tone = 1.0;
            for (int k = 0; k < 2; k++) {
                float2 g = q * (k == 0 ? 3.0 : 3.6) + float(k) * 0.47, id = floor(g), f = fract(g) - 0.5; float h = dr_hash(id + in.wnrm.xz * 0.01 + float(k) * 7.0), an2 = h * 6.2832;
                f = float2(f.x * cos(an2) - f.y * sin(an2), f.x * sin(an2) + f.y * cos(an2)); float w = 0.21 * (1.0 - 3.6 * f.y * f.y);
                if (abs(f.x) < w && dot(edge, edge) < 1.15 - 0.5 * h) { hit = 1.0; tone = (0.80 + 0.42 * h) * (0.88 + 0.24 * smoothstep(0.0, 0.03, abs(f.x))); }
            }
            if (hit < 0.5) discard_fragment();
            c *= tone; pat = 0;
        }
        float shade = 1.0;
        float acc = in.pat.y;
        float3 accent = float3(floor(acc / 256.0), floor(fmod(acc, 256.0) / 16.0), fmod(acc, 16.0)) / 15.0;
        accent *= accent;
        if (pat == 1) { // siding
            float v = uv.y * 5.5; shade = mix(0.90, 1.03, fract(v)) ; shade = mix(shade, 1.0, smoothstep(0.3, 0.8, fwidth(v))); shade *= 1.0 - 0.35 * dr_line(v, 0.04);
        } else if (pat == 2) { // brick
            float2 b = float2(uv.x * 4.0, uv.y * 11.0); b.x += 0.5 * fmod(floor(b.y), 2.0);
            float n = dr_hash(floor(b)); shade = 0.84 + 0.28 * n;
            float m = max(dr_line(b.x, 0.03), dr_line(b.y, 0.07)); c = mix(c * shade, float3(0.62, 0.56, 0.49), m * 0.75); shade = 1.0;
        } else if (pat == 3) { // planks
            float2 b = an.y > 0.7 ? uv.yx : float2(uv.x, uv.y); float v = b.y * 5.0;
            float n = dr_hash(float2(floor(v), 3.0)); shade = 0.86 + 0.24 * n + 0.10 * (dr_noise(float2(b.x * 1.5, v * 7.0)) - 0.5);
            shade *= 1.0 - 0.45 * dr_line(v, 0.045);
        } else if (pat == 4) { // shingles
            float2 b = float2((an.x > an.z ? in.wpos.z : in.wpos.x) * 3.0, in.wpos.y * 5.0); b.x += 0.5 * fmod(abs(floor(b.y)), 2.0);
            shade = 0.82 + 0.3 * dr_hash(floor(b)); shade *= mix(1.0, 0.8 + 0.25 * fract(b.y), 1.0 - smoothstep(0.3, 0.8, fwidth(b.y))); shade *= 1.0 - 0.25 * dr_line(b.x, 0.04);
        } else if (pat == 5) { // tiles
            float2 b = uv * 1.6; shade = 0.95 + 0.08 * dr_hash(floor(b)); shade *= 1.0 - 0.28 * max(dr_line(b.x, 0.02), dr_line(b.y, 0.02));
        } else if (pat == 6) { // concrete
            shade = 0.90 + 0.12 * dr_noise(uv * 3.0) + 0.06 * dr_noise(uv * 17.0);
        } else if (pat == 7) { // corrugated
            float v = (an.y > 0.7 ? in.wpos.x : uv.x) * 5.0; float f = 1.0 - smoothstep(0.2, 0.7, fwidth(v));
            shade = 1.0 + 0.16 * sin(v * 6.2832) * f;
        } else if (pat == 8) { // stripes
            float v = (an.x > an.z && an.y < 0.7 ? in.wpos.z : in.wpos.x) * 1.6; float s = smoothstep(-0.05, 0.05, sin(v * 6.2832)); c = mix(c, float3(0.93, 0.9, 0.84), s);
        } else if (pat == 10) { // leaves
            float n = dr_noise(uv * 5.0) * 0.6 + dr_noise(uv * 13.0) * 0.4; shade = 0.72 + 0.6 * n;
        } else if (pat == 11) { // checker
            float2 b = floor(uv * 0.9); shade = fmod(abs(b.x + b.y), 2.0) < 0.5 ? 1.0 : 0.86;
        } else if (pat == 20) { // wrap: hazard
            float s = step(0.0, sin((in.wpos.z + in.wpos.y) * 90.0)); c = mix(c, accent, s);
        } else if (pat == 21) { // wrap: splatter
            float n = dr_noise(in.wpos.zy * 26.0) * 0.65 + dr_noise(in.wpos.zy * 61.0 + in.wpos.x * 30.0) * 0.35; c = mix(c, accent, smoothstep(0.52, 0.56, n));
        } else if (pat == 22) { // wrap: fade
            c = mix(c, accent, smoothstep(-0.35, 0.15, in.wpos.z));
        } else if (pat == 23) { // wrap: checker
            float2 b = floor(in.wpos.zy * 28.0); c = mix(c, accent, step(0.5, fmod(abs(b.x + b.y), 2.0)));
        } else if (pat == 24) { // wrap: galaxy
            float n = dr_noise(in.wpos.zy * 14.0); c = mix(c * 0.35, accent, n * n * 1.3); c += step(0.985, dr_hash(floor(in.wpos.zy * 160.0))) * 0.9;
        } else {
            shade = 0.97 + 0.05 * dr_noise(uv * 4.0);
        }
        _surface.diffuse.rgb = c * shade;
        // Shared detail maps: height-derived normals, roughness and fine colour, laid out on the same grid as the pattern above
        int lay = pat >= 1 && pat <= 8 ? pat : pat == 10 ? 10 : pat == 11 ? 5 : int(grain + 0.5);
        if (in.pat.x < 50.0) {
            float3 T = an.y > 0.7 ? float3(1, 0, 0) : (an.x > an.z ? float3(0, 0, 1) : float3(1, 0, 0)), B = an.y > 0.7 ? float3(0, 0, 1) : float3(0, 1, 0); float2 q = uv;
            if (pat == 3 && an.y > 0.7) { q = uv.yx; float3 t = T; T = B; B = t; }
            if (pat == 4) { bool side = an.x > an.z; q = float2(side ? in.wpos.z : in.wpos.x, in.wpos.y); T = side ? float3(0, 0, 1) : float3(1, 0, 0); B = float3(0, 1, 0); }
            if (pat == 7 && an.y > 0.7) { q = in.wpos.xz; }
            const float2 rep[16] = { float2(1.5), float2(1.6, 1.4545), float2(2, 1.4545), float2(2, 1.6), float2(2, 1.6), float2(2.5), float2(3), float2(1.6), float2(0.35), float2(2.6), float2(1.1), float2(2.2), float2(2.4), float2(2.5), float2(0.14), float2(0.4) };
            constexpr sampler ds(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
            float4 dt = detail.sample(ds, q / rep[lay], lay); float2 nn = (dt.xy * 2.0 - 1.0) * relief; nn = select(nn, float2(0.0), abs(nn) < 0.006);
            float3 on = normalize(in.wnrm); float3 bend = T * nn.x + B * nn.y;
            _surface.diffuse.rgb *= mix(1.0, dt.a * 2.0, lay < 14 ? 0.85 : 1.0);
            _surface.roughness = lay == int(grain + 0.5) ? saturate(_surface.roughness * dt.b * 1.18) : (_surface.roughness < 0.5 ? dt.b * 0.62 : dt.b);
            if (wear > 0.0 && pat != 10) { // nothing is clean: one map of wear, turned off the pattern's grid so the two never line up
                float4 w = detail.sample(ds, float2(q.x * 0.8 + q.y * 0.6, q.y * 0.8 - q.x * 0.6) / (lay >= 14 ? 0.35 : 3.7), 16); float shiny = 1.0 - smoothstep(0.3, 0.62, _surface.roughness), grime = w.a * wear, smear = (w.b - 0.5) * wear, metal = _surface.metalness;
                float2 sc = (w.xy * 2.0 - 1.0) * wear * (0.25 + shiny); sc = select(sc, float2(0.0), abs(sc) < 0.006); bend += (T * 0.8 + B * 0.6) * sc.x + (B * 0.8 - T * 0.6) * sc.y;      // scuffs show most on what shines
                _surface.roughness = clamp(_surface.roughness + smear * mix(0.14, 0.36, shiny) + grime * mix(0.06, 0.30, shiny), 0.045, 1.0);      // smears and dirt dull a polished surface far more than a rough one
                _surface.diffuse.rgb = mix(_surface.diffuse.rgb, _surface.diffuse.rgb * float3(0.60, 0.50, 0.40), grime * metal * 0.5) * (1.0 - grime * mix(0.12, 0.26, metal)); _surface.metalness = metal * (1.0 - grime * 0.6);      // where metal has tarnished it is no longer bare metal
            }
            bend -= on * dot(on, bend);
            _surface.normal = normalize(_surface.normal + (scn_node.modelViewTransform * float4(bend, 0.0)).xyz / max(length((scn_node.modelViewTransform * float4(on, 0.0)).xyz), 0.0001));
        }
    }
    """

    private static func base(_ metal: CGFloat, _ rough: CGFloat, geometry: String = geometryMod, grain: Float = 14) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor.white
        m.metalness.contents = metal
        m.roughness.contents = rough
        m.shaderModifiers = [.geometry: geometry, .surface: Forge.arguments + surfaceMod]
        Forge.dress(m, layer: grain)
        return m
    }
    static let matte = base(0, 0.86, grain: 0)
    static let gloss: SCNMaterial = { let m = base(0, 0.32); m.clearCoat.contents = 0.5; m.clearCoatRoughness.contents = 0.12; return m }()
    static let metal = base(1.0, 0.34, grain: 15)
    static let foliage: SCNMaterial = { let m = base(0, 0.95, geometry: foliageMod, grain: 10); m.isDoubleSided = false; return m }()
    static let glow: SCNMaterial = {
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = UIColor.white; m.multiply.intensity = 1
        m.shaderModifiers = [.fragment: "_output.color.rgb *= 3.2;"]
        return m
    }()
    static let glass: SCNMaterial = {
        let m = base(0, 0.06); m.transparency = 0.62; m.transparencyMode = .dualLayer; m.setValue(NSNumber(value: 0), forKey: "wear")
        m.shaderModifiers?[.surface] = Forge.arguments + surfaceMod.replacingOccurrences(of: "_surface.diffuse.rgb = c * shade;\n        // Shared", with: """
        _surface.diffuse.rgb = c * shade;
        float2 q = in.wpos.xz * 1.7; float t = scn_frame.time;
        _surface.normal = normalize(_surface.normal + 0.05 * float3(sin(q.x * 2.0 + t * 1.7) + sin(q.y * 3.1 - t * 1.3), cos(q.y * 2.4 + t * 1.5), 0.0));
        // Shared
        """)
        return m
    }()
    static func of(_ f: Finish) -> SCNMaterial {
        switch f { case .matte: return matte; case .gloss: return gloss; case .metal: return metal; case .glow: return glow; case .foliage: return foliage; case .glass: return glass }
    }
    /// Blaster plastics
    static let plasticMatte = base(0, 0.6)
    static let plasticMetal: SCNMaterial = { let m = base(0.8, 0.28, grain: 15); m.clearCoat.contents = 0.6; return m }()
    static let plasticClear: SCNMaterial = { let m = base(0, 0.12); m.transparency = 0.72; m.clearCoat.contents = 1.0; return m }()

    static func flatGlow(_ c: UIColor, alpha: CGFloat = 1, add: Bool = false, doubleSided: Bool = false) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = c; m.transparency = alpha; m.isDoubleSided = doubleSided
        if add { m.blendMode = .add; m.writesToDepthBuffer = false }
        return m
    }
}
