# Outils communs pour les modèles Blender du jeu (scripts lancés sans écran).
# Unité : 1 unité Blender = 1 stud Roblox. Avant du bâtiment vers -Y.
# Chaque fichier exporté contient 3 petits repères (MarkO à l'origine au sol, MarkF
# 10 studs vers l'avant, MarkR 10 studs vers la droite) : le jeu en déduit l'échelle
# et le sens réels après l'Importateur 3D de Roblox (World/ModelLoader.lua).
# Règle Roblox : un objet par matériau (=> une MeshPart), au plus ~20 000 triangles chacun.
# Les noms d'objets finissent par le matériau (« _Verre », « _Accent »…) : le jeu s'en sert
# pour appliquer le matériau Roblox et les couleurs du club (World/ModelLoader.lua).
import bpy, bmesh, math, os, sys

def out_dir(default):
    d = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else default
    os.makedirs(d, exist_ok=True)
    return d

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def _bsdf(m):
    m.use_nodes = True
    return m.node_tree.nodes["Principled BSDF"]

def _noise_rough(m, b, scale=40.0, lo=0.3, hi=0.7):
    # Rugosité irrégulière (aperçu seulement : l'export garde la couleur de base).
    nt = m.node_tree
    tex = nt.nodes.new("ShaderNodeTexNoise"); tex.inputs["Scale"].default_value = scale
    ramp = nt.nodes.new("ShaderNodeMapRange")
    ramp.inputs["To Min"].default_value = lo; ramp.inputs["To Max"].default_value = hi
    nt.links.new(tex.outputs["Fac"], ramp.inputs["Value"]); nt.links.new(ramp.outputs["Result"], b.inputs["Roughness"])

def materials():
    M = {}
    def new(key, rgb, metal=0.0, rough=0.5, emit=0.0, glass=False, noise=None):
        m = bpy.data.materials.new(key); b = _bsdf(m)
        b.inputs["Base Color"].default_value = (*rgb, 1)
        b.inputs["Metallic"].default_value = metal
        b.inputs["Roughness"].default_value = rough
        if glass:
            b.inputs["Transmission Weight"].default_value = 0.85
            b.inputs["IOR"].default_value = 1.5
        if emit:
            b.inputs["Emission Color"].default_value = (*rgb, 1)
            b.inputs["Emission Strength"].default_value = emit
        if noise:
            _noise_rough(m, b, *noise)
        M[key] = m
    new("Noir", (0.018, 0.018, 0.02), 0.55, 0.32)          # bardage métal noir
    new("Pierre", (0.035, 0.034, 0.033), 0.0, 0.5, noise=(25, 0.35, 0.6))  # pierre sombre
    new("Or", (0.80, 0.56, 0.20), 1.0, 0.22)                # or brossé
    new("Accent", (0.55, 0.36, 0.10), 0.6, 0.45)             # couleur principale du club (dans le jeu)
    new("Verre", (0.10, 0.14, 0.17), 0.0, 0.03, glass=True) # verre teinté
    new("Beton", (0.42, 0.41, 0.39), 0.0, 0.8, noise=(60, 0.65, 0.95))
    new("Metal", (0.55, 0.56, 0.58), 1.0, 0.35)             # acier, structures
    new("Interieur", (0.62, 0.58, 0.52), 0.0, 0.7)          # plafonds, cloisons
    new("Lumiere", (1.0, 0.82, 0.58), 0.0, 0.5, emit=6)     # bandeaux lumineux
    new("Siege", (0.62, 0.38, 0.06), 0.1, 0.4)             # sièges (couleur du club)
    new("Siege2", (0.03, 0.03, 0.035), 0.0, 0.45)           # sièges (2e couleur)
    new("Bois", (0.32, 0.17, 0.07), 0.0, 0.55, noise=(30, 0.45, 0.7))  # lames de bois
    new("Marbre", (0.55, 0.52, 0.47), 0.0, 0.25, noise=(12, 0.15, 0.4))  # marbre clair
    new("Toit", (0.09, 0.095, 0.10), 0.7, 0.4)              # couverture du toit
    new("Gazon", (0.06, 0.20, 0.05), 0.0, 0.9)
    return M

