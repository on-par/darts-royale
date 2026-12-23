"""Turns one MakeHuman (CC0) character into the game's cast: six faces, each with interchangeable clothes, hair and headgear.

    blender -b --factory-startup -P tools/build_people.py -- <mpfb.glb> <output folder>

Everything is computed in Blender's space (z up, facing -y) and written in the game's (y up, facing -z).
"""
import bpy, bmesh, sys, json, math, os
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

SRC, OUT = sys.argv[sys.argv.index('--') + 1:][:2]
os.makedirs(OUT, exist_ok=True)
BONES = ['Hips', 'Spine', 'Spine1', 'Spine2', 'Neck', 'Head', 'LeftShoulder', 'LeftArm', 'LeftForeArm', 'LeftHand', 'RightShoulder', 'RightArm', 'RightForeArm', 'RightHand',
         'LeftUpLeg', 'LeftLeg', 'LeftFoot', 'LeftToeBase', 'RightUpLeg', 'RightLeg', 'RightFoot', 'RightToeBase']
MATS = ['skin', 'shirt', 'pants', 'hair', 'eye', 'gear', 'hard', 'shoe', 'helmet', 'lens', 'beacon', 'p1', 'p2', 'p3', 'p4', 'cap', 'fuzz', 'brow', 'knit']
B = {b: i for i, b in enumerate(BONES)}; M = {m: i for i, m in enumerate(MATS)}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
heads0 = {b.name: np.array(arm.matrix_world @ b.head_local) for b in arm.data.bones}
parent = {b.name: b.parent.name if b.parent else None for b in arm.data.bones}
def target(n):
    while n not in B: n = parent[n]
    return B[n]
srgb = lambda h: np.array([((h >> s & 255) / 255) for s in (16, 8, 0)])
lin = lambda c: np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
gauss = lambda x, m, s: np.exp(-((x - m) / s) ** 2 / 2)

class Geo:
    """Triangle soup with shared vertices: v, per-corner uv, per-face material, weights, vertex colour."""
    def __init__(s, v, f, uv, mat, w, col=None):
        s.v, s.f, s.uv, s.mat, s.w = np.asarray(v, float), np.asarray(f, int), np.asarray(uv, float), np.asarray(mat, int), np.asarray(w, float)
        s.col = np.ones((len(s.v), 3)) if col is None else np.asarray(col, float)
def grab(name):
    o = next(o for o in bpy.data.objects if o.type == 'MESH' and name in o.name) if name != 'Human' else bpy.data.objects['Human']
    me = o.data; me.calc_loop_triangles(); mw = np.array(o.matrix_world)
    n = len(me.vertices); v = np.empty(n * 3); (me.shape_keys.key_blocks[0].data if me.shape_keys else me.vertices).foreach_get('co', v); v = v.reshape(-1, 3) @ mw[:3, :3].T + mw[:3, 3]
    f = np.empty(len(me.loop_triangles) * 3, int); me.loop_triangles.foreach_get('vertices', f)
    l = np.empty(len(f), int); me.loop_triangles.foreach_get('loops', l)
    uv = np.empty(len(me.loops) * 2); me.uv_layers[0].data.foreach_get('uv', uv)
    raw = {}
    w = np.zeros((n, len(BONES)))
    for vx in me.vertices:
        for g in vx.groups:
            nm = o.vertex_groups[g.group].name
            if nm in parent: w[vx.index, target(nm)] += g.weight; raw.setdefault(nm, np.zeros(n))[vx.index] = g.weight
    w /= np.maximum(w.sum(1, keepdims=True), 1e-6)
    keys = {}
    if me.shape_keys:
        for k in me.shape_keys.key_blocks[1:]:
            c = np.empty(n * 3); k.data.foreach_get('co', c); keys[k.name] = c.reshape(-1, 3) @ mw[:3, :3].T + mw[:3, 3] - v
    img = next((nd.image for nd in o.data.materials[0].node_tree.nodes if nd.type == 'TEX_IMAGE' and 'normal' not in nd.image.name.lower()), None)
    # glTF splits vertices at seams: weld so smoothing, decimation and remeshing see one surface
    key = np.round(v, 5); _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.ravel()
    g = Geo(v[first], inv[f.reshape(-1, 3)], uv.reshape(-1, 2)[l].reshape(-1, 3, 2), np.zeros(len(f) // 3), w[first])
    g.raw = {k: x[first] for k, x in raw.items()}; g.keys = {k: x[first] for k, x in keys.items()}; g.img = img
    ok = (g.f[:, 0] != g.f[:, 1]) & (g.f[:, 1] != g.f[:, 2]) & (g.f[:, 0] != g.f[:, 2]); g.f, g.uv, g.mat = g.f[ok], g.uv[ok], g.mat[ok]
    return g
body, suit, eyes, brows, lashes, hair = [grab(n) for n in ('Human', 'casualsuit', 'high-poly', 'eyebrows', 'eyelashes', 'ponytail')]

# The eyes come with a clear outer shell that would hide the iris
k = eyes.uv[:, :, 0].min(1) < .87; k |= eyes.uv[:, :, 1].min(1) > .2; eyes.f, eyes.uv, eyes.mat = eyes.f[k], eyes.uv[k], eyes.mat[k]

def curl(g, pos):
    """Close both hands around a grip and bake it, so the game needs no finger bones."""
    out = g.v.copy()
    for side in ('Left', 'Right'):
        h = side + 'Hand'; along = pos[h + 'Middle1'] - pos[h]; across = pos[h + 'Index1'] - pos[h + 'Pinky1']
        palm = np.cross(along, across); palm /= np.linalg.norm(palm)
        if np.dot(palm, pos[h + 'Middle3'] - pos[h + 'Middle1']) < 0: palm = -palm
        for fing, ang in (('Index', (38, 50, 25) if side == 'Right' else (52, 58, 34)), ('Middle', (58, 62, 36)), ('Ring', (60, 64, 38)), ('Pinky', (62, 66, 40)), ('Thumb', (8, 22, 26))):
            chain = [f'{h}{fing}{i}' for i in (1, 2, 3)]; A = np.eye(4); mats = []
            d = pos[chain[2]] - pos[chain[0]]; d /= np.linalg.norm(d); ax = np.cross(d, palm) if fing != 'Thumb' else np.cross(d, palm * .5 - across / np.linalg.norm(across)); ax /= np.linalg.norm(ax)
            for c, a in zip(chain, ang):
                a = math.radians(a); K = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]]); R = np.eye(3) + math.sin(a) * K + (1 - math.cos(a)) * K @ K
                T = np.eye(4); T[:3, :3] = R; T[:3, 3] = pos[c] - R @ pos[c]; A = A @ T; mats.append(A.copy())
            for c, X in zip(chain, mats):
                if c in g.raw: out += g.raw[c][:, None] * (g.v @ X[:3, :3].T + X[:3, 3] - g.v)
    return out
body.v = curl(body, heads0)

def field(p, w, P):
    """The shape of a person as a smooth field, applied alike to skin, clothes and joints."""
    p = p.copy(); x, y, z = p[:, 0].copy(), p[:, 1].copy(), p[:, 2].copy(); s = np.sign(x); ax = np.abs(x); m = P['male']
    arm = w[:, [B[b] for b in BONES if ('Arm' in b or 'Hand' in b)]].sum(1); leg = w[:, [B[b] for b in BONES if ('Leg' in b or 'Foot' in b or 'Toe' in b)]].sum(1); head = w[:, B['Head']] + w[:, B['Neck']] * .5
    tor = np.clip(1 - arm - leg - head, 0, 1)
    if m:
        bust = gauss(z, 1.265, .06) * smooth(-.075, -.125, y) * smooth(.2, .13, ax) * (1 - arm)
        y += bust * .034 * m
        x += s * (.024 * smooth(1.18, 1.38, z) * smooth(.02, .15, ax) * (1 - head)) * m                       # shoulders
        x *= 1 + (.10 * gauss(z, 1.12, .07) - .045 * gauss(z, .93, .07)) * tor * m                            # waist, hips
        y += y * .06 * gauss(z, 1.33, .12) * tor * m
        nk = gauss(z, 1.50, .045) * smooth(.12, .06, ax) * (1 - arm); x *= 1 + .13 * nk * m; y += (y + .01) * .10 * nk * m
    f = head * smooth(1.52, 1.56, z); front = smooth(-.02, -.09, y)
    x *= 1 + f * (P['jaw'] * gauss(z, 1.578, .022) + P['cheek'] * gauss(z, 1.635, .02))
    y += -f * front * (P['chin'] * gauss(z, 1.560, .013) * gauss(x, 0, .025) + P['brow'] * gauss(z, 1.682, .010) * smooth(.055, .03, ax) + P['nose'] * gauss(z, 1.628, .014) * gauss(x, 0, .012))
    z += -f * front * (P['chin'] * .6 * gauss(z, 1.552, .013) * gauss(x, 0, .03))
    x += s * f * front * P['nosew'] * gauss(z, 1.618, .008) * gauss(ax, .014, .008)
    b = P['build']; x += (x * .12 * b) * tor * gauss(z, 1.1, .16); y += (y * .16 * b) * tor * gauss(z, 1.1, .16)
    return np.stack([x, y, z], 1)

# --- building blocks -----------------------------------------------------------------------------------------------
def onehot(n, b): w = np.zeros((n, len(BONES))); w[:, B[b]] = 1; return w
def planar(v, f):
    """Texture coordinates in metres from the dominant plane, for tiled fabric."""
    a, b, c = v[f[:, 0]], v[f[:, 1]], v[f[:, 2]]; n = np.abs(np.cross(b - a, c - a)); k = n.argmax(1); t = v[f]
    return np.where((k == 0)[:, None, None], t[:, :, [1, 2]], np.where((k == 1)[:, None, None], t[:, :, [0, 2]], t[:, :, [0, 1]])) * 9
