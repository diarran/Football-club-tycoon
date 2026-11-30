# Voitures de la ville : 6 modèles semi-réalistes générés par script (Blender headless).
#   python3 tools/blender/voitures.py -- assets/models [apercus]
# Chaque voiture = une carrosserie lissée (loft de sections arrondies, passages de roue
# creusés), vitres teintées, habitacle, roues avec flanc + jantes à branches + disques,
# optiques à LED, calandre, rétros, poignées, échappements. Un objet par matériau
# (Body, Cabin, Wheel, Rim, Headlights, Taillights, Trim, Chrome, Interior, Accent)
# pour que l'Importateur 3D de Roblox crée quelques MeshParts nommées comme les Parts
# actuelles : la peinture, les jantes et les néons du jeu continuent de marcher.
# Unités : 1 unité Blender = 1 stud. Avant de la voiture = +X ici (le jeu détecte
# l'avant grâce aux phares, l'orientation à l'import n'a donc pas d'importance).
import bpy, bmesh, math, sys, os
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "/tmp/voitures"
PREVIEW = argv[1] if len(argv) > 1 else None
ONLY = argv[2].split(",") if len(argv) > 2 else None
os.makedirs(OUT, exist_ok=True)

# ---------------------------------------------------------------- formes
# L = longueur, W = largeur, belt = hauteur de ceinture (haut de caisse), roof = hauteur
# du toit, clear = garde au sol, gh = vitrage (u = position relative -1 arrière .. +1 avant) :
# r0 base lunette, r1 fin du toit côté arrière, f1 début du pare-brise en haut, f0 base pare-brise.
WHEEL_R = 1.0
SHAPES = {
    "hatch": dict(L=9.0, W=4.6, belt=2.75, roof=4.2, clear=0.55, gh=(-0.93, -0.80, 0.12, 0.50), axle=0.66, nose=0.55, tail=0.25, wr=0.70),
    "sedan": dict(L=11.0, W=4.8, belt=2.65, roof=4.0, clear=0.5, gh=(-0.62, -0.30, 0.18, 0.50), axle=0.66, nose=0.55, tail=0.30, wr=0.70),
    "coupe": dict(L=10.5, W=4.8, belt=2.5, roof=3.7, clear=0.45, gh=(-0.72, -0.25, 0.10, 0.45), axle=0.66, nose=0.6, tail=0.35, wr=0.68),
    "suv": dict(L=11.5, W=5.2, belt=3.25, roof=5.0, clear=0.8, gh=(-0.94, -0.84, 0.25, 0.52), axle=0.66, nose=0.45, tail=0.25, wr=0.74),
    "sport": dict(L=11.0, W=5.0, belt=2.3, roof=3.4, clear=0.4, gh=(-0.78, -0.22, 0.05, 0.42), axle=0.64, nose=0.75, tail=0.4, wr=0.66, spoiler=True),
    "super": dict(L=11.5, W=5.2, belt=2.15, roof=3.15, clear=0.35, gh=(-0.58, -0.08, 0.22, 0.62), axle=0.64, nose=0.85, tail=0.35, wr=0.64, spoiler=True, stripe=True),
}