class Kit:
    def __init__(self, prefix):
        self.prefix = prefix
        self.M = materials()
        self.parts = {}   # (groupe, matériau) -> [objets]
        self.bms = {}     # (groupe, matériau) -> bmesh (petites boîtes en grand nombre)

    def fastbox(self, size, loc, m, group=""):
        import mathutils
        bm = self.bms.get((group, m))
        if bm is None:
            bm = bmesh.new(); self.bms[(group, m)] = bm
        mat = mathutils.Matrix.Translation(loc) @ mathutils.Matrix.Diagonal((*size, 1.0))
        bmesh.ops.create_cube(bm, size=1.0, matrix=mat)

    def _flush(self):
        for key, bm in self.bms.items():
            me = bpy.data.meshes.new("fb"); bm.to_mesh(me); bm.free()
            o = bpy.data.objects.new("fb", me); bpy.context.collection.objects.link(o)
            self._add(o, key[1], key[0])
        self.bms = {}

    def _add(self, o, m, group):
        o.data.materials.append(self.M[m])
        self.parts.setdefault((group, m), []).append(o)
        return o

    def box(self, size, loc, m, bevel=0.0, segs=2, group="", rot=(0, 0, 0)):
        bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
        o = bpy.context.object; o.scale = size
        bpy.ops.object.transform_apply(scale=True)
        if bevel:
            mod = o.modifiers.new("b", "BEVEL"); mod.width = bevel; mod.segments = segs; mod.limit_method = 'ANGLE'
            bpy.ops.object.modifier_apply(modifier="b")
        return self._add(o, m, group)

    def span(self, x0, x1, y0, y1, z0, z1, m, **kw):
        return self.box((x1 - x0, y1 - y0, z1 - z0), ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), m, **kw)

    def cyl(self, r, depth, loc, m, rot=(0, 0, 0), verts=24, group=""):
        bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc, rotation=rot, vertices=verts)
        return self._add(bpy.context.object, m, group)

    def profile(self, pts, x0, x1, m, group=""):
        # Prisme : profil (y, z) extrudé le long de X de x0 à x1.
        me = bpy.data.meshes.new("p"); bm = bmesh.new()
        a = [bm.verts.new((x0, y, z)) for y, z in pts]; b = [bm.verts.new((x1, y, z)) for y, z in pts]
        n = len(pts)
        bm.faces.new(a[::-1]); bm.faces.new(b)
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
        bm.normal_update(); bm.to_mesh(me); bm.free()
        o = bpy.data.objects.new("p", me); bpy.context.collection.objects.link(o)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.select_all(action='DESELECT'); o.select_set(True)
        bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.normals_make_consistent(inside=False); bpy.ops.object.mode_set(mode='OBJECT')
        return self._add(o, m, group)

    def transform_group(self, group, matrix):
        self._flush()
        for (g, _), objs in self.parts.items():
            if g == group:
                for o in objs:
                    o.matrix_world = matrix @ o.matrix_world

    def join(self):
        # Un objet par (groupe, matériau). Renvoie [(nom, triangles)].
        self._flush()
        report = []
        for (g, m), objs in self.parts.items():
            bpy.ops.object.select_all(action='DESELECT')
            for o in objs:
                o.select_set(True)
            bpy.context.view_layer.objects.active = objs[0]
            if len(objs) > 1:
                bpy.ops.object.join()
            o = bpy.context.object
            bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
            o.name = "_".join(p for p in (self.prefix, g, m) if p)
            tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
            report.append((o.name, tris))
            assert tris <= 20000, f"{o.name} : {tris} triangles (> 20 000)"
        self.exported = [bpy.data.objects[n] for n, _ in report]
        return report

    def export(self, path):
        marks = add_marks((0, 0, 0), (0, -1, 0), (-1, 0, 0))
        bpy.ops.object.select_all(action='DESELECT')
        for o in self.exported + marks:
            o.select_set(True)
        bpy.ops.export_scene.fbx(filepath=path, use_selection=True, global_scale=1.0, apply_unit_scale=True,
            axis_forward='-Z', axis_up='Y', object_types={'MESH'}, mesh_smooth_type='FACE', path_mode='COPY')
        # Les repères ne servent qu'au fichier : on les retire de la scène (aperçus).
        for o in marks:
            bpy.data.objects.remove(o, do_unlink=True)

    def bounds(self):
        xs, ys, zs = [], [], []
        for o in self.exported:
            for c in o.bound_box:
                w = o.matrix_world @ __import__("mathutils").Vector(c)
                xs.append(w.x); ys.append(w.y); zs.append(w.z)
        return (min(xs), max(xs)), (min(ys), max(ys)), (min(zs), max(zs))

# ---------------------------------------------------------------- aperçu (rendu)