def part(v, f, mat, w, col=(1, 1, 1)):
    v = np.asarray(v, float); f = np.asarray(f, int)
    return Geo(v, f, planar(v, f), np.full(len(f), M[mat]), w if isinstance(w, np.ndarray) else onehot(len(v), w), np.tile(np.asarray(col, float), (len(v), 1)))
def quads(q): q = np.asarray(q); return np.concatenate([q[:, [0, 1, 2]], q[:, [0, 2, 3]]])
def join(gs):
    v, f, off = [], [], 0
    for g in gs: v.append(g.v); f.append(g.f + off); off += len(g.v)
    return Geo(np.concatenate(v), np.concatenate(f), np.concatenate([g.uv for g in gs]), np.concatenate([g.mat for g in gs]), np.concatenate([g.w for g in gs]), np.concatenate([g.col for g in gs]))
def box(c, size, axes, mat, w, col, bev=.006):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
    for vx in bm.verts: vx.co = Vector([vx.co[i] * size[i] for i in range(3)])
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(bev, min(size) * .45), segments=2, affect='EDGES', profile=.6); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.verts.index_update()
    v = np.array([vx.co[:] for vx in bm.verts]); f = np.array([[q.index for q in fc.verts] for fc in bm.faces]); bm.free()
    return part(v @ np.array(axes) + np.asarray(c), f, mat, w, col)
def shell(grid, normal, thick, mat, w, col, closed=True, jag=None):
    """A sheet with thickness from a grid of points (rows, columns, 3)."""
    r, c = grid.shape[:2]; o = (grid + normal * thick).reshape(-1, 3); i = grid.reshape(-1, 3); n = r * c; q = []
    cc = c if closed else c - 1; at = lambda a, b: a * c + b % c
    for a in range(r - 1):
        for b in range(cc): q += [[at(a, b), at(a, b + 1), at(a + 1, b + 1), at(a + 1, b)], [n + at(a, b), n + at(a + 1, b), n + at(a + 1, b + 1), n + at(a, b + 1)]]
    for b in range(cc): q += [[at(0, b), n + at(0, b), n + at(0, b + 1), at(0, b + 1)], [at(r - 1, b), at(r - 1, b + 1), n + at(r - 1, b + 1), n + at(r - 1, b)]]
    if not closed:
        for a in range(r - 1): q += [[at(a, 0), at(a + 1, 0), n + at(a + 1, 0), n + at(a, 0)], [at(a, c - 1), n + at(a, c - 1), n + at(a + 1, c - 1), at(a + 1, c - 1)]]
    return part(np.concatenate([o, i]), quads(q), mat, w, col)

def islands(g):
    p = np.arange(len(g.v))
    while True:
        q = p.copy(); m = q[g.f].min(1)
        for k in range(3): np.minimum.at(q, g.f[:, k], m)
        q = q[q]
        if (q == p).all(): return p
        p = q
def blades(g, v, centre, col, width, every=1):
    """Hair modelled as thousands of tubes, rebuilt as one tapered blade each. `every` thins them out for distance."""
    isl = islands(g)[g.f[:, 0]]; vs, fs = [], []
    for k, i in enumerate(np.unique(isl)):
        if k % every: continue
        q = v[np.unique(g.f[isl == i])]; c = q.mean(0); ax = np.linalg.svd(q - c, full_matrices=False)[2][0]; t = (q - c) @ ax
        lo, hi = q[t <= np.percentile(t, 15)], q[t >= np.percentile(t, 85)]; mid = q[np.abs(t) < np.ptp(t) * .25]; mid = mid.mean(0) if len(mid) else c
        if np.ptp(lo, axis=0).sum() < np.ptp(hi, axis=0).sum(): lo, hi = hi, lo
        a, b = lo.mean(0), hi.mean(0); out = c - centre; sd = np.cross(b - a, out); sd *= width * every ** .7 / max(np.linalg.norm(sd), 1e-9); n = len(vs)
        vs += [a - sd, a + sd, mid + sd * .8, mid - sd * .8, b]
        tri = [[n, n + 1, n + 2], [n, n + 2, n + 3], [n + 3, n + 2, n + 4]]
        if np.dot(np.cross(vs[n + 1] - vs[n], vs[n + 2] - vs[n]), out) < 0: tri = [t[::-1] for t in tri]
        fs += tri
    return part(vs, fs, 'brow', 'Head', col)

def decimate(g, faces):
    """Collapse to a face budget, carrying uv, weights, colours and materials through Blender."""
    me = bpy.data.meshes.new('d'); me.from_pydata(g.v.tolist(), [], g.f.tolist()); o = bpy.data.objects.new('d', me); bpy.context.scene.collection.objects.link(o)
    if len(me.polygons) != len(g.f): raise SystemExit('degenerate faces')
    me.uv_layers.new(name='u').data.foreach_set('uv', g.uv.reshape(-1)); me.polygons.foreach_set('material_index', g.mat.astype('i4'))
    for m in MATS: me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
    me.polygons.foreach_set('material_index', g.mat.astype('i4'))
    for k in range(3): a = me.attributes.new('c%d' % k, 'FLOAT', 'POINT'); a.data.foreach_set('value', g.col[:, k])
    for b in range(len(BONES)):
        if g.w[:, b].max() > 1e-4:
            vg = o.vertex_groups.new(name=BONES[b])
            for i in np.nonzero(g.w[:, b] > 1e-4)[0]: vg.add([int(i)], float(g.w[i, b]), 'REPLACE')
    if faces < len(g.f):
        md = o.modifiers.new('d', 'DECIMATE'); md.ratio = faces / len(g.f); md.use_collapse_triangulate = True; md.delimit = {'MATERIAL'}
    ev = o.evaluated_get(bpy.context.evaluated_depsgraph_get()); m2 = ev.to_mesh(); m2.calc_loop_triangles()
    m2.set_sharp_from_angle(angle=math.radians(50))
    n = len(m2.vertices); v = np.empty(n * 3); m2.vertices.foreach_get('co', v); T = len(m2.loop_triangles)
    f = np.empty(T * 3, int); m2.loop_triangles.foreach_get('vertices', f); l = np.empty(T * 3, int); m2.loop_triangles.foreach_get('loops', l); mi = np.empty(T, int); m2.loop_triangles.foreach_get('material_index', mi)
    uv = np.empty(len(m2.loops) * 2); m2.uv_layers[0].data.foreach_get('uv', uv); nr = np.empty(len(m2.loops) * 3); m2.corner_normals.foreach_get('vector', nr)
    col = np.stack([np.array([d.value for d in m2.attributes['c%d' % k].data]) for k in range(3)], 1); w = np.zeros((n, len(BONES)))
    names = [vg.name for vg in o.vertex_groups]
    for vx in m2.vertices:
        for gg in vx.groups: w[vx.index, B[names[gg.group]]] = gg.weight
    r = (v.reshape(-1, 3), f, uv.reshape(-1, 2)[l], nr.reshape(-1, 3)[l], mi, w, col)
    ev.to_mesh_clear(); bpy.data.objects.remove(o); bpy.data.meshes.remove(me)
    return r

def merge(a, b): return tuple(np.concatenate([x, y + len(a[0]) if k == 1 else y]) for k, (x, y) in enumerate(zip(a, b)))
def pack(r, blob):
    v, f, uv, nr, mi, w, col = r
    idx4 = np.argsort(-w, 1)[:, :4]; w4 = np.take_along_axis(w, idx4, 1); w4 /= np.maximum(w4.sum(1, keepdims=True), 1e-6)
    G = lambda a: np.stack([-a[:, 0], a[:, 2], a[:, 1]], 1)
    rows = np.concatenate([G(v)[f], G(nr), np.stack([uv[:, 0], 1 - uv[:, 1]], 1), col[f], w4[f], idx4[f]], 1).astype('f4')
    _, first, inv = np.unique(np.round(rows, 4), axis=0, return_index=True, return_inverse=True); rows = rows[first]; inv = inv.ravel()
    at = lambda a: (blob.append(a.tobytes()), sum(map(len, blob[:-1])))[1]
    d = {'n': len(rows), 'verts': at(rows[:, :15].astype('<f4')), 'bones': at(rows[:, 15:19].astype('<u2')), 'parts': []}
    tri = inv.reshape(-1, 3)
    for m in range(len(MATS)):
        t = tri[mi == m]
        if len(t): d['parts'].append({'mat': MATS[m], 'count': len(t), 'at': at(t.astype('<u4'))})
    return d