# ---------------------------------------------------------------- matériaux
def mat(name, rgb, metal=0.0, rough=0.5, alpha=1.0, emit=0.0, coat=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if coat:
        b.inputs["Coat Weight"].default_value = coat
        b.inputs["Coat Roughness"].default_value = 0.03
    if alpha < 1:
        b.inputs["Alpha"].default_value = alpha
        try:
            m.surface_render_method = 'BLENDED'
        except Exception:
            pass
    if emit:
        b.inputs["Emission Color"].default_value = (*rgb, 1)
        b.inputs["Emission Strength"].default_value = emit
    return m

PALETTE = {
    "Body": ((0.6, 0.02, 0.02), 0.6, 0.22, 1, 0, 1.0),
    "Cabin": ((0.015, 0.02, 0.028), 0.0, 0.02, 1, 0, 0),
    "Wheel": ((0.008, 0.008, 0.009), 0.0, 0.92, 1, 0, 0),
    "Rim": ((0.75, 0.76, 0.78), 1.0, 0.18, 1, 0, 0),
    "Headlights": ((1.0, 0.95, 0.85), 0.0, 0.1, 1, 6, 0),
    "Taillights": ((0.9, 0.03, 0.03), 0.0, 0.15, 1, 4, 0),
    "Trim": ((0.025, 0.025, 0.028), 0.2, 0.45, 1, 0, 0),
    "Chrome": ((0.9, 0.9, 0.92), 1.0, 0.08, 1, 0, 0),
    "Interior": ((0.05, 0.045, 0.045), 0.0, 0.7, 1, 0, 0),
    "Accent": ((0.83, 0.62, 0.2), 1.0, 0.25, 1, 0, 0),
}

def materials(body_rgb=None):
    M = {}
    for k, (rgb, me, ro, al, em, co) in PALETTE.items():
        if k == "Body" and body_rgb:
            rgb = body_rgb
        M[k] = mat(k + "_" + "%02x%02x%02x" % tuple(int(c * 255) for c in rgb), rgb, me, ro, al, em, co)
    return M

# ---------------------------------------------------------------- outils maillage
def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a))) if b != a else (1.0 if x >= a else 0.0)
    return t * t * (3 - 2 * t)

def mesh_obj(name, verts, faces, m, collect, smooth_shade=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.validate()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    me.materials.append(m)
    if smooth_shade:
        for p in me.polygons:
            p.use_smooth = True
    collect.append(o)
    return o

def grid_faces(nu, nv, offset=0, wrap_v=False):
    faces = []
    for i in range(nu - 1):
        for j in range(nv - (0 if wrap_v else 1)):
            j2 = (j + 1) % nv
            a, b = offset + i * nv + j, offset + i * nv + j2
            c, d = offset + (i + 1) * nv + j2, offset + (i + 1) * nv + j
            faces.append((a, b, c, d))
    return faces

def lathe(name, profile, center, axis_y_sign, segs, m, collect):
    """profile = [(r, y)] : rayon, décalage le long de l'axe Y (latéral). Axe = Y."""
    verts, faces = [], []
    cx, cy, cz = center
    for i in range(segs):
        a = 2 * math.pi * i / segs
        for (r, y) in profile:
            verts.append((cx + r * math.cos(a), cy + axis_y_sign * y, cz + r * math.sin(a)))
    n = len(profile)
    for i in range(segs):
        i2 = (i + 1) % segs
        for j in range(n - 1):
            a, b, c, d = i * n + j, i * n + j + 1, i2 * n + j + 1, i2 * n + j
            faces.append((a, b, c, d) if axis_y_sign > 0 else (a, d, c, b))
    return mesh_obj(name, verts, faces, m, collect)

def box(name, size, loc, m, collect, bevel=0.0, rot=(0, 0, 0), segs=2):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel:
        mod = o.modifiers.new("b", "BEVEL"); mod.width = bevel; mod.segments = segs
        bpy.ops.object.modifier_apply(modifier="b")
    o.data.materials.append(m)
    for p in o.data.polygons:
        p.use_smooth = bevel > 0
    collect.append(o)
    return o

def cyl(name, r, depth, loc, m, collect, rot=(math.pi / 2, 0, 0), verts=20, bevel=0.0):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc, rotation=rot, vertices=verts)
    o = bpy.context.object
    o.name = name
    if bevel:
        mod = o.modifiers.new("b", "BEVEL"); mod.width = bevel; mod.segments = 2; mod.limit_method = 'ANGLE'
        bpy.ops.object.modifier_apply(modifier="b")
    o.data.materials.append(m)
    collect.append(o)
    return o