def scene_setup(sun_elev=28, sun_rot=135, strength=0.9, samples=96, res=(1600, 900), exposure=0.0, sun_energy=3.2):
    scn = bpy.context.scene
    world = bpy.data.worlds.new("W"); scn.world = world; world.use_nodes = True
    nt = world.node_tree; bg = nt.nodes["Background"]
    sky = nt.nodes.new("ShaderNodeTexSky")
    for t in ("MULTIPLE_SCATTERING", "NISHITA", "HOSEK_WILKIE"):
        try:
            sky.sky_type = t; break
        except Exception:
            pass
    try:
        sky.sun_elevation = math.radians(sun_elev); sky.sun_rotation = math.radians(sun_rot)
    except Exception:
        pass
    nt.links.new(sky.outputs["Color"], bg.inputs["Color"]); bg.inputs["Strength"].default_value = strength
    bpy.ops.object.light_add(type='SUN', rotation=(math.radians(90 - sun_elev), 0, math.radians(sun_rot + 90)))
    sun = bpy.context.object; sun.data.energy = sun_energy; sun.data.angle = math.radians(1.5)
    sun.data.color = (1.0, 0.93, 0.85)
    scn.render.engine = 'CYCLES'; scn.cycles.samples = samples; scn.cycles.device = 'CPU'
    scn.cycles.use_denoising = True
    scn.render.resolution_x, scn.render.resolution_y = res
    try:
        scn.view_settings.view_transform = 'AgX'; scn.view_settings.look = 'AgX - Medium High Contrast'
    except Exception:
        scn.view_settings.view_transform = 'Filmic'
    scn.view_settings.exposure = exposure
    if os.environ.get("FC_FAST"):
        scn.cycles.samples = 16; scn.render.resolution_percentage = 50
    return scn

def ground(M, size=400):
    bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, -0.01))
    g = bpy.context.object
    m = bpy.data.materials.new("Sol"); b = _bsdf(m)
    b.inputs["Base Color"].default_value = (0.05, 0.05, 0.052, 1)
    _noise_rough(m, b, 80, 0.45, 0.8)
    g.data.materials.append(m)
    return g

def deco_box(size, loc, rgb, rough=0.6, metal=0.0, emit=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc); o = bpy.context.object; o.scale = size
    m = bpy.data.materials.new("d"); b = _bsdf(m)
    b.inputs["Base Color"].default_value = (*rgb, 1); b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*rgb, 1); b.inputs["Emission Strength"].default_value = emit
    o.data.materials.append(m); return o

def tree(loc, h=9.0, r=3.2):
    x, y = loc
    bpy.ops.mesh.primitive_cylinder_add(radius=0.35, depth=h * 0.55, location=(x, y, h * 0.27), vertices=8)
    t = bpy.context.object; mt = bpy.data.materials.new("tronc"); _bsdf(mt).inputs["Base Color"].default_value = (0.08, 0.05, 0.03, 1)
    t.data.materials.append(mt)
    mf = bpy.data.materials.new("feuilles"); bf = _bsdf(mf); bf.inputs["Base Color"].default_value = (0.035, 0.09, 0.025, 1); bf.inputs["Roughness"].default_value = 0.85
    try:
        bf.inputs["Subsurface Weight"].default_value = 0.2
    except Exception:
        pass
    tex = bpy.data.textures.new("n", "CLOUDS"); tex.noise_scale = 0.35
    for dx, dy, dz, rr in ((0, 0, 0.72, 1.0), (0.45, 0.2, 0.6, 0.7), (-0.4, -0.25, 0.62, 0.72), (0.1, -0.35, 0.85, 0.6), (-0.15, 0.4, 0.82, 0.62)):
        bpy.ops.mesh.primitive_ico_sphere_add(radius=r * rr, subdivisions=4, location=(x + dx * r, y + dy * r, h * dz))
        f = bpy.context.object
        d = f.modifiers.new("d", "DISPLACE"); d.texture = tex; d.strength = r * 0.3
        bpy.ops.object.shade_smooth()
        f.data.materials.append(mf)

def camera(loc, target, lens=35):
    bpy.ops.object.camera_add(location=loc); cam = bpy.context.object
    bpy.context.scene.camera = cam; cam.data.lens = lens
    bpy.ops.object.empty_add(location=target)
    c = cam.constraints.new('TRACK_TO'); c.target = bpy.context.object
    c.track_axis = 'TRACK_NEGATIVE_Z'; c.up_axis = 'UP_Y'
    return cam

def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)