# --- one person ----------------------------------------------------------------------------------------------------
DARK, STRAP, STEEL, FOAM = lin(srgb(0x3A3F45)), lin(srgb(0x565D63)), lin(srgb(0x8C949C)), lin(srgb(0xF26A21))
def person(P):
    bv, sv, hv = field(body.v, body.w, P), field(suit.v, suit.w, P), field(hair.v, hair.w, P)
    sv[:, 2] -= .050 * smooth(.45, .09, sv[:, 2])   # trousers reach the shoes
    J = {n: field(heads0[n][None], onehot(1, n), P)[0] for n in BONES}
    # arms a little heavier on men
    top = suit.v[:, 2] > .955
    bvh = lambda v, f: BVHTree.FromPolygons(v.tolist(), f.tolist())
    suitB, bodyB = bvh(sv, suit.f), bvh(bv, body.f)
    kd = KDTree(len(sv)); [kd.insert(p, i) for i, p in enumerate(sv.tolist())]; kd.balance()
    kb = KDTree(len(bv)); [kb.insert(p, i) for i, p in enumerate(bv.tolist())]; kb.balance()
    def near(v, tree, src, only=None, k=10):
        o = np.zeros((len(v), len(BONES)))
        for i, p in enumerate(np.asarray(v).tolist()):
            for _, j, d in tree.find_n(p, k): o[i] += src[j] / (d + .01)
        if only:
            mask = np.zeros(len(BONES)); mask[[B[b] for b in only]] = 1; o = o * mask + 1e-9 * mask
        return o / o.sum(1, keepdims=True)
    spine = ['Hips', 'Spine', 'Spine1', 'Spine2']
    mods = {}   # name -> geometry, or one ready mesh per distance
    def into(name): return mods.setdefault(name, [])
    parts = into('base')

    # Skin: only what shows
    nrm = np.zeros_like(bv); fn = np.cross(bv[body.f[:, 1]] - bv[body.f[:, 0]], bv[body.f[:, 2]] - bv[body.f[:, 0]])
    for k in range(3): np.add.at(nrm, body.f[:, k], fn)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    hand = body.w[:, B['LeftHand']] + body.w[:, B['RightHand']]; foot = body.w[:, [B[b] for b in ('LeftFoot', 'RightFoot', 'LeftToeBase', 'RightToeBase')]].sum(1)
    hid = np.zeros(len(bv), bool)
    for i in range(len(bv)):
        if bv[i, 2] < 1.47 and hand[i] < .5:
            h = suitB.ray_cast(bv[i] - nrm[i] * .004, nrm[i], .05); hid[i] = h[0] is not None
    hid |= bv[:, 2] < .115
    keep = ~hid[body.f].all(1); gl = (hand[body.f] > .55).all(1)
    f = body.f[keep & ~gl]; parts.append(Geo(bv, f, body.uv[keep & ~gl], np.full(len(f), M['skin']), body.w))
    # Gloves
    f = body.f[keep & gl]; parts.append(part(bv + nrm * .0022, f, 'gear', body.w, lin(srgb(P['glove']))))

    # A wrist strap hides the ragged line where glove meets skin
    edge = keep & ~gl & (hand[body.f] > .55).any(1); wr = BVHTree.FromPolygons(bv.tolist(), body.f[body.w[:, [B['LeftForeArm'], B['RightForeArm'], B['LeftHand'], B['RightHand']]].sum(1)[body.f].min(1) > .5].tolist())
    for s, sg in (('Left', 1), ('Right', -1)):
        e, h = J[s + 'ForeArm'], J[s + 'Hand']; ax = (h - e) / np.linalg.norm(h - e); ev_ = bv[np.unique(body.f[edge])]; ev_ = ev_[(ev_[:, 0] * sg > 0) & (ev_[:, 2] < 1.4)]; q = (ev_ - h) @ ax; lo, hi = np.percentile(q, 2) - .006, np.percentile(q, 98) + .006
        e1 = np.cross(ax, [0, 1., 0]); e1 /= np.linalg.norm(e1); e2 = np.cross(ax, e1); mid = h + (ev_ - h - np.outer(q, ax)).mean(0); R_ = np.zeros((6, 40)); n = np.zeros((6, 40, 3)); g = n.copy()
        for a in range(6):
            for t in range(40):
                d = e1 * math.cos(t * math.tau / 40) + e2 * math.sin(t * math.tau / 40); hit = wr.ray_cast(mid + ax * (lo + (hi - lo) * a / 5) + d * .07, -d, .07); R_[a, t] = .07 - hit[3] if hit[0] is not None else .03; n[a, t] = d
        for _ in range(2): R_ = np.maximum(R_, (np.roll(R_, 1, 1) + 2 * R_ + np.roll(R_, -1, 1)) / 4)
        for a in range(6): g[a] = mid + ax * (lo + (hi - lo) * a / 5) + n[a] * (R_[a][:, None] + .0026)
        if np.dot(np.cross(g[0, 1] - g[0, 0], g[1, 0] - g[0, 0]), n[0, 0]) < 0: g, n = g[:, ::-1], n[:, ::-1]
        if P['id'] == 'f1': print('STRAP', s, round((hi - lo) * 1000), 'mm wide, radius', R_.min().round(3), R_.max().round(3))
        w_ = np.zeros((480, len(BONES))); k = np.repeat(np.linspace(0, 1, 6), 40) * .5 + .3; k = np.concatenate([k, k]); w_[:, B[s + 'Hand']] = k; w_[:, B[s + 'ForeArm']] = 1 - k; parts.append(shell(g, n, .0024, 'gear', w_, lin(srgb(P['glove'])) * 1.5))

    # Clothes. Sleeves and hems get the shirt or trouser colour in the game.
    ft = top[suit.f].all(1); sn = np.zeros_like(sv); fn = np.cross(sv[suit.f[:, 1]] - sv[suit.f[:, 0]], sv[suit.f[:, 2]] - sv[suit.f[:, 0]])
    for k in range(3): np.add.at(sn, suit.f[:, k], fn)
    sn /= np.maximum(np.linalg.norm(sn, axis=1, keepdims=True), 1e-9)
    loose = .003 + .007 * P['male'] * top * smooth(1.3, 1.0, sv[:, 2]) + (.006 + .008 * P['male']) * ~top * smooth(.95, .5, sv[:, 2])
    cv = sv + sn * loose[:, None]
    into('top0').append(Geo(cv, suit.f[ft], suit.uv[ft], np.full(ft.sum(), M['shirt']), suit.w)); into('bot0').append(Geo(cv, suit.f[~ft], suit.uv[~ft], np.full((~ft).sum(), M['pants']), suit.w))
    # The suit is a T-shirt. Long sleeves are tubes grown off the arm: close-fitting, or heavy with folds and a ribbed cuff
    def sleeve(s, loose, folds, t1, rows=44, cols=36, thick=.0025, col=(1, 1, 1), t0=.42, rib=0., tuck=0.):
        a, e, h = J[s + 'Arm'], J[s + 'ForeArm'], J[s + 'Hand']; l1, l2 = np.linalg.norm(e - a), np.linalg.norm(h - e); d1, d2 = (e - a) / l1, (h - e) / l2; g = np.zeros((rows, cols, 3)); n = g.copy(); ref = np.cross(d1, d2); ref /= np.linalg.norm(ref)
        for i in range(rows):
            q = t0 + (t1 - t0) * i / (rows - 1); u = np.clip((q - 1) / .5 + .5, 0, 1); u = u * u * (3 - 2 * u); d = d1 * (1 - u) + d2 * u; d /= np.linalg.norm(d); o = a + d1 * l1 * min(q, 1) + d2 * l2 * max(q - 1, 0); f1 = ref; f2 = np.cross(d, f1)
            for k in range(cols):
                th = k * math.tau / cols; w_ = f1 * math.cos(th) + f2 * math.sin(th); hit = bodyB.ray_cast(o + w_ * .10, -w_, .10); rr = min(max(.10 - hit[3], .024), .062) if hit[0] is not None else .045
                g[i, k] = o; n[i, k] = w_; g[i, k] = o + w_ * rr
        R_ = np.linalg.norm(g - g.mean(1, keepdims=True), axis=2)
        for _ in range(6): R_[1:-1] = (R_[:-2] + 2 * R_[1:-1] + R_[2:]) / 4; R_ = (np.roll(R_, 1, 1) + 2 * R_ + np.roll(R_, -1, 1)) / 4
        cen = g.mean(1, keepdims=True); i_, k_ = np.mgrid[0:rows, 0:cols]; q = t0 + (t1 - t0) * i_ / (rows - 1); th = k_ * math.tau / cols
        crease = np.sin(q * 26 + np.sin(th * 2 + q * 5) * 1.3) * (.5 + .5 * np.sin(th + q * 9)) * (.35 + gauss(q, 1.0, .16) + .8 * gauss(q, t1 - .12, .12))
        g = cen + n * (R_ + loose * smooth(t0 - .05, t0 + .2, q) * (1 - tuck * smooth(t1 - .10, t1, q)) + folds * crease + rib * (k_ % 2))[:, :, None]
        if np.dot(np.cross(g[0, 1] - g[0, 0], g[1, 0] - g[0, 0]), n[0, 0]) < 0: g, n, k_ = g[:, ::-1], n[:, ::-1], k_[:, ::-1]
        return shell(g, n, thick, 'knit', near(np.concatenate([g.reshape(-1, 3)] * 2), kb, body.w, [s + b for b in ('Shoulder', 'Arm', 'ForeArm', 'Hand')], 8), col)
    slim = cv.copy()
    for s in ('Left', 'Right'):
        a, ax = J[s + 'Arm'], J[s + 'ForeArm'] - J[s + 'Arm']; L = np.linalg.norm(ax); ax = ax / L; t = (cv - a) @ ax / L; own = suit.w[:, [B[s + b] for b in ('Arm', 'ForeArm', 'Hand')]].sum(1) > .35; rad_ = cv - a - np.outer((cv - a) @ ax, ax); slim -= rad_ * (.30 * smooth(.42, .60, t) * own)[:, None]
    shirt0 = Geo(slim, suit.f[ft], suit.uv[ft], np.full(ft.sum(), M['shirt']), suit.w)
    into('top1').append(shirt0); into('top2').append(Geo(slim + sn * ((.010 * smooth(1.04, .99, cv[:, 2])) * top)[:, None], suit.f[ft], suit.uv[ft], np.full(ft.sum(), M['shirt']), suit.w))
    for s in ('Left', 'Right'):
        into('top1').append(sleeve(s, .0055, .0016, 1.86)); into('top1').append(sleeve(s, .0062, 0, 1.885, 5, 36, .0035, (.8, .8, .8), 1.80))
        into('top2').append(sleeve(s, .0125, .0042, 1.80, tuck=.45)); into('top2').append(sleeve(s, .0055, 0, 1.90, 8, 48, .004, (.78, .78, .78), 1.76, .0016))
    rows, cols = 13, 40; g = np.zeros((rows, cols, 3)); nk = bv[(np.abs(bv[:, 2] - 1.475) < .015)]; cy, rx_, ry_ = (nk[:, 1].min() + nk[:, 1].max()) / 2, np.abs(nk[:, 0]).max(), np.ptp(nk[:, 1]) / 2
    for i in range(cols):
        th = i * math.tau / cols; bk = .5 - .5 * math.cos(th); w0 = .005 + .042 * bk ** 1.5; h0 = .022 + .020 * bk ** 1.3   # 0 = front
        for j in range(rows):
            u = j / rows * math.tau; dr = w0 * (1 + math.cos(u)) + .008 + .008 * bk; dz = h0 * math.sin(u) * (1 + .25 * math.sin(3 * th)) - .035 * bk * (1 + math.cos(u)) / 2
            g[j, i] = [math.sin(th) * (rx_ + dr), cy - math.cos(th) * (ry_ + dr), 1.462 - .004 * bk + dz + .003 * math.sin(7 * th + u * 2)]
    q = [[j * cols + i, j * cols + (i + 1) % cols, (j + 1) % rows * cols + (i + 1) % cols, (j + 1) % rows * cols + i] for j in range(rows) for i in range(cols)]; h = part(g.reshape(-1, 3), quads(q), 'knit', near(g.reshape(-1, 3), kd, suit.w, ['Spine2', 'Neck', 'LeftShoulder', 'RightShoulder']), (.92, .92, .92))
    if np.dot(np.cross(h.v[h.f[0, 1]] - h.v[h.f[0, 0]], h.v[h.f[0, 2]] - h.v[h.f[0, 0]]), h.v[h.f[0, 0]] - [0, cy, h.v[h.f[0, 0], 2]]) < 0: h.f = h.f[:, ::-1]; h.uv = h.uv[:, ::-1]
    into('top2').append(h)
    # Shorts, and the legs under them: the source body has none
    HEM = .60; low = smooth(.93, HEM, sv[:, 2]); pv = cv.copy()
    for sg, s in ((1, 'Left'), (-1, 'Right')):
        own = (cv[:, 0] * sg > 0) & ~top; mid = (J[s + 'UpLeg'] + (J[s + 'Leg'] - J[s + 'UpLeg']) * np.clip((J[s + 'UpLeg'][2] - cv[:, 2:3]) / (J[s + 'UpLeg'][2] - J[s + 'Leg'][2]), 0, 1)); pv[own, :2] += ((cv - mid)[:, :2] * (.13 * low)[:, None])[own]
    pv[:, 2] = np.maximum(pv[:, 2], HEM); k = ~ft & (cv[suit.f, 2] > HEM).any(1); into('bot1').append(Geo(pv, suit.f[k], suit.uv[k], np.full(k.sum(), M['pants']), suit.w)); shortsB = bvh(pv, suit.f[k])
    legs, m = [], 1 + .05 * P['male'] + .06 * P['build']
    zs = np.linspace(.70, .085, 40); rz = np.interp(zs, [.085, .10, .13, .18, .25, .32, .38, .45, .50, .54, .60, .70], [.037, .035, .0335, .037, .047, .0555, .055, .049, .0525, .055, .062, .072]) * m
    for s, sg in (('Left', 1), ('Right', -1)):
        K_, A_, U_ = J[s + 'Leg'], J[s + 'Foot'], J[s + 'UpLeg']; g = np.zeros((40, 32, 3))
        for a, z in enumerate(zs):
            q = A_ + (K_ - A_) * (z - A_[2]) / (K_[2] - A_[2]) if z < K_[2] else K_ + (U_ - K_) * (z - K_[2]) / (U_[2] - K_[2]); cy_ = q[1] + .010 * gauss(z, .33, .08) + .004
            for t in range(32):
                th = t * math.tau / 32; bk = -math.cos(th); rr = rz[a] * (1 + .10 * bk * gauss(z, .34, .07) + .07 * max(-bk, 0) ** 3 * gauss(z, .515, .024) - .05 * abs(bk) * gauss(z, .47, .02) + .05 * abs(math.sin(th)) * gauss(z, .10, .012)); g[a, t] = [q[0] + math.sin(th) * rr, cy_ - math.cos(th) * rr * 1.04, z]
        q = [[a * 32 + t, (a + 1) * 32 + t, (a + 1) * 32 + (t + 1) % 32, a * 32 + (t + 1) % 32] for a in range(39) for t in range(32)]; h = part(g.reshape(-1, 3), quads(q), 'skin', near(g.reshape(-1, 3), kd, suit.w, [s + b for b in ('UpLeg', 'Leg', 'Foot')]))
        c_ = h.v[h.f[:, 0]]; n_ = np.cross(h.v[h.f[:, 1]] - c_, h.v[h.f[:, 2]] - c_)
        if np.dot(n_[0], c_[0] - [g[0, :, 0].mean(), g[0, :, 1].mean(), c_[0][2]]) < 0: h.f = h.f[:, ::-1]
        idx = h.f; h.uv = np.stack([.665 + .075 * (1 - np.abs((idx % 32) / 16. - 1)), .78 + .08 * (idx // 32) / 39.], 2); legs.append(h); into('bot1').append(h)
        rib = g[30:39] ; cen = rib.mean(1, keepdims=True); n = rib - cen; n[:, :, 2] = 0; n /= np.linalg.norm(n, axis=2, keepdims=True); n = n * (1 + .5 * (np.arange(32) % 2))[None, :, None]; rib, n = rib[::-1], n[::-1]; into('bot1').append(shell(rib + n * .001, n, .0025, 'gear', near(np.concatenate([rib.reshape(-1, 3)] * 2), kd, suit.w, [s + 'Leg', s + 'Foot']), (.62, .62, .60)))
    calfB = BVHTree.FromPolygons(np.concatenate([h.v for h in legs]).tolist(), np.concatenate([legs[0].f, legs[1].f + len(legs[0].v)]).tolist())

    # Eyes, brows, lashes, hair
    ew = onehot(len(eyes.v), 'Head'); parts.append(Geo(field(eyes.v, ew, dict(P, nose=0, nosew=0, brow=0)), eyes.f, eyes.uv, np.full(len(eyes.f), M['eye']), ew))
    hc = np.full(3, .22); fb, fl = (field(g.v, onehot(len(g.v), 'Head'), P) for g in (brows, lashes)); ctr = np.array([0, .02, 1.65])
    strands = [join([blades(brows, fb, ctr, hc, .0003, k), blades(lashes, fl, ctr, hc * .4, .00022, k)]) for k in (1, 3, 9)]
    tail = sum((hair.raw.get(k, 0) for k in ('Ponytail1', 'Ponytail2', 'Ponytail3')), np.zeros(len(hv)))
    tl = (tail[hair.f] > .15).any(1); hf = hair.f[~tl]; hu = hair.uv[:len(hair.f)]
    for name, k in (('swept', ~tl), ('tail', tl)): into(name).append(Geo(hv, hair.f[k], hu[k], np.full(k.sum(), M['hair']), onehot(len(hv), 'Head')))
    # Cropped, curly and bearded hair are stacks of thin shells over the skin; the texture says how tall each strand is
    capB = bvh(hv, hf); cover = np.zeros(len(bv))
    for i in np.nonzero((body.w[:, B['Head']] > .5) & (bv[:, 2] > 1.55))[0]:
        if capB.ray_cast(bv[i] - nrm[i] * .012, nrm[i], .040)[0] is not None: cover[i] = 1
    for _ in range(5):
        t = np.zeros(len(bv)); c_ = t.copy()
        for k in range(3): np.add.at(t, body.f[:, k], cover[body.f].mean(1)); np.add.at(c_, body.f[:, k], 1)
        cover = t / np.maximum(c_, 1)
    def fur(mask, faces, heights, tile, under=None, rough=0., low=0.):
        out = []
        for budget, layers in zip(faces, heights):
            fs = body.f[(mask[body.f] > .12).any(1)]; g = part(bv, fs, 'fuzz', 'Head'); g.col = np.stack([mask, nrm[:, 0] * .5 + .5, nrm[:, 1] * .5 + .5], 1); d = decimate(g, budget); v, f, mk, vn = d[0], d[1], d[6][:, 0], np.zeros_like(d[0]); tri = f.reshape(-1, 3)
            fnn = np.cross(v[tri[:, 1]] - v[tri[:, 0]], v[tri[:, 2]] - v[tri[:, 0]])
            for k in range(3): np.add.at(vn, tri[:, k], fnn)
            vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-9); uv = planar(v, tri).reshape(-1, 2) * tile; acc = None
            for l, h in layers:
                lump = 1 + rough * np.sin(v[:, 0] * 70) * np.sin(v[:, 1] * 64 + 1) * np.sin(v[:, 2] * 75); p = v + vn * (h * lump * (.35 + .65 * smooth(.3, .95, mk)))[:, None]
                if under is not None: q = (p - under[0]) / under[1]; up = q[:, 2] > -.05; ln = np.linalg.norm(q, axis=1); p = np.where((up & (ln > 1))[:, None], under[0] + q / ln[:, None] * under[1], p)
                col = np.stack([.35 / (.36 + .6 * (low + (.92 - low) * l)) * np.clip(mk * 1.35, 0, 1), np.full(len(v), .45 + .55 * l), np.zeros(len(v))], 1); one = (p, f, uv, vn[f], d[4], d[5], col); acc = one if acc is None else merge(acc, one)
            out.append(acc)
        return out
    ls = lambda n, h: [(k / (n - 1) if n > 1 else 0, .0006 + h * (k / (n - 1) if n > 1 else .7)) for k in range(n)]
    mods['buzz'] = fur(cover, (2600, 900, 240), (ls(4, .0035), ls(2, .002), ls(1, .001)), 4.2, low=.24)
    mods['curls'] = fur(cover, (1000, 420, 220), (ls(13, .046), ls(6, .044), ls(3, .038)), .62, rough=.10)
    hd_ = np.concatenate([bv[(body.w[:, B['Head']] > .6)], hv[tail < .1]]); hd_ = hd_[hd_[:, 2] > 1.6]; c_ = np.array([0, (hd_[:, 1].min() + hd_[:, 1].max()) / 2 + .006, 1.665]); r_ = np.array([np.abs(hd_[hd_[:, 2] > 1.70][:, 0]).max(), np.ptp(hd_[:, 1]) / 2, hd_[:, 2].max() - c_[2]])
    mods['curlsU'] = fur(cover, (1000, 420, 220), (ls(9, .026), ls(4, .024), ls(2, .020)), .62, (c_, r_ + .003), .10)
    lips = np.exp(-((bv[:, 0] / .026) ** 2 + ((bv[:, 2] - 1.5895) / .0095) ** 2) ** 2); line = 1.603 + np.clip(bv[:, 1] + .125, 0, .11) * .50
    jaw = np.maximum(smooth(line + .005, line - .014, bv[:, 2]) * smooth(1.530, 1.553, bv[:, 2] + .10 * np.clip(-.06 - bv[:, 1], 0, .05) * 0) * smooth(.006, -.018, bv[:, 1]), .85 * gauss(bv[:, 2], 1.6045, .0055) * gauss(bv[:, 0], 0, .021) * smooth(-.12, -.14, bv[:, 1])) * (1 - lips) * body.w[:, B['Head']]
    mods['beard'] = fur(jaw, (2400, 700, 140), (ls(5, .0075), ls(3, .006), ls(1, .004)), 3.2, low=.20)
    # Long hair falls from under the crown in overlapping locks
    rng_ = np.random.default_rng(7); vs, fs_, us = [], [], []; skinB = bvh(bv, body.f)
    for ring_, (z0, off, z1) in enumerate(((1.698, .004, 1.425), (1.686, .000, 1.40), (1.694, .008, 1.455))):
        for k in range(30):
            th = 1.22 + (math.tau - 2.44) * (k + .5 * (ring_ % 2)) / 29.5; d = np.array([math.sin(th), -math.cos(th), 0]); sd = np.array([math.cos(th), math.sin(th), 0]); base = len(vs); wd = .0155 + rng_.random() * .006; end = z1 + rng_.random() * .035 + .02 * abs(math.sin(th)); sw = (rng_.random() - .5) * .02; px = .455 + rng_.random() * .012
            for j in range(9):
                u = j / 8; z = z0 + (end - z0) * u; h = capB.ray_cast(np.array([0, c_[1], z]) + d * .25, -d, .25) if z > 1.60 else (None,) * 4; e = math.sqrt(max(0, 1 - ((z - c_[2]) / (r_[2] * 1.02)) ** 2)) if z > c_[2] else 1
                rr = np.linalg.norm([d[0] * r_[0], d[1] * r_[1]]); rr = 1 / math.sqrt((d[0] / r_[0]) ** 2 + (d[1] / r_[1]) ** 2) * e; rr = rr + .003 if z > c_[2] else rr + .003 - .016 * smooth(1.64, 1.53, np.array(z)) * (1 - .5 * abs(d[0])) + .020 * smooth(1.50, 1.42, np.array(z))
                q = np.array([0, c_[1], z]) + d * (rr + (off + .003 * math.sin(k * 2.4 + u * 5)) * smooth(1.692, 1.655, np.array(z))) + sd * sw * u; w_ = wd * (1 - .45 * u ** 3)
                vs += [q - sd * w_, q + sd * w_]; vv = .995 - .505 - .49 * u; us += [[px, vv], [px + .055, vv]]
                if j: n = len(vs); fs_ += [[n - 4, n - 2, n - 1], [n - 4, n - 1, n - 3]]
    vs, us = np.array(vs), np.array(us); f = np.array(fs_); w_ = np.zeros((len(vs), len(BONES))); dn = smooth(1.52, 1.42, vs[:, 2]) * .55; w_[:, B['Head']] = 1 - dn; w_[:, B['Spine2']] = dn; g = Geo(vs, f, us[f], np.full(len(f), M['hair']), w_); g.col = np.repeat((1 - .55 * smooth(.12, .55, np.tile(np.repeat(np.arange(9) / 8, 2), 90)))[:, None], 3, 1); into('long').append(g)

    # Torso as a radius over angle and height: vest, belt, pouches and lights all sit on it
    TH, Z = 96, np.linspace(.93, 1.44, 40); shirtB = bvh(cv, suit.f); R = np.zeros((len(Z), TH)); yc = np.zeros(len(Z))
    for a, z in enumerate(Z):
        near_z = cv[(np.abs(cv[:, 2] - z) < .02) & (np.abs(cv[:, 0]) < .09)]; yc[a] = (near_z[:, 1].min() + near_z[:, 1].max()) / 2
    yc = np.convolve(np.pad(yc, 4, 'edge'), np.ones(9) / 9, 'valid')
    for a, z in enumerate(Z):
        for t in range(TH):
            th = t * math.tau / TH; h = shirtB.ray_cast((0, yc[a], z), (math.sin(th), -math.cos(th), 0), .4); R[a, t] = h[3] if h[0] is not None else np.nan
        bad = np.isnan(R[a]); R[a, bad] = .15; R[a] = np.minimum(R[a], .205)
    for _ in range(5): R = (np.roll(R, 1, 1) + np.roll(R, -1, 1) + 2 * R) / 4; R[1:-1] = (R[:-2] + 2 * R[1:-1] + R[2:]) / 4
    def tp(th, z, off=0.):
        a = np.clip((z - Z[0]) / (Z[1] - Z[0]), 0, len(Z) - 1.001); i = int(a); u = a - i; t = (th / math.tau * TH) % TH; j = int(t); v = t - j; k = (j + 1) % TH
        r = (R[i, j] * (1 - u) + R[i + 1, j] * u) * (1 - v) + (R[i, k] * (1 - u) + R[i + 1, k] * u) * v; y = yc[i] * (1 - u) + yc[i + 1] * u
        return np.array([math.sin(th) * (r + off), y - math.cos(th) * (r + off), z])
    def frame(th, z):
        t = tp(th + .06, z) - tp(th - .06, z); t /= np.linalg.norm(t); u = tp(th, z + .02) - tp(th, z - .02); u -= t * u.dot(t); u /= np.linalg.norm(u); n = np.cross(t, u); return np.array([t, n, u])
    def ring(z0, z1, rows, off, th0=0, th1=math.tau, cols=64, closed=True):
        g = np.zeros((rows, cols, 3)); n = g.copy()
        for a in range(rows):
            for t in range(cols):
                th = th0 + (th1 - th0) * t / (cols if closed else cols - 1); lo = z0(th) if callable(z0) else z0; hi = z1(th) if callable(z1) else z1; z = lo + (hi - lo) * a / (rows - 1)
                g[a, t] = tp(th, z, off); n[a, t] = frame(th, z)[1]
        return g, n
    def vtop(th):
        c = math.cos(th); side = abs(math.sin(th)); base = 1.395 if c > 0 else 1.415
        return base - (.125 if c > 0 else .135) * float(smooth(.68, .93, np.array(side)))
    g, n = ring(1.035, vtop, 13, .006); parts.append(shell(g, n, .013, 'gear', near(np.concatenate([(g + n * .013).reshape(-1, 3), g.reshape(-1, 3)]), kd, suit.w, spine), DARK))
    for z in (1.035, ):   # hem binding
        g, n = ring(z - .004, z + .012, 3, .012); parts.append(shell(g, n, .010, 'gear', near(np.concatenate([(g + n * .01).reshape(-1, 3), g.reshape(-1, 3)]), kd, suit.w, spine), STRAP))
    g, n = ring(.965, 1.0, 3, .004); parts.append(shell(g, n, .006, 'gear', near(np.concatenate([(g + n * .006).reshape(-1, 3), g.reshape(-1, 3)]), kd, suit.w, spine), STRAP * .5))
    def fix(g): g.w[:] = near(g.v.mean(0)[None], kd, suit.w, spine, 24); return g
    def on(th, z, size, mat, col, off=.02, bev=.006): return fix(box(tp(th, z, off + size[1] / 2), size, frame(th, z), mat, 'Spine1', col, bev))
    parts.append(on(0, .982, (.05, .008, .034), 'hard', STEEL, .008, .003))
    # Webbing, front and back
    for z in (1.115, 1.155):
        for a0 in (-.95, math.pi - .95):
            g, n = ring(z - .009, z + .009, 2, .0185, a0, a0 + 1.9, 26, False); parts.append(shell(g, n, .003, 'gear', near(np.concatenate([(g + n * .003).reshape(-1, 3), g.reshape(-1, 3)]), kd, suit.w, spine), STRAP, False))
    # Dart magazines in pouches on the belly, buckles at the sides, spare darts across the back
    for k, th in enumerate((-.42, 0, .42)):
        parts.append(on(th, 1.095, (.058, .028, .098), 'gear', STRAP * .8, .018, .009)); parts.append(on(th, 1.150, (.040, .020, .035), 'hard', lin(srgb(P['mag'])), .022, .004))
        for dx in (-.10, 0, .10): parts.append(on(th + dx * .85, 1.171, (.0125, .0125, .02), 'hard', FOAM, .026, .005))
    for sg in (-1, 1): parts.append(on(sg * 1.57, 1.09, (.045, .010, .032), 'hard', STEEL * .4, .019, .004))
    for k in range(7): parts.append(on(math.pi + (k - 3) * .155, 1.10, (.0155, .0155, .072), 'hard', lin(srgb(P['mag'])), .018, .006)); parts.append(on(math.pi + (k - 3) * .155, 1.143, (.0165, .0165, .016), 'hard', FOAM, .018, .006))
    # Shoulder straps follow the shirt from chest to shoulder blade
    for sg in (-1, 1):
        pts, x = [], sg * .088
        for y in np.linspace(-.15, .15, 80):
            h = shirtB.ray_cast((x + sg * .006 * math.cos(y * 12), y, 1.62), (0, 0, -1), .5)
            if h[0] is not None and h[0].z > 1.325: pts.append([h[0].x, h[0].y - .004 * np.sign(h[0].y - .0), h[0].z + .003])
        c = np.array(pts); c = c[np.linspace(0, len(c) - 1, 14).astype(int)]
        for _ in range(3): c[1:-1] = (c[:-2] + 2 * c[1:-1] + c[2:]) / 4
        t = np.gradient(c, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True); side = np.tile([1., 0, 0], (len(c), 1)); up = np.cross(side, t); up *= np.sign(up[:, 2:3] + 1e-9)
        g = np.stack([c + side * k for k in (-.026, -.009, .009, .026)], 1); n = np.repeat(up[:, None], 4, 1)
        if np.dot(np.cross(g[1, 0] - g[0, 0], g[0, 1] - g[0, 0]), up[0]) > 0: g = g[:, ::-1]
        ww = near(np.concatenate([(g + n * .010).reshape(-1, 3), g.reshape(-1, 3)]), kd, suit.w, ['Spine2', 'LeftShoulder', 'RightShoulder', 'Spine1'])
        parts.append(shell(g, n, .010, 'gear', ww, DARK * 1.15, False))
    # Health lights: four rows, readable from every side
    for i in range(4):
        z = 1.205 + i * .041
        for th in (-.36, .36, math.pi - .36, math.pi + .36) + ((-1.45, 1.45) if i < 2 else ()):
            hw = .19 if abs(math.sin(th)) < .9 else .16; g, n = ring(z - .0125, z + .0125, 2, .0185, th - hw, th + hw, 7, False)
            parts.append(shell(g, n, .006, 'p%d' % (i + 1), near(np.concatenate([(g + n * .006).reshape(-1, 3), g.reshape(-1, 3)]), kd, suit.w, spine), (1, 1, 1), False))
    # Knee pads, fitted to the trousers and again to a bare leg
    for s, parts, shirtB in (('Left', into('bot0'), shirtB), ('Right', into('bot0'), shirtB), ('Left', into('bot1'), calfB), ('Right', into('bot1'), calfB)):
        k = J[s + 'Leg']; rows, cols = 7, 9; g = np.zeros((rows, cols, 3)); n = g.copy()
        for a in range(rows):
            for t in range(cols):
                e = a / (rows - 1) * 2 - 1; th = (t / (cols - 1) - .5) * 1.75 * (1 - .38 * abs(e) ** 3); q = np.array([k[0], k[1], k[2] + .012 + e * .066]); d = np.array([math.sin(th), -math.cos(th), 0]); h = shirtB.ray_cast(q, d, .15)
                bul = math.cos(e * 1.2) * math.cos((t / (cols - 1) - .5) * 2.6); g[a, t] = q + d * ((h[3] if h[0] is not None else .06) + .003); n[a, t] = d * (.25 + 1.15 * max(bul, 0))
        for _ in range(2): g[1:-1, 1:-1] = (g[:-2, 1:-1] + g[2:, 1:-1] + g[1:-1, :-2] + g[1:-1, 2:]) / 4
        parts.append(shell(g, n, .010, 'hard', near(np.concatenate([g.reshape(-1, 3)] * 2), kd, suit.w), DARK * .9, False))
        for dz in (-.045, .045):
            row = []
            for zz in (-.009, .009):
                r = []
                for t in range(20):
                    th = t * math.tau / 20; q = np.array([k[0], k[1] + .01, k[2] + dz + zz]); d = np.array([math.sin(th), -math.cos(th), 0]); h = shirtB.ray_cast(q, d, .15); r.append(q + d * ((h[3] if h[0] is not None else .06) + .002))
                row.append(r)
            g = np.array(row); n = g - g.mean(1, keepdims=True); n[:, :, 2] = 0; n /= np.linalg.norm(n, axis=2, keepdims=True); parts.append(shell(g, n, .003, 'gear', near(np.concatenate([g.reshape(-1, 3)] * 2), kd, suit.w), STRAP * .6))

    parts = into('base')
    # Trainers grown from the foot itself
    for s, sg in (('Left', 1), ('Right', -1)):
        sel = (bv[:, 2] < .125) & (bv[:, 0] * sg > 0) & (hand < .1); fs = body.f[sel[body.f].all(1)]
        me = bpy.data.meshes.new('s'); u, inv = np.unique(fs, return_inverse=True); me.from_pydata((bv[u] + nrm[u] * np.where(bv[u, 2:3] > .03, .010, .008)).tolist(), [], inv.reshape(-1, 3).tolist()); o = bpy.data.objects.new('s', me); bpy.context.scene.collection.objects.link(o)
        bpy.context.view_layer.objects.active = o; bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0); bm.to_mesh(me); bm.free()
        md = o.modifiers.new('r', 'REMESH'); md.mode = 'VOXEL'; md.voxel_size = .0052; ms = o.modifiers.new('m', 'SMOOTH'); ms.factor = .6; ms.iterations = 9
        ev = o.evaluated_get(bpy.context.evaluated_depsgraph_get()); m2 = ev.to_mesh(); m2.calc_loop_triangles(); v = np.array([x.co[:] for x in m2.vertices]); f = np.array([t.vertices[:] for t in m2.loop_triangles]); ev.to_mesh_clear(); bpy.data.objects.remove(o)
        ctr = np.array([v[:, 0].mean(), v[:, 1].mean(), 0]); v[:, 2] = np.maximum(v[:, 2], .004) ; v[:, 2] += .006 * smooth(-.10, -.16, v[:, 1]) * smooth(.01, .04, v[:, 2])
        only = [s + 'Leg', s + 'Foot', s + 'ToeBase']; sk_ = lambda q: near(q, kb, body.w, only, 6)
        r = decimate(part(v, f, 'shoe', sk_(v)), 1500); q, qf = r[0], r[1].reshape(-1, 3)
        c = np.ones((len(q), 3)); c[(q[:, 1] < -.150) & (q[:, 2] < .045)] = 1.7; c[(q[:, 1] > -.004) & (q[:, 2] < .075)] = 1.7; c[q[:, 2] > .100] = .3
        parts.append(Geo(q, qf, planar(q, qf), np.full(len(qf), M['shoe']), r[5], c))
        pts = sorted(map(tuple, v[v[:, 2] < .045][:, :2].round(4))); hull = []   # sole: the foot's outline, extruded
        for seq in (pts, pts[::-1]):
            h = []
            for pt in seq:
                while len(h) > 1 and (h[-1][0] - h[-2][0]) * (pt[1] - h[-2][1]) - (h[-1][1] - h[-2][1]) * (pt[0] - h[-2][0]) <= 0: h.pop()
                h.append(pt)
            hull += h[:-1]
        hull = np.array(hull); L = np.r_[0, np.cumsum(np.linalg.norm(np.roll(hull, -1, 0) - hull, axis=1))]; hc2 = np.r_[hull, hull[:1]]; u = np.linspace(0, L[-1], 48, endpoint=False); o2 = np.stack([np.interp(u, L, hc2[:, i]) for i in (0, 1)], 1)
        for _ in range(3): o2 = (np.roll(o2, 1, 0) + 2 * o2 + np.roll(o2, -1, 0)) / 4
        waist = np.exp(-((o2[:, 1] + .065) / .03) ** 2)[:, None] * .006; tn = np.roll(o2, -1, 0) - np.roll(o2, 1, 0); on2 = np.stack([tn[:, 1], -tn[:, 0]], 1); on2 /= np.linalg.norm(on2, axis=1, keepdims=True)
        rows = [np.c_[o2 + on2 * (off - waist), np.full(48, z) + .012 * smooth(-.13, -.21, o2[:, 1])] for z, off in ((-.012, -.004), (-.010, .001), (.004, .004), (.017, .003), (.021, -.001), (.021, -.014))]
        vv = np.concatenate(rows + [np.array([[ctr[0], ctr[1], -.012]])]); at = lambda a, b: a * 48 + b % 48
        ff = np.concatenate([quads([[at(a, b), at(a, b + 1), at(a + 1, b + 1), at(a + 1, b)] for a in range(5) for b in range(48)]), np.array([[at(0, b + 1), at(0, b), 288] for b in range(48)])])
        cc = np.full((289, 3), 3.0); cc[:48] = .5; cc[288] = .5; g = part(vv, ff, 'shoe', sk_(vv)); g.col = cc; parts.append(g)
        shoeB = BVHTree.FromPolygons(q.tolist(), qf.tolist())
        for k_ in range(6):   # laces over a tongue
            y = -.128 + k_ * .0145; h = shoeB.ray_cast((ctr[0] - sg * .004, y, .3), (0, 0, -1), .3); h2 = shoeB.ray_cast((ctr[0] - sg * .004, y + .012, .3), (0, 0, -1), .3)
            if h[0] is None or h2[0] is None or h2[0].z > .125: continue
            tv = np.array(h2[0] - h[0]); tv /= np.linalg.norm(tv); nn = np.cross([1., 0, 0], tv); g = box(np.array(h[0]) + nn * .0015, (.040, .0055, .005), [np.array([1., 0, 0]), tv, nn], 'shoe', 'Hips', (3, 3, 3), .002); g.w = np.repeat(sk_(g.v.mean(0)[None]), len(g.v), 0); parts.append(g)

    # Head: measured from skin and hair together
    hd, c = hd_, c_
    rad = np.array([np.abs(hd[hd[:, 2] > 1.70][:, 0]).max(), (hd[:, 1].max() - hd[:, 1].min()) / 2, hd[:, 2].max() - c[2]])
    headB = BVHTree.FromPolygons(np.concatenate([bv, hv]).tolist(), np.concatenate([body.f, hf + len(bv)]).tolist())
    def beacon(parts, x, y, bz, bone='Head'):
        for rr, h0, h1, mt, cl in ((.030, -.012, .007, 'hard', DARK), (.024, .006, .030, 'beacon', (1, 1, 1))):
            prof = [(rr, h0), (rr, h1 - .006), (rr * .86, h1 - .0015), (rr * .5, h1), (.0005, h1)]; g = np.array([[[x + math.sin(t * math.tau / 20) * a, y - math.cos(t * math.tau / 20) * a, bz + b] for t in range(20)] for a, b in prof]); q = [[a * 20 + t, a * 20 + (t + 1) % 20, (a + 1) * 20 + (t + 1) % 20, (a + 1) * 20 + t] for a in range(4) for t in range(20)]
            parts.append(part(g.reshape(-1, 3), quads(q), mt, bone, cl))
    def dome(parts, grow, lowf, thick, mat, rows=16, cols=48):
        r = rad + np.array(grow); g = np.zeros((rows, cols, 3)); n = g.copy()
        for t in range(cols):
            th = t * math.tau / cols; e0 = math.asin(np.clip(float(lowf(th)) / r[2], -.9, .9))
            for a in range(rows):
                e = e0 + (math.pi / 2 - .02 - e0) * (a / (rows - 1)) ** .85; sq = 1 + .035 * math.sin(2 * e) ** 2; d = np.array([math.sin(th) * math.cos(e), -math.cos(th) * math.cos(e), math.sin(e)]); g[a, t] = c + d * r * sq; q = d / r; n[a, t] = q / np.linalg.norm(q)
        parts.append(shell(g, n, thick, mat, 'Head', (1, 1, 1))); return g, n, r
    # Cap: six stitched panels and a curved peak
    parts = into('cap'); g, n, r = dome(parts, (.007, .006, .007), lambda th: .036 + .014 * math.cos(th), .0025, 'cap')
    for k in range(6):
        t = k * 8 + 4; pc = g[:, t] + n[:, t] * .0026; sd = np.array([math.cos(t * math.tau / 48), math.sin(t * math.tau / 48), 0]); parts.append(shell(np.stack([pc - sd * .0012, pc + sd * .0012], 1), np.repeat(n[:, t][:, None], 2, 1), .0008, 'cap', 'Head', (.6, .6, .6), False))
    pk = np.zeros((9, 25, 3)); pn = pk.copy()
    for t in range(25):
        u = t / 24 * 2 - 1; th = u * 1.05; e = math.asin((.036 + .014 * math.cos(th)) / r[2]); root = c + np.array([math.sin(th) * math.cos(e), -math.cos(th) * math.cos(e), math.sin(e)]) * r * 1.01; reach = .074 * math.sqrt(max(0, 1 - u ** 2 * .98))
        for a in range(9): q = a / 8; pk[a, t] = root + np.array([math.sin(th) * .25 * reach * q, -reach * q, -.016 * q * q + .003]) - np.array([0, 0, .010 * u * u * q]); pn[a, t] = [0, -.15, 1]
    if np.dot(np.cross(pk[0, 13] - pk[0, 12], pk[1, 12] - pk[0, 12]), pn[0, 12]) < 0: pk, pn = pk[:, ::-1], pn[:, ::-1]
    parts.append(shell(pk, pn, .0035, 'cap', 'Head', (.82, .82, .82), False)); beacon(parts, 0, c[1], c[2] + r[2] + .009)
    beacon(into('bare'), 0, tp(math.pi, 1.40, .036)[1], 1.405, 'Spine2')
    if True:
        parts = into('helmet')
        r = rad + np.array([.018, .012, .013]); rows, cols = 16, 48; g = np.zeros((rows, cols, 3)); n = g.copy()
        for t in range(cols):
            th = t * math.tau / cols; cf = math.cos(th); sd = abs(math.sin(th)); low = .008 + .044 * smooth(.1, .95, np.array(cf)) - .036 * smooth(.05, .7, np.array(-cf))
            e0 = math.asin(np.clip(float(low) / r[2], -.9, .9))
            for a in range(rows):
                e = e0 + (math.pi / 2 - .02 - e0) * (a / (rows - 1)) ** .85; sq = 1 + .035 * math.sin(2 * e) ** 2
                d = np.array([math.sin(th) * math.cos(e), -math.cos(th) * math.cos(e), math.sin(e)]); g[a, t] = c + d * r * sq; q = d / r; n[a, t] = q / np.linalg.norm(q)
        sh = shell(g, n, .008, 'helmet', 'Head', (1, 1, 1)); parts.append(sh)
        rim = shell(np.stack([g[0] - n[0] * .002 - [0, 0, .003], g[0] * .45 + g[1] * .55 - n[0] * .002]), n[:2], .0125, 'hard', 'Head', DARK); parts.append(rim)
        for x in (-.034, 0, .034):   # vents
            for y0 in (-.028, .038):
                e = math.acos(np.clip(math.hypot(x / r[0], y0 / r[1]), 0, 1)); pz = c[2] + r[2] * math.sin(e) * 1.03 + .008; nn = np.array([x / r[0] ** 2, y0 / r[1] ** 2, (pz - c[2]) / r[2] ** 2]); nn /= np.linalg.norm(nn); tx = np.cross([0, 1, 0], nn); tx /= np.linalg.norm(tx)
                parts.append(box([x, c[1] + y0, pz - .0015], (.011, .046, .006), [tx, np.cross(nn, tx), nn], 'hard', 'Head', DARK * .5, .003))
        # chin strap
        for sg in (-1, 1):
            pts = []
            for u in np.linspace(0, 1, 12):
                tgt = np.array([sg * (.092 * (1 - u) + .001), -.012 - .062 * u ** 1.4, 1.625 - .083 * u ** .8]); o0 = np.array([0, -.03, 1.60]); d = tgt - o0; d /= np.linalg.norm(d); h = headB.ray_cast(o0 + d * .2, -d, .2); pts.append((np.array(h[0]) if h[0] is not None else tgt) + d * .003)
            pc = np.array(pts); pc[1:-1] = (pc[:-2] + pc[1:-1] * 2 + pc[2:]) / 4; tt = np.gradient(pc, axis=0); tt /= np.linalg.norm(tt, axis=1, keepdims=True); nn = pc - np.array([0, -.03, 1.6]); nn /= np.linalg.norm(nn, axis=1, keepdims=True); sd = np.cross(nn, tt)
            g = np.stack([pc - sd * .0065, pc + sd * .0065], 1); g = g if np.dot(np.cross(g[1, 0] - g[0, 0], g[0, 1] - g[0, 0]), nn[0]) < 0 else g[:, ::-1]; parts.append(shell(g, np.repeat(nn[:, None], 2, 1), .003, 'gear', 'Head', STRAP * .6, False))
        beacon(parts, 0, c[1], c[2] + r[2] * 1.0 + .010)
    skullB = bvh(bv, body.f)
    for parts, headB in ((into('band'), headB), (into('bandBare'), skullB)):   # over hair, or on a shaved head
        g = np.zeros((3, 48, 3)); n = g.copy()
        for a in range(3):
            for t in range(48):
                th = t * math.tau / 48; z = 1.700 + (a - 1) * .014 + .004 * math.cos(th); d = np.array([math.sin(th), -math.cos(th), 0]); h = headB.ray_cast(np.array([0, c[1], z]) + d * .3, -d, .3); g[a, t] = (np.array(h[0]) if h[0] is not None else c + d * rad) + d * .002; n[a, t] = d
        for _ in range(4): g = (np.roll(g, 1, 1) + 2 * g + np.roll(g, -1, 1)) / 4
        parts.append(shell(g, n, .006, 'helmet', 'Head', (1, 1, 1))); beacon(into('crown' if headB is not skullB else 'crownBare'), 0, c[1], (hd[:, 2] if headB is not skullB else bv[:, 2]).max() - .001)
        parts.append(shell(g[1:2] + np.array([[[0, 0, -.005]], [[0, 0, .005]]]).reshape(2, 1, 3), np.repeat(n[1:2], 2, 0), .0085, 'beacon', 'Head', (1, 1, 1)))
    parts = into('glasses')
    # Safety glasses
    g = np.zeros((6, 25, 3)); n = g.copy(); ez = 1.652
    for a in range(6):
        for t in range(25):
            u = t / 24 * 2 - 1; fr = a / 5; z = ez + (fr - .5) * (.046 - .012 * u * u) + .003 * u * u; z += max(0, 1 - abs(u) / .16) * .016 * (1 - fr) ** 2
            g[a, t] = (.076 * u, -.1755 - .5 * P['brow'] + .010 * abs(u) + .029 * abs(u) ** 2.6 - .002 * math.cos(math.pi * (fr - .5)), z); d = np.array([u * .85, -1, .08 * (fr - .5)]); n[a, t] = d / np.linalg.norm(d)
    parts.append(shell(g, n, .0012, 'lens', 'Head', (1, 1, 1), False))
    parts.append(shell(g[4:6] + np.array([[[0, 0, .003]], [[0, 0, .006]]]), n[4:6], .0045, 'hard', 'Head', DARK, False))
    for sg, t in ((-1, 0), (1, 24)):
        a, b = g[4, t] + [sg * .002, 0, .002], np.array([sg * .090, -.012, 1.668]); d = b - a; L = np.linalg.norm(d); d /= L; sd = np.cross(d, [0, 0, 1.]); sd /= np.linalg.norm(sd); parts.append(box((a + b) / 2, (.0035, L, .009), [sd, d, np.cross(sd, d)], 'hard', 'Head', DARK, .0015))
    return {k: join(m) if isinstance(m[0], Geo) else m for k, m in mods.items()}, strands, J

CAST = [   # face and build. Names and colours live in the game.
    dict(id='f1', male=0, jaw=0, cheek=0, chin=0, brow=0, nose=0, nosew=0, build=0, glove=0x2B2F36, mag=0x2D6CDF),
    dict(id='m1', male=1, jaw=.13, cheek=-.02, chin=.007, brow=.0045, nose=.004, nosew=.0025, build=0, glove=0x23262C, mag=0xF2A541),
    dict(id='f2', male=0, jaw=-.05, cheek=.04, chin=-.001, brow=-.001, nose=-.002, nosew=.002, build=-.2, glove=0x31353D, mag=0x2A9D8F),
    dict(id='m2', male=1, jaw=.17, cheek=.02, chin=.004, brow=.006, nose=.007, nosew=.004, build=.5, glove=0x2B2F36, mag=0xE4572E),
    dict(id='f3', male=.25, jaw=.06, cheek=.05, chin=.003, brow=.001, nose=.003, nosew=.004, build=.6, glove=0x23262C, mag=0xFFD166),
    dict(id='m3', male=.85, jaw=.07, cheek=-.05, chin=.010, brow=.003, nose=.009, nosew=.001, build=-.3, glove=0x3A3F47, mag=0x80B918),
]
# Where a beard grows, and the stubble that is painted into the skin
def stubble(v): st = gauss(v[:, 2], 1.572, .024) * smooth(.0, -.05, v[:, 1]) * smooth(1.52, 1.545, v[:, 2]); st = np.maximum(st, .8 * gauss(v[:, 2], 1.604, .006) * gauss(v[:, 0], 0, .022) * smooth(-.12, -.14, v[:, 1])); return np.clip(st * 1.15, 0, 1) * body.w[:, B['Head']]
STUB = stubble(body.v)
blob, people = [], []
G1 = lambda a: [float(-a[0]), float(a[2]), float(a[1])]
only = os.environ.get('ONLY')
for P in CAST:
    if only and P['id'] not in only.split(','): continue
    mods, strands, J = person(P); out = {}
    usual = sum(len(mods[k].f) for k in ('base', 'top0', 'bot0', 'swept', 'helmet', 'glasses')); print('PERSON', P['id'], usual, {k: len(m.f) if isinstance(m, Geo) else [len(x[4]) for x in m] for k, m in mods.items()})
    for name, m in mods.items():
        lods = []
        for l, budget in enumerate((26000, 8500, 2600)):
            r = decimate(m, max(60, int(len(m.f) * min(1, budget / usual)))) if isinstance(m, Geo) else m[l]
            if name == 'base': r = merge(r, decimate(strands[l], 1e9))
            lods.append(pack(r, blob))
        out[name] = lods
    hands = {}
    curled = heads0
    for s in ('Left', 'Right'):
        h = s + 'Hand'; off = J[h] - heads0[h]; al = heads0[h + 'Middle1'] - heads0[h]; ac = heads0[h + 'Index1'] - heads0[h + 'Pinky1']; al /= np.linalg.norm(al); ac -= al * ac.dot(al); ac /= np.linalg.norm(ac); pa = np.cross(al, ac)
        if np.dot(pa, heads0[h + 'Middle3'] - heads0[h + 'Middle1']) < 0: pa = -pa
        hands[s] = {'fingers': G1(al), 'thumb': G1(ac), 'palm': G1(pa), 'grip': G1(heads0[h + 'Middle1'] + pa * .030 - al * .012 + off)}
    people.append({'id': P['id'], 'joints': [G1(J[b]) for b in BONES], 'hands': hands, 'pieces': out, 'male': P['male']})
open(OUT + '/people.bin', 'wb').write(b''.join(blob))
json.dump({'bones': BONES, 'parents': [B[parent[b]] if parent[b] in B else (target(parent[b]) if parent[b] else -1) for b in BONES], 'people': people}, open(OUT + '/people.json', 'w'))
print('BIN', sum(map(len, blob)) // 1000, 'KB')

# --- textures ------------------------------------------------------------------------------------------------------
def pixels(img, size):
    im = img.copy(); im.scale(size, size); a = np.empty(size * size * 4, 'f4'); im.pixels.foreach_get(a); return a.reshape(size, size, 4)
def save(a, name, fmt='JPEG'):
    h, w = a.shape[:2]
    if a.shape[2] == 3: a = np.concatenate([a, np.ones((h, w, 1))], 2)
    im = bpy.data.images.new(name, w, h, alpha=fmt == 'PNG'); im.pixels.foreach_set(np.clip(a, 0, 1).astype('f4').ravel()); im.file_format = fmt; im.filepath_raw = OUT + '/' + name; im.save()
def blur(a, n):
    for ax in (0, 1):
        for _ in range(2): a = sum(np.roll(a, k, ax) for k in range(-n, n + 1)) / (2 * n + 1)
    return a
def normal(h, k):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k; dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k; n = np.stack([-dx, -dy, np.ones_like(h)], 2); return n / np.linalg.norm(n, axis=2, keepdims=True) * .5 + .5
S = 2048 if body.img.size[0] >= 2048 else 1024
sk = pixels(body.img, S); lum = sk[:, :, :3].mean(2); save(sk[:, :, :3], 'skin.jpg'); save(normal(lum - blur(lum, 6), 5.), 'skin_n.jpg')
# Stubble: paint the jaw in texture space
st = STUB; mask = np.zeros((S, S)); T = np.nonzero(st[body.f].max(1) > .02)[0]
for t in T:
    uvp = body.uv[t] * S; lo = np.floor(uvp.min(0)).astype(int); hi = np.ceil(uvp.max(0)).astype(int) + 1; xs, ys = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1])); a, b, c = uvp; den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
    if abs(den) < 1e-9: continue
    l1 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / den; l2 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / den; l3 = 1 - l1 - l2; ins = (l1 > -.05) & (l2 > -.05) & (l3 > -.05) & (xs >= 0) & (ys >= 0) & (xs < S) & (ys < S)
    mask[ys[ins], xs[ins]] = np.maximum(mask[ys[ins], xs[ins]], (l1 * st[body.f[t, 0]] + l2 * st[body.f[t, 1]] + l3 * st[body.f[t, 2]])[ins])