# ---------------------------------------------------------------- carrosserie
class Car:
    def __init__(self, shape):
        self.s = SHAPES[shape]
        s = self.s
        self.L, self.W = s["L"], s["W"]
        self.axle = s["axle"] * self.L / 2

    # demi-largeur en plan (coins arrondis) et profils longitudinaux
    def half_w(self, u):
        p = 4.0
        return self.W / 2 * max(0.62, (1 - abs(u) ** p) ** (1 / p))

    def bottom(self, u):
        s = self.s
        z = s["clear"] + 0.35 * smooth(0.78, 1.0, abs(u)) ** 1.5
        return z

    def belt(self, u):
        s = self.s
        b = s["belt"]
        b -= s["nose"] * smooth(0.25, 1.0, u) ** 1.6          # capot plongeant
        b -= s["tail"] * smooth(0.55, 1.0, -u) ** 2.0          # coffre arrondi
        b += 0.10 * smooth(-0.2, -0.75, u) * (1 - smooth(-0.8, -1.0, u))  # ligne qui remonte vers l'arrière
        return b

    def gh_height(self, u):
        r0, r1, f1, f0 = self.s["gh"]
        up = smooth(r0, r1, u) * (1 - smooth(f1, f0, u))
        return (self.s["roof"] - self.s["belt"]) * up ** 0.85

    # demi-profil (y, z) d'une section ; 13 points du bas (centre) au toit (centre)
    def profile(self, u):
        w = self.half_w(u)
        zb = self.bottom(u)
        bt = self.belt(u)
        hb = bt - zb
        hg = self.gh_height(u)
        wg = w * 0.90
        wr = w * self.s["wr"] / 0.9 * 0.9
        crown = 0.12 + 0.06 * (1 - smooth(0.0, 0.3, hg))
        top = bt + hg
        e = smooth(0.9, 1.0, abs(u))
        mid = (zb + bt) / 2
        zb = zb + (mid - zb) * 0.22 * e
        bt_side = bt - (bt - mid) * 0.10 * e
        w = w * (1 - 0.06 * e)
        hb = bt_side - zb
        pts = [
            (0.0, zb),
            (w * 0.78, zb),
            (w * 0.95, zb + 0.08 * hb),
            (w * 1.0, zb + 0.30 * hb),
            (w * 1.0, zb + 0.62 * hb),
            (w * 0.985, zb + 0.86 * hb),
            (w * 0.94, bt_side + (bt - bt_side) * 0.7),
            (wg, bt + 0.04 + 0.03 * hg),
            (wg * 0.6 + wr * 0.4, bt + 0.45 * hg),
            (wr, bt + 0.85 * hg),
            (wr * 0.9, top + crown * 0.55),
            (wr * 0.55, top + crown * 0.9),
            (0.0, top + crown),
        ]
        return pts

    def rings_u(self, n):
        us = []
        for i in range(n):
            t = -1 + 2 * i / (n - 1)
            us.append(math.sin(t * math.pi / 2) * 0.997 + 0.003 * t)
        return us

    # recul des points haut/bas aux extrémités : nez et poupe arrondis vus de profil
    def xof(self, u, z, prof):
        zb, bt = prof[0][1], prof[6][1]
        c, half = (zb + bt) / 2, max(0.2, (bt - zb) / 2)
        e = smooth(0.7, 1.0, abs(u))
        t = min(1.0, ((z - c) / half) ** 2)
        k = 0.42 if u > 0 else 0.36
        return u * self.L / 2 - (1 if u > 0 else -1) * k * e * t

    # point de surface : u (longueur), s (indice fractionnaire du profil), côté (+1/-1)
    def point(self, u, s, side=1):
        pts = self.profile(u)
        i = max(0, min(len(pts) - 2, int(math.floor(s))))
        f = s - i
        y = pts[i][0] * (1 - f) + pts[i + 1][0] * f
        z = pts[i][1] * (1 - f) + pts[i + 1][1] * f
        return Vector((self.xof(u, z, pts), side * y, z))

    def normal(self, u, s, side=1):
        e = 0.002
        du = self.point(min(1, u + e), s, side) - self.point(max(-1, u - e), s, side)
        ds = self.point(u, min(12, s + 0.02), side) - self.point(u, max(0, s - 0.02), side)
        n = du.cross(ds)
        if n.length < 1e-9:
            return Vector((1 if u > 0 else -1, 0, 0))
        n.normalize()
        p = self.point(u, s, side)
        pts = self.profile(u)
        mid = Vector((p.x * 0.6, 0, (pts[0][1] + pts[-1][1]) / 2))
        if n.dot(p - mid) < 0:
            n = -n
        return n

    def patch(self, name, u0, u1, s0, s1, off, m, collect, nu=10, nv=4, side=1, clip=None):
        """Panneau posé sur la carrosserie (vitre, optique…), décalé de `off` vers l'extérieur."""
        verts = []
        for i in range(nu):
            u = u0 + (u1 - u0) * i / (nu - 1)
            for j in range(nv):
                s = s0 + (s1 - s0) * j / (nv - 1)
                if clip:
                    s = clip(u, s)
                p = self.point(u, s, side) + self.normal(u, s, side) * off
                verts.append(tuple(p))
        faces = grid_faces(nu, nv)
        o = mesh_obj(name, verts, faces, m, collect)
        # oriente les faces vers l'extérieur (même sens que la normale de carrosserie)
        um, sm = (u0 + u1) / 2, (s0 + s1) / 2
        want = self.normal(um, sm, side)
        f0 = o.data.polygons[len(o.data.polygons) // 2]
        if f0.normal.dot(want) < 0:
            for poly in o.data.polygons:
                poly.flip()
        return o

    def body(self, m, collect):
        us = self.rings_u(64)
        verts, rows = [], []
        for u in us:
            half = self.profile(u)
            ring = [(y, z) for (y, z) in half] + [(-y, z) for (y, z) in reversed(half[1:-1])]
            rows.append(len(verts))
            for (y, z) in ring:
                verts.append((self.xof(u, z, half), y, z))
        nv = 13 + 11
        faces = grid_faces(len(us), nv, wrap_v=True)
        # bouchons avant/arrière : éventail autour d'un point central (face légèrement bombée)
        for r, u, sgn in ((rows[0], us[0], -1), (rows[-1], us[-1], 1)):
            half = self.profile(u)
            zc = (half[0][1] + half[6][1]) / 2
            ci = len(verts)
            verts.append((u * self.L / 2 + sgn * 0.04, 0.0, zc))
            for j in range(nv):
                a, b2 = r + j, r + (j + 1) % nv
                faces.append((a, b2, ci) if sgn < 0 else (b2, a, ci))
        o = mesh_obj("Body", verts, faces, m, collect)
        bpy.context.view_layer.objects.active = o
        me = o.data
        bm = bmesh.new(); bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.002)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me); bm.free()
        # lissage : une subdivision (avant de creuser les passages de roues, qui restent nets)
        mod = o.modifiers.new("sub", "SUBSURF"); mod.levels = 1; mod.render_levels = 1
        bpy.ops.object.modifier_apply(modifier="sub")
        return o

    def cut_arches(self, body, trim):
        for x in (self.axle, -self.axle):
            for side in (1, -1):
                bpy.ops.mesh.primitive_cylinder_add(radius=WHEEL_R * 1.2, depth=1.6, vertices=40,
                                                    location=(x, side * (self.W / 2 + 0.05), WHEEL_R * 1.02), rotation=(math.pi / 2, 0, 0))
                c = bpy.context.object
                c.data.materials.append(trim)
                mod = body.modifiers.new("arch", "BOOLEAN"); mod.operation = 'DIFFERENCE'; mod.object = c; mod.solver = 'EXACT'
                bpy.context.view_layer.objects.active = body
                bpy.ops.object.modifier_apply(modifier="arch")
                bpy.data.objects.remove(c)
        # les faces creusées prennent la matière « Trim » : on les sépare dans l'objet Trim
        body.data.materials.append(trim) if trim.name not in [mm.name for mm in body.data.materials] else None


