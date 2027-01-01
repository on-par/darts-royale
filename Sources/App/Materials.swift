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
        if (pat == 8) { // stripes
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
        } else if (pat == 0) {
            shade = 0.97 + 0.05 * dr_noise(uv * 4.0);
        }
        _surface.diffuse.rgb = c * shade;
        // Shared surface maps: height-derived normals, roughness, lightness and the colours a surface brings of its own. Siding, brick, planks and the rest are all in these
        bool stuff = pat == 18 || pat == 19 || (pat >= 25 && pat <= 29);
        int lay = pat >= 1 && pat <= 8 ? pat : pat == 10 ? 10 : pat == 11 ? 5 : pat >= 12 && pat <= 17 ? pat + 5 : pat == 19 || pat == 27 || pat == 28 ? 15 : stuff ? 14 : int(grain + 0.5); bool thing = lay == 14 || lay == 15 || lay >= 21;      // a thing you hold, not a thing that stands in the weather
        if (in.pat.x < 50.0) {
            float3 T = an.y > 0.7 ? float3(1, 0, 0) : (an.x > an.z ? float3(0, 0, 1) : float3(1, 0, 0)), B = an.y > 0.7 ? float3(0, 0, 1) : float3(0, 1, 0); float2 q = uv;
            if ((pat == 3 || pat == 17) && an.y > 0.7) { q = uv.yx; float3 t = T; T = B; B = t; }
            if (pat == 4) { bool side = an.x > an.z; q = float2(side ? in.wpos.z : in.wpos.x, in.wpos.y); T = side ? float3(0, 0, 1) : float3(1, 0, 0); B = float3(0, 1, 0); }
            if (pat == 7 && an.y > 0.7) { q = in.wpos.xz; }
            const float2 rep[23] = { float2(1.5), float2(1.6, 1.4545), float2(2, 1.4545), float2(2, 1.6), float2(2, 1.6), float2(2.5), float2(3), float2(1.6), float2(0.35), float2(2.6), float2(1.1), float2(2.2), float2(2.4), float2(2.5), float2(0.14), float2(0.4), float2(3.7), float2(2.4), float2(0.9, 1.8), float2(1.2), float2(2.4, 1.6), float2(0.06), float2(0.048) };
            constexpr sampler ds(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
            \(Forge.depthTable)
            // What this part is made of, where that is not the finish of the whole mesh (Stuff in Mesh.swift): roughness, metalness, clear coat
            if (stuff) { float3 made = pat == 18 ? float3(0.06, 0.0, 1.0) : pat == 19 ? float3(0.12, 1.0, 0.0) : pat == 25 ? float3(0.42, 0.45, 1.0) : pat == 26 ? float3(0.80, 0.0, 0.0) : pat == 27 ? float3(0.30, 1.0, 0.0) : pat == 28 ? float3(0.24, 1.0, 0.0) : float3(0.95, 0.0, 0.0); _surface.roughness = made.x; _surface.metalness = made.y; _surface.clearCoat = made.z; }
            float2 size = rep[lay], gx = dfdx(q) / size, gy = dfdy(q) / size; float near = 1.0 - smoothstep(14.0, 26.0, length(_surface.position));
            if (steps > 0.0 && near > 0.0 && lay > 0 && lay != 8 && lay != 10 && !thing) { // looks down into the height map, so bricks stand in front of their mortar
                float3 Vo = normalize((scn_node.inverseModelViewTransform * float4(_surface.view, 0.0)).xyz), V = float3(dot(Vo, T), dot(Vo, B), dot(Vo, normalize(in.wnrm))); float deep = deeps[lay] * 2.0 * near;
                \(Forge.sink)
            }
            float4 tr = traits.sample(ds, q / size, lay, gradient2d(gx, gy)); _surface.ambientOcclusion *= mix(1.0, tr.g, min(relief, 1.0) * depths); _surface.diffuse.rgb *= mix(1.0, tr.g, min(relief, 1.0) * depths * 0.35);
            float4 dt = detail.sample(ds, q / size, lay, gradient2d(gx, gy)); float2 nn = (dt.xy * 2.0 - 1.0) * relief; nn = select(nn, float2(0.0), abs(nn) < 0.006);
            float3 on = normalize(in.wnrm); float3 bend = T * nn.x + B * nn.y;
            float4 hu = hues.sample(ds, q / size, lay, gradient2d(gx, gy)); _surface.diffuse.rgb = _surface.diffuse.rgb * dt.a * 2.0 * (1.0 - hu.a) + hu.rgb * hu.rgb;      // mortar, bare wood, rust, moss: colours the surface brings of its own
            _surface.roughness = stuff || lay == int(grain + 0.5) ? saturate(_surface.roughness * dt.b * 1.18) : (_surface.roughness < 0.5 ? dt.b * 0.62 : dt.b);
            if (lay == 7) {      // sheet with no colour to speak of is bare galvanised steel between its rust. Coloured sheet is painted
                float3 k = _surface.diffuse.rgb; float most = max(k.r, max(k.g, k.b)), least = min(k.r, min(k.g, k.b)), pale = tr.b * (1.0 - smoothstep(0.16, 0.40, (most - least) / max(most, 0.02) * (1.0 - hu.a))) * depths * 0.7;
                _surface.metalness = max(_surface.metalness, pale); _surface.diffuse.rgb = mix(k, mix(k, float3(0.46, 0.48, 0.50) * dt.a * 2.0, 0.55), pale);
            }
            if (pat == 25) { float2 f = float2(dr_hash(floor(q * 260.0)), dr_hash(floor(q * 260.0) + 7.0)) - 0.5; bend += (T * f.x + B * f.y) * 0.10 * (1.0 - smoothstep(0.3, 1.0, (abs(gx.x) + abs(gy.x)) * size.x * 260.0)); }      // flakes of metal in car paint
            if (!thing && lay != 10 && wear > 0.0) {      // no wall is one colour: patches a few metres across hide the repeat, and rain leaves runs down anything upright
                _surface.diffuse.rgb *= 1.0 + wear * 0.22 * (dr_noise(uv * 0.23 + 3.1) * 0.6 + dr_noise(uv * 0.71) * 0.4 - 0.5);
                if (an.y < 0.7) { float run = smoothstep(0.26, 0.60, dr_noise(float2(uv.x * 2.6, uv.y * 0.22)) * dr_noise(float2(uv.x * 9.0, uv.y * 0.5 + 7.0))) * wear; _surface.diffuse.rgb *= 1.0 - 0.17 * run; _surface.roughness = min(1.0, _surface.roughness + 0.10 * run); }
            }
            if (wear > 0.0 && pat != 10) { // nothing is clean: one map of wear, turned off the pattern's grid so the two never line up
                float worn = wear * (pat == 18 || pat == 19 || pat == 25 ? 0.2 : 1.0);      // paint, chrome and window glass get polished: at full strength the grime reads as camouflage
                float4 w = detail.sample(ds, float2(q.x * 0.8 + q.y * 0.6, q.y * 0.8 - q.x * 0.6) / (thing ? 0.35 : 3.7), 16); float shiny = 1.0 - smoothstep(0.3, 0.62, _surface.roughness), grime = w.a * worn, smear = (w.b - 0.5) * worn, metal = _surface.metalness;
                float2 sc = (w.xy * 2.0 - 1.0) * worn * (0.25 + shiny); sc = select(sc, float2(0.0), abs(sc) < 0.006); bend += (T * 0.8 + B * 0.6) * sc.x + (B * 0.8 - T * 0.6) * sc.y;      // scuffs show most on what shines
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