rng = np.random.default_rng(4); mask = blur(mask, 2); hairs = (rng.random((S, S)) - .5) * 1.3 + .8
m2 = sk[:, :, :3] * np.array([.97, .93, .90]); redness = np.clip(m2[:, :, :1] - m2[:, :, 1:2] - .16, 0, 1); m2 = m2 - redness * np.array([.35, .0, .0])
save(m2 * (1 - mask[:, :, None] * np.clip(hairs, .15, 1)[:, :, None] * np.array([.42, .38, .34])), 'skin_m.jpg')
print('STUBBLE', mask.max(), mask.mean())
cd = next(i for i in bpy.data.images if 'casualsuit01_diffuse' in i.name); cn = next(i for i in bpy.data.images if 'casualsuit01_normal' in i.name)
c = pixels(cd, 1024)[:, :, :3]; L = c.mean(2); save(np.repeat(np.clip(.78 + (L - blur(L, 40)) * 1.5 + (blur(L, 40) - L.mean()) * .5, 0, 1)[:, :, None], 3, 2), 'cloth.jpg'); save(pixels(cn, 1024)[:, :, :3], 'cloth_n.jpg')
h = pixels(hair.img, 1024); g = h[:, :, :3].mean(2, keepdims=True); on = h[:, :, 3] > .3; save(np.concatenate([np.repeat(np.clip(g / max(g[on].mean(), .01) * .62, 0, 1), 3, 2), h[:, :, 3:]], 2), 'hair.png', 'PNG')
e = pixels(eyes.img, 512)[:, :, :3]; r = np.clip((e[:, :, :1] - e[:, :, 1:2] - .08) * 4, 0, 1); save(np.clip(e * (1 - r) + r * e[:, :, :1] * np.array([1.25, .78, .48]), 0, 1), 'eye.jpg')
y, x = np.mgrid[0:256, 0:256] / 256 * math.tau * 16; wv = np.where(((x // math.pi).astype(int) + (y // math.pi).astype(int)) % 2, np.abs(np.sin(x)), np.abs(np.sin(y))) + rng.random((256, 256)) * .25; save(normal(wv, .55), 'weave_n.jpg')
# Strand heights for the fur shells: a jittered cell pattern that tiles
n = 512; cell = 32; jx, jy, jh = rng.random((3, cell, cell)); yy, xx = np.mgrid[0:n, 0:n] / n * cell; best = np.zeros((n, n))
for dy in (-1, 0, 1):
    for dx in (-1, 0, 1):
        cx, cy = np.floor(xx).astype(int) + dx, np.floor(yy).astype(int) + dy; a, b = cx % cell, cy % cell; d = np.hypot(xx - cx - .2 - .6 * jx[b, a], yy - cy - .2 - .6 * jy[b, a]); best = np.maximum(best, (.45 + .55 * jh[b, a]) * np.clip(1.15 - d * 1.05, 0, 1) ** .6)
best = np.clip(best, 0, 1); save(np.concatenate([np.repeat((.55 + .45 * best)[:, :, None], 3, 2), (.36 + .6 * best)[:, :, None]], 2), 'fuzz.png', 'PNG')
print('DONE')