def build_car(shape, body_rgb=None, rims_rgb=None, location=(0, 0, 0), rot_z=0.0, tag=""):
    car = Car(shape)
    s = car.s
    M = materials(body_rgb)
    if rims_rgb:
        M["Rim"] = mat("Rim_%s" % tag, rims_rgb, 1.0, 0.2)
    objs = {k: [] for k in M}
    L, W = car.L, car.W
    body = car.body(M["Body"], objs["Body"])
    car.cut_arches(body, M["Trim"])

    gh = s["gh"]
    r0, r1, f1, f0 = gh
    # --- vitres : pare-brise, lunette, vitres latérales (montants = carrosserie visible)
    def ws_clip(u, s_):
        return s_
    car.patch("Windshield", f1 - 0.02, f0 - 0.04, 9.25, 12.0, 0.015, M["Cabin"], objs["Cabin"], nu=8, nv=5)
    car.patch("Windshield", f1 - 0.02, f0 - 0.04, 9.25, 12.0, 0.015, M["Cabin"], objs["Cabin"], nu=8, nv=5, side=-1)
    car.patch("RearGlass", r0 + 0.035, r1 + 0.02, 9.25, 12.0, 0.015, M["Cabin"], objs["Cabin"], nu=8, nv=5)
    car.patch("RearGlass", r0 + 0.035, r1 + 0.02, 9.25, 12.0, 0.015, M["Cabin"], objs["Cabin"], nu=8, nv=5, side=-1)
    # vitres latérales entre le montant A et le montant C, coupées par le montant B
    a_end = f0 - 0.10
    c_start = r0 + (0.16 if r1 - r0 > 0.2 else 0.05)
    b = (a_end + c_start) / 2 + 0.04
    def side_clip(u, s_):
        # suit la ligne de toit : on reste sous le haut du vitrage là où il descend
        hg = car.gh_height(u)
        full = car.s["roof"] - car.s["belt"]
        k = hg / full if full else 0
        top = 7.15 + (9.35 - 7.15) * min(1, k * 1.25)
        return 7.15 + (top - 7.15) * (s_ - 7.15) / (9.35 - 7.15)
    for side in (1, -1):
        car.patch("SideWindow", b + 0.035, a_end, 7.15, 9.35, 0.012, M["Cabin"], objs["Cabin"], nu=10, nv=4, side=side, clip=side_clip)
        car.patch("SideWindow", c_start, b - 0.035, 7.15, 9.35, 0.012, M["Cabin"], objs["Cabin"], nu=10, nv=4, side=side, clip=side_clip)
        # joints de vitres chromés (bas des vitres)
        car.patch("WindowLine", c_start, a_end, 6.9, 7.1, 0.02, M["Chrome"], objs["Chrome"], nu=12, nv=2, side=side)
        # bas de caisse noir + joncs
        car.patch("Skirt", -car.axle / (L / 2) + 0.2, car.axle / (L / 2) - 0.2, 1.0, 2.4, 0.012, M["Trim"], objs["Trim"], nu=8, nv=3, side=side)
        # poignées de porte
        for u in ((b + a_end) / 2 + 0.03, (b + c_start) / 2 - 0.02) if r1 - r0 > 0.08 or True else ():
            p = car.point(u, 5.4, side) + car.normal(u, 5.4, side) * 0.04
            box("Handle", (0.55, 0.08, 0.12), tuple(p), M["Chrome"], objs["Chrome"], bevel=0.03)
        # rétroviseurs
        p = car.point(a_end + 0.02, 7.3, side) + Vector((0, side * 0.35, 0.18))
        box("Mirror", (0.5, 0.5, 0.36), tuple(p), M["Body"], objs["Body"], bevel=0.12)
        box("MirrorArm", (0.18, 0.4, 0.1), tuple(p + Vector((-0.05, -side * 0.3, -0.12))), M["Trim"], objs["Trim"])
        box("MirrorGlass", (0.02, 0.38, 0.26), tuple(p + Vector((-0.26, 0, 0))), M["Chrome"], objs["Chrome"])
        # optiques avant : LED effilées qui épousent le coin du capot
        car.patch("Headlight", 0.90, 0.985, 5.0, 5.9, 0.02, M["Headlights"], objs["Headlights"], nu=6, nv=3, side=side)
        car.patch("HeadlightHousing", 0.885, 0.99, 4.6, 6.1, 0.01, M["Trim"], objs["Trim"], nu=6, nv=3, side=side)
        # feux arrière
        car.patch("Taillight", -0.993, -0.90, 5.0, 5.85, 0.02, M["Taillights"], objs["Taillights"], nu=6, nv=3, side=side)
        # clignotant / feu latéral
        p = car.point(0.84, 4.6, side) + car.normal(0.84, 4.6, side) * 0.02
        box("SideMarker", (0.35, 0.05, 0.09), tuple(p), M["Headlights"], objs["Headlights"], bevel=0.02)

    # --- face avant (bouchon plat à x = L/2)
    fx = L / 2
    pf = car.profile(1.0)
    zb, bt = pf[0][1], pf[6][1]
    wend = car.half_w(1.0)
    box("Grille", (0.08, wend * 1.3, (bt - zb) * 0.32), (fx - 0.02, 0, zb + (bt - zb) * 0.36), M["Trim"], objs["Trim"], bevel=0.05)
    for k in range(4):
        box("GrilleBar", (0.1, wend * 1.2, 0.04), (fx + 0.01, 0, zb + (bt - zb) * (0.25 + 0.075 * k)), M["Chrome"], objs["Chrome"])
    box("Splitter", (0.4, W * 0.7, 0.1), (fx - 0.25, 0, zb + 0.03), M["Trim"], objs["Trim"], bevel=0.04)
    for side in (1, -1):
        box("FogLight", (0.06, 0.4, 0.16), (fx - 0.12, side * wend * 0.78, zb + (bt - zb) * 0.18), M["Headlights"], objs["Headlights"], bevel=0.04)
    # --- face arrière
    rx = -L / 2
    pr = car.profile(-1.0)
    zbr, btr = pr[0][1], pr[6][1]
    wr = car.half_w(-1.0)
    box("TailBar", (0.06, wr * 1.6, 0.12), (rx + 0.03, 0, zbr + (btr - zbr) * 0.72), M["Taillights"], objs["Taillights"], bevel=0.03)
    box("Diffuser", (0.5, W * 0.62, 0.25), (rx + 0.45, 0, zbr + 0.08), M["Trim"], objs["Trim"], bevel=0.05)
    box("PlateRecess", (0.04, 2.5, 0.62), (rx + 0.02, 0, zbr + (btr - zbr) * 0.42), M["Trim"], objs["Trim"], bevel=0.02)
    nx = 2 if shape in ("sport", "super") else 1
    for side in ((1, -1) if nx == 2 else (1,)):
        for k in range(1 if nx == 1 else 2):
            y = side * (W * 0.32 - k * 0.45)
            cyl("Exhaust", 0.16, 0.6, (rx + 0.4, y, zbr + 0.12), M["Chrome"], objs["Chrome"], rot=(0, math.pi / 2, 0), verts=14)
    # --- dessous + passages de roues
    box("Underbody", (L * 0.92, W * 0.9, 0.08), (0, 0, s["clear"] + 0.06), M["Trim"], objs["Trim"])
    # --- habitacle (visible derrière les vitres)
    zi = s["belt"] - 0.2
    for seat_x in (0.15 * L / 2, -0.2 * L / 2):
        if seat_x < r1 * L / 2 + 0.3 and shape in ("sport", "super", "coupe"):
            continue
        for side in (1, -1):
            box("Seat", (0.9, 1.05, 0.35), (seat_x - 0.1, side * W * 0.22, zi - 0.35), M["Interior"], objs["Interior"], bevel=0.1)
            box("SeatBack", (0.3, 1.0, 1.25), (seat_x - 0.6, side * W * 0.22, zi + 0.3), M["Interior"], objs["Interior"], bevel=0.12, rot=(0, math.radians(-12), 0))
    dash_x = (f0 - 0.08) * L / 2
    box("Dash", (0.9, W * 0.82, 0.5), (dash_x - 0.4, 0, zi + 0.1), M["Interior"], objs["Interior"], bevel=0.15)
    bpy.ops.mesh.primitive_torus_add(major_radius=0.34, minor_radius=0.05, major_segments=16, minor_segments=6,
                                     location=(dash_x - 1.0, W * 0.22, zi + 0.35), rotation=(0, math.radians(70), 0))
    o = bpy.context.object; o.name = "SteeringWheel"; o.data.materials.append(M["Interior"]); objs["Interior"].append(o)
    # --- aileron, bande
    if s.get("spoiler"):
        h = 0.55 if shape == "sport" else 0.4
        wing_x = -L / 2 + 0.75
        top = car.point(wing_x / (L / 2), 12.0).z
        box("Wing", (0.9, W * 0.86, 0.1), (wing_x, 0, top + h), M["Trim"], objs["Trim"], bevel=0.04)
        for side in (1, -1):
            box("WingPlate", (0.9, 0.06, 0.5), (wing_x, side * W * 0.43, top + h - 0.1), M["Trim"], objs["Trim"])
            box("WingStrut", (0.25, 0.08, h), (wing_x + 0.1, side * W * 0.22, top + h / 2), M["Trim"], objs["Trim"])
    if s.get("stripe"):
        for side in (1, -1):
            for (a0, a1, n) in ((-0.99, r0 + 0.02, 8), (r1 + 0.02, f1 - 0.02, 10), (f0 - 0.03, 0.995, 14)):
                if a1 > a0:
                    car.patch("Stripe", a0, a1, 11.55, 12.0, 0.012, M["Accent"], objs["Accent"], nu=n, nv=2, side=side)
    # --- roues : pneu avec flanc arrondi, jante 5 doubles branches, disque + étrier
    tire_w = 0.8
    for x in (car.axle, -car.axle):
        for side in (1, -1):
            yc = side * (W / 2 - tire_w / 2 - 0.22)
            cx, cz = x, WHEEL_R
            r = WHEEL_R
            prof = [(0.70, -tire_w / 2), (0.88, -tire_w / 2 - 0.02), (0.975, -tire_w / 2 + 0.06), (r, -tire_w / 2 + 0.18),
                    (r, tire_w / 2 - 0.18), (0.975, tire_w / 2 - 0.06), (0.88, tire_w / 2 + 0.02), (0.72, tire_w / 2), (0.70, tire_w / 2 - 0.1)]
            lathe("Tire", prof, (cx, yc, cz), side, 28, M["Wheel"], objs["Wheel"])
            # cuvette de jante
            rim_prof = [(0.71, tire_w / 2 - 0.02), (0.69, tire_w / 2 + 0.01), (0.64, tire_w / 2 - 0.06), (0.6, -tire_w / 2 + 0.1)]
            lathe("RimBarrel", rim_prof, (cx, yc, cz), side, 24, M["Rim"], objs["Rim"])
            ys = yc + side * (tire_w / 2 - 0.06)
            for k in range(5):
                a = 2 * math.pi * k / 5
                for da in (-0.13, 0.13):
                    aa = a + da
                    mx, mz = cx + math.cos(aa) * 0.38, cz + math.sin(aa) * 0.38
                    box("Spoke", (0.1, 0.07, 0.56), (mx, ys, mz), M["Rim"], objs["Rim"], rot=(0, -aa + math.pi / 2, 0))
            cyl("Hub", 0.15, 0.1, (cx, ys + side * 0.02, cz), M["Rim"], objs["Rim"], verts=12)
            cyl("Cap", 0.08, 0.06, (cx, ys + side * 0.07, cz), M["Chrome"], objs["Chrome"], verts=10)
            cyl("Disc", 0.55, 0.06, (cx, yc + side * 0.05, cz), M["Chrome"], objs["Chrome"], verts=18)
            caliper = M["Accent"] if shape in ("sport", "super", "coupe") else M["Trim"]
            box("Caliper", (0.3, 0.16, 0.34), (cx - 0.4, yc + side * 0.12, cz + 0.2), caliper, objs["Accent" if caliper == M["Accent"] else "Trim"], bevel=0.05)
    # --- regroupement : un objet par matériau, nommé comme les Parts du jeu
    final = []
    for k, lst in objs.items():
        lst = [o for o in lst if o.name in bpy.data.objects]
        if not lst:
            continue
        bpy.ops.object.select_all(action='DESELECT')
        for o in lst:
            o.select_set(True)
        bpy.context.view_layer.objects.active = lst[0]
        if len(lst) > 1:
            bpy.ops.object.join()
        o = bpy.context.object
        o.name = k + tag
        o.data.name = k
        final.append(o)
    # Body : les faces creusées par les passages de roues portent la matière Trim → objet Trim
    b = bpy.data.objects["Body" + tag]
    if len(b.data.materials) > 1:
        bpy.ops.object.select_all(action='DESELECT'); b.select_set(True); bpy.context.view_layer.objects.active = b
        bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='DESELECT')
        b.active_material_index = [i for i, mm in enumerate(b.data.materials) if mm.name.startswith("Trim")][0]
        bpy.ops.object.material_slot_select(); bpy.ops.mesh.separate(type='SELECTED'); bpy.ops.object.mode_set(mode='OBJECT')
        liner = [o for o in bpy.context.selected_objects if o != b][0]
        trim = bpy.data.objects.get("Trim" + tag)
        bpy.ops.object.select_all(action='DESELECT'); liner.select_set(True); trim.select_set(True); bpy.context.view_layer.objects.active = trim
        bpy.ops.object.join()
        for poly in trim.data.polygons:
            poly.material_index = 0
        while len(trim.data.materials) > 1:
            trim.data.materials.pop(index=len(trim.data.materials) - 1)
        # retire la matière Trim restée sur Body
        b.active_material_index = len(b.data.materials) - 1
        bpy.context.view_layer.objects.active = b
        bpy.ops.object.material_slot_remove()
    final = [bpy.data.objects[n] for n in [o.name for o in final] if n in bpy.data.objects]
    for o in final:
        # angle de lissage : arêtes vives au-delà de 40°
        try:
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.shade_auto_smooth(angle=math.radians(40))
        except Exception:
            pass
    # placement de la voiture entière (aperçus) : parent vide déplacé/tourné
    if rot_z or tuple(location) != (0, 0, 0):
        root = bpy.data.objects.new("Car" + tag, None)
        bpy.context.scene.collection.objects.link(root)
        for o in final:
            o.parent = root
        root.location = location
        root.rotation_euler.z = rot_z
    return final