def paving(size, loc):
    # Parvis en dalles (aperçu)
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc); o = bpy.context.object; o.scale = (*size, 1)
    m = bpy.data.materials.new("dalles"); b = _bsdf(m); nt = m.node_tree
    br = nt.nodes.new("ShaderNodeTexBrick"); br.inputs["Scale"].default_value = 1.0
    br.inputs["Color1"].default_value = (0.30, 0.29, 0.27, 1); br.inputs["Color2"].default_value = (0.24, 0.235, 0.225, 1)
    br.inputs["Mortar"].default_value = (0.12, 0.12, 0.12, 1); br.inputs["Mortar Size"].default_value = 0.01
    co = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (size[0] / 2.5, size[1] / 2.5, 1)
    nt.links.new(co.outputs["UV"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], br.inputs["Vector"])
    nt.links.new(br.outputs["Color"], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = 0.55
    o.data.materials.append(m); return o

def skyline(cx, cy, n=9, seed=3, spread=160, night=False):
    # Tours lointaines (aperçu) pour donner une ville en arrière-plan
    import random
    rnd = random.Random(seed)
    for i in range(n):
        w = rnd.uniform(14, 26); h = rnd.uniform(40, 110)
        x = cx + (i - n / 2) * spread / n + rnd.uniform(-6, 6); y = cy + rnd.uniform(-15, 15)
        o = deco_box((w, w * 0.8, h), (x, y, h / 2), (0.16, 0.2, 0.25), rough=0.08, metal=0.6)
        for k in range(int(h / 4)):
            lit = night and rnd.random() > 0.4
            deco_box((w + 0.1, w * 0.8 + 0.1, 0.5), (x, y, 2 + k * 4), (1.0, 0.8, 0.55) if lit else (0.10, 0.11, 0.12), emit=2 if lit else 0, rough=0.4)

def text(body, loc, size, rgb=(0.8, 0.56, 0.2), metal=1.0, extrude=0.08, rot=(math.pi / 2, 0, 0)):
    bpy.ops.object.text_add(location=loc, rotation=rot); t = bpy.context.object
    t.data.body = body; t.data.size = size; t.data.extrude = extrude; t.data.align_x = 'CENTER'; t.data.align_y = 'CENTER'
    m = bpy.data.materials.new("txt"); b = _bsdf(m); b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Metallic"].default_value = metal; b.inputs["Roughness"].default_value = 0.25
    t.data.materials.append(m); return t

def add_marks(origin, front, right, dist=10.0):
    """Repères MarkO / MarkF / MarkR (voir src/shared/MeshKit.lua) : origine au sol,
    `dist` studs vers l'avant et vers la droite du modèle (droite = avant x haut)."""
    out = []
    for name, d in (("MarkO", (0, 0, 0)), ("MarkF", front), ("MarkR", right)):
        loc = tuple(origin[i] + d[i] * dist for i in range(3))
        bpy.ops.mesh.primitive_cube_add(size=0.2, location=loc)
        o = bpy.context.object
        o.name = name
        o.data.name = name
        out.append(o)
    return out

def save_fit(k, path):
    # Taille et décalage à recopier dans src/shared/Models.lua (Models.FIT).
    import json
    (x0, x1), (y0, y1), (z0, z1) = k.bounds()
    fit = {"size": [round(x1 - x0, 2), round(z1 - z0, 2), round(y1 - y0, 2)],
           "offset": [round((x0 + x1) / 2, 2), 0, round((y0 + y1) / 2, 2)]}
    with open(path, "w") as f:
        json.dump(fit, f)
    print("FIT", os.path.basename(path), fit)
    return fit

def day_render(path, cam_loc, target, lens=32):
    scene_setup(sun_elev=35, sun_rot=150, samples=96, strength=0.25, exposure=-1.2, sun_energy=3.0)
    camera(cam_loc, target, lens=lens)
    render(path)

# ---------------------------------------------------------------- coque des bâtiments du club
B = 0.4  # dessus du socle (= plancher des Parts)

def glazing(k, x0, x1, y, z0, z1, step=2.2, mat_mullion="Noir"):
    k.span(x0, x1, y, y + 0.1, z0, z1, "Verre")
    n = max(1, round((x1 - x0) / step))
    for i in range(1, n):
        x = x0 + i * (x1 - x0) / n
        k.fastbox((0.14, 0.25, z1 - z0), (x, y - 0.05, (z0 + z1) / 2), mat_mullion)

def club_shell(k, W, D, H, floors, side="Noir", back="Pierre", glass_front=True, door=6.0, top_band=3.0, mullion="Noir"):
    """Coque commune : socle, murs, dalles, vitrage avant par étage, bandeau d'enseigne, toit."""
    x0, x1, y0, y1 = -W / 2, W / 2, -D / 2, D / 2
    top = B + H
    k.span(x0 - 0.4, x1 + 0.4, y0 - 0.8, y1 + 0.4, 0, B, "Pierre", bevel=0.06)
    k.span(x0, x0 + 0.6, y0, y1, B, top, side, bevel=0.06)
    k.span(x1 - 0.6, x1, y0, y1, B, top, side, bevel=0.06)
    k.span(x0, x1, y1 - 0.6, y1, B, top, back)
    # dalles et étages
    band_z = top - top_band
    levels = [B + i * (band_z - B) / floors for i in range(floors + 1)]
    for z in levels[1:-1]:
        k.span(x0, x1 + 0.2, y0 - 0.3, y1, z - 0.35, z + 0.35, "Noir", bevel=0.05)
    if glass_front:
        for a, b in zip(levels[:-1], levels[1:]):
            a2, b2 = a + (0.35 if a > B else 0), b - 0.35 if b < band_z else b
            glazing(k, x0 + 0.6, x1 - 0.6, y0 + 0.05, a2, b2, mat_mullion=mullion)
    # angles vitrés sur les côtés (le vitrage tourne l'angle) et joints du bardage
    for sx in (-1, 1):
        xo = sx * (W / 2 + 0.03)
        for a, b in zip(levels[:-1], levels[1:]):
            a2, b2 = a + (0.35 if a > B else 0), b - 0.35 if b < band_z else b
            k.span(xo - 0.05, xo + 0.05, y0 + 0.6, y0 + 5.0, a2, b2, "Verre")
            for yy in (y0 + 2.0, y0 + 3.5):
                k.fastbox((0.2, 0.14, b2 - a2), (xo, yy, (a2 + b2) / 2), "Noir")
        yy = y0 + 7.0
        while yy < y1 - 1:
            k.fastbox((0.06, 0.08, top - B), (sx * (W / 2 + 0.02), yy, (B + top) / 2), "Or" if side == "Marbre" else "Pierre")
            yy += 3.0
    # intérieur : plafonds lumineux, mur du fond
    for a, b in zip(levels[:-1], levels[1:]):
        for j in range(3):
            yy = y0 + 2.5 + j * (D - 4) / 3
            k.span(x0 + 1, x1 - 1, yy - 0.25, yy + 0.25, b - 0.5, b - 0.42, "Lumiere")
        if a > B:
            k.span(x0 + 0.6, x1 - 0.6, y0 + 0.4, y1 - 0.6, a - 0.35, a - 0.3, "Interieur")
    k.span(x0 + 0.6, x1 - 0.6, y1 - 0.8, y1 - 0.6, B, band_z, "Interieur")
    # bandeau d'enseigne (le jeu y pose le panneau) + filets dorés
    k.span(x0, x1, y0 - 0.3, y0 + 0.6, band_z, top + 1.1, "Noir", bevel=0.06)
    k.span(x0, x1, y0 - 0.38, y0 - 0.3, band_z + 0.15, band_z + 0.3, "Or")
    k.span(x0, x1, y0 - 0.38, y0 - 0.3, top + 0.75, top + 0.9, "Or")
    # toit-terrasse (dessus à 0,4 + H + 0,6) et acrotère
    k.span(x0, x1, y0, y1, top + 0.3, top + 0.6, "Toit")
    for (a, b, c, d) in ((x0, x1, y1 - 0.4, y1), (x0, x0 + 0.4, y0, y1), (x1 - 0.4, x1, y0, y1)):
        k.span(a, b, c, d, top, top + 1.1, "Noir")
    # porte : cadre doré + vantaux
    k.span(-door / 2 - 0.35, -door / 2, y0 - 0.15, y0 + 0.3, B, B + 7.5, "Or")
    k.span(door / 2, door / 2 + 0.35, y0 - 0.15, y0 + 0.3, B, B + 7.5, "Or")
    k.span(-door / 2 - 0.35, door / 2 + 0.35, y0 - 0.15, y0 + 0.3, B + 7.5, B + 7.9, "Or")
    k.span(-0.05, 0.05, y0 - 0.05, y0 + 0.2, B, B + 7.5, "Noir")
    return levels, band_z, top