def tri_count(objs):
    return sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def marker(name, loc, collect):
    bpy.ops.mesh.primitive_cube_add(size=0.2, location=loc)
    o = bpy.context.object
    o.name = name
    o.data.materials.append(mat("Mark", (1, 0, 1)))
    collect.append(o)
    return o


def add_markers(key, origin, front, right, dist=10.0):
    """Repères MarkO/MarkF/MarkR (voir src/shared/MeshKit.lua) : origine au sol,
    10 studs vers l'avant et vers la droite du modèle."""
    out = []
    o = Vector(origin)
    marker("MarkO@" + key, tuple(o), out)
    marker("MarkF@" + key, tuple(o + Vector(front) * dist), out)
    marker("MarkR@" + key, tuple(o + Vector(right) * dist), out)
    return out


def export_all(path):
    """Les 6 voitures dans un seul fichier : pièces « Body@Car_sedan »…"""
    reset()
    all_objs, report = [], {}
    for i, shape in enumerate(SHAPES):
        objs = build_car(shape, tag="@Car_" + shape)
        off = Vector((0, i * 12.0, 0))
        for o in objs:
            o.location = Vector(o.location) + off
        # avant = +X, droite de la voiture = -Y, origine = centre au sol
        objs += add_markers("Car_" + shape, off, (1, 0, 0), (0, -1, 0))
        report[shape] = tri_count(objs)
        all_objs += objs
    bpy.ops.object.select_all(action='DESELECT')
    for o in all_objs:
        o.select_set(True)
    bpy.ops.export_scene.fbx(filepath=path, use_selection=True, global_scale=1.0, apply_unit_scale=True,
                             axis_forward='-Z', axis_up='Y', object_types={'MESH'}, mesh_smooth_type='FACE', use_mesh_modifiers=True)
    biggest = max(tri_count([o]) for o in all_objs)
    print("export", path, "triangles par voiture:", report, "plus gros maillage:", biggest)
    return report


if __name__ == "__main__":
    export_all(os.path.join(OUT, "voitures.fbx"))
