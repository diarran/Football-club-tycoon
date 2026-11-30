# Bâtiments du centre-ville en semi-réaliste détaillé (Blender headless) :
#   python3 tools/blender/centre_ville.py -- assets/models
# Concessionnaire, hôtel du club, banque, café/restaurant, tour haute, tour moyenne et
# ballon géant du rond-point, dans un seul fichier centre_ville.fbx. Les pièces
# s'appellent « Matière@Clé » (ex. « Glass@CityBank ») et chaque modèle a ses repères
# MarkO/MarkF/MarkR : voir src/shared/MeshKit.lua et src/server/World/MeshSwap.lua.
#
# Les mesures reprennent exactement celles de src/server/World/CityBuildings.lua
# (les murs en Parts restent comme collisions invisibles) : on écrit les positions
# dans le repère du jeu (x droite, y haut, z arrière ; façade côté -z) et g() les
# convertit pour Blender (façade côté +Y, haut = Z).
# Ce qui reste en Parts dans le jeu n'est PAS modélisé ici : guichets, enseignes et
# publicités (textes traduits), voitures, comptoirs, plateaux, stores des cafés,
# terrasses, sols de showroom, parkings, jardinières.
import bpy, bmesh, math, sys, os
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "/tmp/centre_ville"
os.makedirs(OUT, exist_ok=True)

# ------------------------------------------------------------------ matières
# Noms = clés de MeshSwap.LOOK (couleur/matière Roblox appliquées dans le jeu).
def mat(name, rgb, metal=0.0, rough=0.5, alpha=1.0, emit=0.0, noise=0.0, transmission=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if transmission:
        b.inputs["Transmission Weight"].default_value = transmission
    if alpha < 1:
        b.inputs["Alpha"].default_value = alpha
    if emit:
        b.inputs["Emission Color"].default_value = (*rgb, 1)
        b.inputs["Emission Strength"].default_value = emit
    if noise:
        # grain de la pierre / du béton pour les aperçus (Roblox applique ses propres textures)
        tex = nt.nodes.new("ShaderNodeTexNoise"); tex.inputs["Scale"].default_value = 40; tex.inputs["Detail"].default_value = 6
        bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = noise
        nt.links.new(tex.outputs[0], bump.inputs["Height"]); nt.links.new(bump.outputs[0], b.inputs["Normal"])
        mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = 'RGBA'
        mix.inputs[0].default_value = 0.25
        mix.inputs[6].default_value = (*rgb, 1)
        mix.inputs[7].default_value = (rgb[0] * 0.75, rgb[1] * 0.75, rgb[2] * 0.75, 1)
        nt.links.new(tex.outputs[0], mix.inputs[0])
        nt.links.new(mix.outputs[2], b.inputs["Base Color"])
    return m

MATS = {
    "Glass": lambda: mat("Glass", (0.05, 0.075, 0.095), 0.6, 0.04),
    "Frame": lambda: mat("Frame", (0.025, 0.025, 0.03), 0.8, 0.35),
    "Gold": lambda: mat("Gold", (0.83, 0.62, 0.22), 1.0, 0.22),
    "Stone": lambda: mat("Stone", (0.78, 0.74, 0.66), 0.0, 0.7, noise=0.15),
    "Marble": lambda: mat("Marble", (0.88, 0.86, 0.82), 0.0, 0.25, noise=0.05),
    "Concrete": lambda: mat("Concrete", (0.17, 0.175, 0.19), 0.0, 0.75, noise=0.2),
    "Granite": lambda: mat("Granite", (0.07, 0.07, 0.08), 0.0, 0.4, noise=0.1),
    "Light": lambda: mat("Light", (1.0, 0.85, 0.62), 0.0, 0.3, emit=5.0),
    "White": lambda: mat("White", (0.92, 0.92, 0.9), 0.0, 0.35),
    "Black": lambda: mat("Black", (0.02, 0.02, 0.022), 0.0, 0.4),
    "Brick": lambda: mat("Brick", (0.36, 0.15, 0.1), 0.0, 0.85, noise=0.3),
    "Wood": lambda: mat("Wood", (0.32, 0.2, 0.12), 0.0, 0.6),
    "Green": lambda: mat("Green", (0.12, 0.25, 0.08), 0.0, 0.8),
}

class Build:
    """Collecte les objets d'un bâtiment par matière, en coordonnées du jeu."""

    def __init__(self, key):
        self.key = key
        self.objs = {}

    def _add(self, o, m):
        o.data.materials.append(MATS[m]())
        self.objs.setdefault(m, []).append(o)
        return o

    @staticmethod
    def g(x, y, z):
        return (x, -z, y)

    def box(self, m, size, center, bevel=0.0, rot_y=0.0):
        sx, sy, sz = size
        bpy.ops.mesh.primitive_cube_add(size=1, location=self.g(*center), rotation=(0, 0, rot_y))
        o = bpy.context.object
        o.scale = (sx, sz, sy)
        bpy.ops.object.transform_apply(scale=True, rotation=True)
        if bevel:
            mod = o.modifiers.new("b", "BEVEL"); mod.width = bevel; mod.segments = 2
            bpy.ops.object.modifier_apply(modifier="b")
        return self._add(o, m)

    def block(self, m, size, base, bevel=0.0):
        x, y, z = base
        return self.box(m, size, (x, y + size[1] / 2, z), bevel)

    def cyl(self, m, dia, h, base, verts=24, bevel=0.0):
        x, y, z = base
        bpy.ops.mesh.primitive_cylinder_add(radius=dia / 2, depth=h, vertices=verts, location=self.g(x, y + h / 2, z))
        o = bpy.context.object
        if bevel:
            mod = o.modifiers.new("b", "BEVEL"); mod.width = bevel; mod.segments = 2; mod.limit_method = 'ANGLE'
            bpy.ops.object.modifier_apply(modifier="b")
        for p in o.data.polygons:
            p.use_smooth = len(p.vertices) == 4
        return self._add(o, m)

    def mesh(self, m, verts, faces, smooth=False):
        me = bpy.data.meshes.new("m")
        me.from_pydata([self.g(*v) for v in verts], [], faces)
        me.validate()
        o = bpy.data.objects.new("o", me)
        bpy.context.scene.collection.objects.link(o)
        for p in me.polygons:
            p.use_smooth = smooth
        return self._add(o, m)

    def lathe(self, m, profile, base, segs=24):
        """Profil (rayon, hauteur) tourné autour de l'axe vertical posé en `base`."""
        x0, y0, z0 = base
        verts, faces = [], []
        n = len(profile)
        for i in range(segs):
            a = 2 * math.pi * i / segs
            for (r, h) in profile:
                verts.append((x0 + r * math.cos(a), y0 + h, z0 + r * math.sin(a)))
        for i in range(segs):
            i2 = (i + 1) % segs
            for j in range(n - 1):
                faces.append((i * n + j, i2 * n + j, i2 * n + j + 1, i * n + j + 1))
        return self.mesh(m, verts, faces, smooth=True)

    # --- éléments d'architecture
    def curtain_wall(self, width, height, center_x, base_y, z, face="front", bay=4.0, floor=4.2, depth=0.35, frame="Frame", glass="Glass", spandrel="Concrete"):
        """Mur-rideau : vitrage + meneaux verticaux + allèges d'étage (façade avant/arrière ou côtés)."""
        if face in ("front", "back"):
            sgn = -1 if face == "front" else 1
            self.box(glass, (width, height, 0.1), (center_x, base_y + height / 2, z))
            nb = max(1, int(round(width / bay)))
            for i in range(nb + 1):
                x = center_x - width / 2 + i * width / nb
                self.box(frame, (0.22, height, depth), (x, base_y + height / 2, z + sgn * depth / 2))
            nf = max(1, int(round(height / floor)))
            for k in range(nf + 1):
                y = base_y + k * height / nf
                self.box(spandrel if 0 < k < nf else frame, (width + 0.1, 0.45 if 0 < k < nf else 0.3, depth + 0.05), (center_x, y, z + sgn * depth / 2))
        else:
            sgn = -1 if face == "left" else 1
            self.box(glass, (0.1, height, width), (center_x, base_y + height / 2, z))
            nb = max(1, int(round(width / bay)))
            for i in range(nb + 1):
                zz = z - width / 2 + i * width / nb
                self.box(frame, (depth, height, 0.22), (center_x + sgn * depth / 2, base_y + height / 2, zz))
            nf = max(1, int(round(height / floor)))
            for k in range(nf + 1):
                y = base_y + k * height / nf
                self.box(spandrel if 0 < k < nf else frame, (depth + 0.05, 0.45 if 0 < k < nf else 0.3, width + 0.1), (center_x + sgn * depth / 2, y, z))

    def ceiling_lights(self, w, d, y, z0=0.0, step=8.0):
        nx = int(w / step)
        for i in range(nx):
            x = -w / 2 + step / 2 + i * w / nx
            self.box("Light", (0.6, 0.08, d * 0.7), (x, y, z0))

    def roof_units(self, positions, y):
        for (x, z) in positions:
            self.block("Concrete", (4, 1.8, 3), (x, y, z), bevel=0.1)
            self.block("Frame", (4.2, 0.2, 3.2), (x, y + 1.8, z))
            self.cyl("Frame", 1.6, 0.4, (x, y + 2.0, z), verts=12)


# ------------------------------------------------------------------ bâtiments
def dealer():
    b = Build("CityDealer")
    w, d, h = 96, 56, 13
    fl = 0.4
    b.block("Granite", (w + 0.8, fl, d + 0.8), (0, 0, 0))
    # volume arrière opaque (béton anthracite) + mur du fond intérieur clair
    b.block("Concrete", (w, h, 0.6), (0, fl, d / 2 - 0.3))
    b.block("White", (w - 2, h - 1, 0.1), (0, fl, d / 2 - 0.7))
    for s in (-1, 1):
        # côtés : moitié avant vitrée, moitié arrière pleine
        b.block("Concrete", (0.6, h, d / 2), (s * (w / 2 - 0.3), fl, d / 4))
        b.curtain_wall(d / 2 - 0.6, h - 0.6, s * (w / 2 - 0.2), fl, -d / 4, face="right" if s > 0 else "left", bay=4.6, floor=h)
    # façade entièrement vitrée, grands meneaux noirs, portail d'entrée doré
    b.curtain_wall(w - 1.2, h - 0.6, 0, fl, -d / 2 + 0.2, bay=4.8, floor=h)
    b.block("Frame", (14, 0.6, 1.4), (0, fl + 10, -d / 2 - 0.4))
    for s in (-1, 1):
        b.block("Gold", (0.5, 10, 1.4), (s * 7, fl, -d / 2 - 0.4))
    # dalle de toiture débordante (casquette) avec bandeau doré
    b.block("Concrete", (w + 6, 1.2, d + 6), (0, fl + h, -1))
    b.box("Gold", (w + 6.2, 0.35, 0.3), (0, fl + h + 0.75, -d / 2 - 4.05))
    b.box("Frame", (w + 6.2, 0.5, 0.3), (0, fl + h + 0.2, -d / 2 - 4.05))
    # bandeau d'enseigne au-dessus de la façade (l'enseigne en Parts s'y accroche)
    b.block("Frame", (46, 5.2, 0.5), (0, fl + h + 1.2, -d / 2 + 0.9))
    b.box("Gold", (46.4, 0.25, 0.6), (0, fl + h + 6.45, -d / 2 + 0.9))
    # acrotère et équipements techniques
    for s in (-1, 1):
        b.block("Concrete", (w + 6, 1.0, 0.4), (0, fl + h + 1.2, s * (d / 2 + 2.8) - 1))
    b.roof_units([(-30, 10), (-18, 14), (24, 12)], fl + h + 1.2)
    # plafond intérieur et éclairage du showroom (visible à travers les vitres)
    b.box("White", (w - 2, 0.2, d - 2), (0, fl + h - 0.5, 0))
    b.ceiling_lights(w - 8, d - 12, fl + h - 0.65)
    # poteaux intérieurs
    for x in (-24, 24):
        b.cyl("Frame", 1.2, h - 0.6, (x, fl, 6), verts=16)
    # pylône d'enseigne (le panneau traduit reste en Parts)
    px, pz = w / 2 - 4, -d / 2 - 14
    b.block("Frame", (2.4, 12, 2.4), (px, 0, pz), bevel=0.1)
    b.block("Gold", (2.6, 0.3, 2.6), (px, 11.6, pz))
    b.block("Granite", (4, 0.6, 4), (px, 0, pz), bevel=0.1)
    return b


def hotel():
    b = Build("CityHotel")
    w, d = 56, 44
    floors, storey, lobbyH = 9, 4.2, 8
    h = lobbyH + floors * storey
    fl = 0.4
    b.block("Granite", (w + 0.8, fl, d + 0.8), (0, 0, 0))
    # lobby : double hauteur vitrée, cadre en pierre, portail doré
    b.block("Stone", (w, lobbyH, 0.6), (0, fl, d / 2 - 0.3))
    for s in (-1, 1):
        b.block("Stone", (0.6, lobbyH, d), (s * (w / 2 - 0.3), fl, 0))
        b.block("Stone", (3, lobbyH, 1.2), (s * (w / 2 - 1.5), fl, -d / 2 + 0.6))
    b.curtain_wall(w - 6, lobbyH - 1.2, 0, fl, -d / 2 + 0.4, bay=3.6, floor=lobbyH)
    b.block("Stone", (w, 0.8, 1.2), (0, fl + lobbyH - 0.8, -d / 2 + 0.6))
    b.block("Gold", (12, 0.3, 1.3), (0, fl + 6.6, -d / 2 + 0.6))
    b.box("White", (w - 2, 0.2, d - 2), (0, fl + lobbyH - 1, 0))
    b.ceiling_lights(w - 8, d - 14, fl + lobbyH - 1.15, step=7)
    # tour : noyau, mur-rideau sur la façade, pilastres en pierre, bandeaux d'étage
    tw, td = w - 8, d - 8
    ty = lobbyH + 0.4
    tz = 2
    th = floors * storey
    b.block("Concrete", (tw - 1, th, td - 1), (0, ty, tz))
    b.curtain_wall(tw - 4, th - 1, 0, ty + 0.5, tz - td / 2 - 0.1, bay=4.4, floor=storey)
    b.curtain_wall(tw - 4, th - 1, 0, ty + 0.5, tz + td / 2 + 0.1, face="back", bay=4.4, floor=storey)
    for s in (-1, 1):
        b.curtain_wall(td - 6, th - 1, s * (tw / 2 + 0.1), ty + 0.5, tz, face="right" if s > 0 else "left", bay=4.4, floor=storey)
        # pilastres d'angle en pierre claire
        for zz in (tz - td / 2 + 1, tz + td / 2 - 1):
            b.block("Stone", (2.2, th, 2.2), (s * (tw / 2 - 1), ty, zz))
    for xx in (-tw / 4, tw / 4):
        b.block("Stone", (1.2, th, 0.8), (xx, ty, tz - td / 2 - 0.2))
    # balcons : dalle en pierre, garde-corps vitré, main courante dorée
    for f in range(1, floors + 1):
        y = ty + f * storey - 0.3 - storey + 0.3
        b.block("Stone", (tw - 2, 0.3, 2.4), (0, y, tz - td / 2 - 1.2))
        b.box("Glass", (tw - 2, 1.1, 0.08), (0, y + 0.3 + 0.55, tz - td / 2 - 2.35))
        b.box("Gold", (tw - 2, 0.08, 0.14), (0, y + 1.45, tz - td / 2 - 2.35))
    # couronne : attique en retrait, corniche dorée, lanterne lumineuse
    b.block("Gold", (tw + 0.6, 1.2, td + 0.6), (0, h + 0.4, tz))
    b.block("Concrete", (tw - 6, 3.6, td - 6), (0, h + 1.6, tz))
    b.box("Light", (tw - 6.2, 0.3, td - 6.2), (0, h + 4.2, tz))
    b.block("Frame", (tw - 5, 0.4, td - 5), (0, h + 4.35, tz))
    # marquise du dépose-minute (sans collision dans le jeu : elle doit exister ici)
    b.block("Frame", (16, 0.6, 9), (0, 7, -d / 2 - 4.5))
    b.box("Light", (14, 0.06, 7), (0, 6.98, -d / 2 - 4.5))
    b.box("Gold", (16.4, 0.3, 0.3), (0, 7.75, -d / 2 - 9))
    for s in (-1, 1):
        b.cyl("Gold", 0.6, 7, (s * 7.5, 0, -d / 2 - 8.6), verts=16)
    return b


def bank():
    b = Build("CityBank")
    w, d, h = 60, 44, 18
    fl = 0.4
    b.block("Granite", (w + 0.8, fl, d + 0.8), (0, 0, 0))
    # murs en pierre de taille avec bossages (joints horizontaux), soubassement sombre
    b.block("Stone", (w, h, d), (0, fl, 0))
    b.block("Granite", (w + 0.4, 1.6, d + 0.4), (0, fl, 0))
    for k in range(1, int(h / 1.5)):
        y = fl + k * 1.5
        b.box("Concrete", (w + 0.06, 0.08, d + 0.06), (0, y, 0))
    # fenêtres hautes sur 2 niveaux (façade + côtés), encadrements et clés de voûte
    def window(x, z, face):
        for (y0, hh) in ((2.6, 5.0), (10.2, 5.0)):
            if face == "front":
                b.box("Glass", (3.0, hh, 0.12), (x, fl + y0 + hh / 2, z - 0.05))
                b.box("Stone", (3.8, 0.5, 0.5), (x, fl + y0 - 0.25, z - 0.25))
                b.box("Stone", (3.8, 0.6, 0.45), (x, fl + y0 + hh + 0.3, z - 0.22))
                b.box("Frame", (0.12, hh, 0.16), (x, fl + y0 + hh / 2, z - 0.1))
            else:
                s = 1 if face == "right" else -1
                b.box("Glass", (0.12, hh, 3.0), (x + s * 0.05, fl + y0 + hh / 2, z))
                b.box("Stone", (0.5, 0.5, 3.8), (x + s * 0.25, fl + y0 - 0.25, z))
                b.box("Stone", (0.45, 0.6, 3.8), (x + s * 0.22, fl + y0 + hh + 0.3, z))
    for x in (-24, -18, 18, 24):
        window(x, -d / 2, "front")
    for s in (-1, 1):
        for z in (-12, -4, 4, 12):
            window(s * w / 2, z, "right" if s > 0 else "left")
    # porte monumentale en bronze
    b.box("Gold", (8.4, 10.4, 0.3), (0, fl + 5.2, -d / 2 - 0.1))
    b.box("Frame", (7.2, 9.6, 0.35), (0, fl + 4.8, -d / 2 - 0.15))
    # corniche et attique
    b.box("Stone", (w + 1.6, 1.0, d + 1.6), (0, fl + h + 0.1, 0))
    b.block("Stone", (w - 2, 1.4, d - 2), (0, fl + h + 0.6, 0))
    # portique : emmarchement, 6 colonnes cannelées, entablement, fronton
    for k in range(4):
        b.block("Stone", (w - 6 - k * 0.6, 0.2, 8 - k * 0.7), (0, k * 0.2, -d / 2 - 4 + k * 0.35))
    for i in range(6):
        x = -w / 2 + 6 + i * (w - 12) / 5
        z = -d / 2 - 6
        b.block("Marble", (2.9, 0.6, 2.9), (x, 0.8, z))
        b.lathe("Marble", [(1.25, 0), (1.25, 0.25), (1.1, 0.45)], (x, 1.4, z), segs=20)
        # fût cannelé : 16 cannelures
        prof = []
        segs = 32
        verts, faces = [], []
        hh = h - 1.6 - 0.6 - 1.4 - 0.45
        for k2 in range(segs):
            a = 2 * math.pi * k2 / segs
            r = 1.05 if k2 % 2 == 0 else 0.97
            for (yy, rr) in ((0, r), (hh, r * 0.9)):
                verts.append((x + rr * math.cos(a), 1.85 + yy, z + rr * math.sin(a)))
        for k2 in range(segs):
            k3 = (k2 + 1) % segs
            faces.append((k2 * 2, k3 * 2, k3 * 2 + 1, k2 * 2 + 1))
        b.mesh("Marble", verts, faces, smooth=True)
        b.lathe("Marble", [(0.95, 0), (1.3, 0.5), (1.45, 0.75)], (x, 1.85 + hh, z), segs=20)
        b.block("Marble", (3.1, 0.6, 3.1), (x, 1.85 + hh + 0.75, z))
    ey = h - 0.8
    b.block("Stone", (w - 4, 2.2, 9), (0, ey, -d / 2 - 4.5))
    b.block("Gold", (w - 3.6, 0.35, 9.4), (0, ey + 2.2, -d / 2 - 4.5))
    # fronton triangulaire
    py = ey + 2.55
    pw, ph = (w - 4) / 2, 4.6
    zf, zb = -d / 2 - 9, -d / 2 - 0.2
    verts = [(-pw, py, zf), (pw, py, zf), (0, py + ph, zf), (-pw, py, zb), (pw, py, zb), (0, py + ph, zb)]
    faces = [(0, 2, 1), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)]
    b.mesh("Stone", verts, faces)
    b.box("Gold", (6, 1.6, 0.2), (0, py + 1.6, zf - 0.1), bevel=0.05)
    return b


def shop():
    b = Build("CityShop")
    w, h, d = 28, 9, 18
    fl = 0.4
    b.block("Granite", (w + 0.8, fl, d + 0.8), (0, 0, 0))
    b.block("Brick", (w, h, d), (0, fl, 1.5))
    # vitrine : grands vitrages encadrés de noir, porte centrale, soubassement
    b.curtain_wall(w - 3, 6.6, 0, fl + 0.6, -d / 2 + 0.2, bay=4.6, floor=6.6)
    b.block("Granite", (w - 3, 0.6, 0.4), (0, fl, -d / 2 + 0.3))
    for s in (-1, 1):
        b.block("Brick", (1.5, h, 1.0), (s * (w / 2 - 0.75), fl, -d / 2 + 0.5))
    b.block("Brick", (w, 1.8, 1.0), (0, fl + 7.2, -d / 2 + 0.5))
    # bandeau d'enseigne (l'enseigne traduite en Parts s'y pose) + corniche
    b.block("Frame", (w, 3.4, 0.6), (0, fl + h, -d / 2 + 0.4))
    b.box("Gold", (w + 0.2, 0.2, 0.7), (0, fl + h + 3.4, -d / 2 + 0.4))
    b.box("Stone", (w + 0.6, 0.5, d + 0.6), (0, fl + h + 0.25, 0))
    # appliques au-dessus de la vitrine
    for x in (-9, -3, 3, 9):
        b.box("Light", (0.4, 0.4, 0.5), (x, fl + 6.9, -d / 2 - 0.2))
    # intérieur : plafond lumineux, comptoir du fond
    b.box("White", (w - 2, 0.2, d - 2), (0, fl + 7.0, 0))
    b.ceiling_lights(w - 6, d - 8, fl + 6.85, step=6)
    b.block("Wood", (10, 3.4, 1.6), (4, fl, d / 2 - 4))
    b.roof_units([(6, 4)], fl + h + 0.5)
    return b


def tower(key, w, h):
    b = Build(key)
    pw = w + 6
    # socle : granit sombre, hall vitré, auvent
    b.block("Granite", (pw, 6, pw), (0, 0, 0))
    b.curtain_wall(w - 2, 5.4, 0, 0.3, -pw / 2 - 0.1, bay=3.4, floor=5.4)
    b.block("Frame", (w + 2, 0.5, 3), (0, 5.4, -pw / 2 - 1.4))
    b.box("Gold", (w + 2.2, 0.2, 0.2), (0, 5.85, -pw / 2 - 2.9))
    # fût : noyau + murs-rideaux sur 4 faces, étage tous les 4 studs
    sh = h - 6.4
    b.block("Concrete", (w - 3, sh, w - 3), (0, 6, 0))
    b.curtain_wall(w - 1.6, sh, 0, 6, -w / 2, bay=3.2, floor=4.0, spandrel="Frame")
    b.curtain_wall(w - 1.6, sh, 0, 6, w / 2, face="back", bay=3.2, floor=4.0, spandrel="Frame")
    b.curtain_wall(w - 1.6, sh, w / 2, 6, 0, face="right", bay=3.2, floor=4.0, spandrel="Frame")
    b.curtain_wall(w - 1.6, sh, -w / 2, 6, 0, face="left", bay=3.2, floor=4.0, spandrel="Frame")
    # ailettes d'angle et bandeaux tous les 12 studs
    for sx in (-1, 1):
        for sz in (-1, 1):
            b.block("Frame", (1.6, h - 6, 1.6), (sx * w / 2, 6, sz * w / 2))
    y = 18
    while y < h - 4:
        b.box("Concrete", (w + 0.5, 0.6, w + 0.5), (0, y, 0))
        y += 12
    # couronne : bandeau doré, attique technique, antenne avec feu
    b.block("Gold", (w + 1, 2, w + 1), (0, h, 0))
    b.block("Concrete", (w - 6, 3, w - 6), (0, h + 2, 0))
    b.block("Frame", (w - 5, 0.3, w - 5), (0, h + 5, 0))
    b.cyl("Frame", 0.6, 14, (0, h + 2, 0), verts=10)
    b.cyl("Light", 0.9, 0.8, (0, h + 16, 0), verts=10)
    return b


def ball():
    b = Build("CityBall")
    # socle en granit poli, bague dorée, plaque
    b.cyl("Granite", 18, 4, (0, 0.9, 0), verts=48, bevel=0.15)
    b.cyl("Gold", 18.6, 0.5, (0, 4.9, 0), verts=48)
    b.cyl("Granite", 16, 0.5, (0, 5.4 - 0.1, 0), verts=48)
    # ballon : icosaèdre tronqué (12 pentagones noirs, 20 hexagones blancs) arrondi
    d = 22
    cy = 5.4 + d / 2
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=0, radius=1.0)
    res = bmesh.ops.bevel(bm, geom=list(bm.verts), offset=33.333, offset_type='PERCENT', affect='VERTICES', segments=1)
    for f in bm.faces:
        f.material_index = 1 if len(f.verts) == 5 else 0
    # coutures : chaque panneau légèrement rentré
    bmesh.ops.inset_individual(bm, faces=list(bm.faces), thickness=0.03, depth=-0.015)
    me = bpy.data.meshes.new("ball")
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new("ball", me)
    bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    sub = o.modifiers.new("s", "SUBSURF"); sub.levels = 2
    cast = o.modifiers.new("c", "CAST"); cast.factor = 1.0
    bpy.ops.object.modifier_apply(modifier="s"); bpy.ops.object.modifier_apply(modifier="c")
    # rayon exact de 1 (le CAST garde le rayon moyen) : le ballon repose bien sur son socle
    rmax = max(v.co.length for v in o.data.vertices)
    for v in o.data.vertices:
        v.co = v.co / rmax
    o.scale = (d / 2,) * 3
    o.location = Build.g(0, cy, 0)
    bpy.ops.object.transform_apply(scale=True, location=True)
    for p in o.data.polygons:
        p.use_smooth = True
    # séparer noir / blanc (un objet par matière)
    o.data.materials.append(MATS["White"]()); o.data.materials.append(MATS["Black"]())
    bpy.ops.object.select_all(action='DESELECT'); o.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='DESELECT')
    o.active_material_index = 1; bpy.ops.object.material_slot_select(); bpy.ops.mesh.separate(type='SELECTED')
    bpy.ops.object.mode_set(mode='OBJECT')
    black = [x for x in bpy.context.selected_objects if x != o][0]
    for obj, keep in ((o, "White"), (black, "Black")):
        obj.data.materials.clear()
        b.objs.setdefault(keep, []).append(obj)
        obj.data.materials.append(MATS[keep]())
    return b


BUILDERS = [dealer, hotel, bank, shop, lambda: tower("CityTowerTall", 32, 100), lambda: tower("CityTowerMid", 29, 66), ball]


def finalize(b, offset=(0, 0, 0)):
    """Joint les objets par matière, ajoute les repères. Renvoie les objets finaux."""
    final = []
    for m, lst in b.objs.items():
        bpy.ops.object.select_all(action='DESELECT')
        for o in lst:
            o.select_set(True)
        bpy.context.view_layer.objects.active = lst[0]
        if len(lst) > 1:
            bpy.ops.object.join()
        o = bpy.context.object
        o.name = m + "@" + b.key
        o.data.name = o.name
        final.append(o)
    for name, pos in (("MarkO", (0, 0, 0)), ("MarkF", (0, 0, -10)), ("MarkR", (10, 0, 0))):
        bpy.ops.mesh.primitive_cube_add(size=0.2, location=Build.g(*pos))
        mk = bpy.context.object
        mk.name = name + "@" + b.key
        mk.data.materials.append(mat("Mark", (1, 0, 1)))
        final.append(mk)
    for o in final:
        o.location = Vector(o.location) + Vector(offset)
    return final


def tris(objs):
    return sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs if o.type == 'MESH')


def export(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    allobjs, report = [], {}
    x = 0
    for fn in BUILDERS:
        b = fn()
        objs = finalize(b, (x, 0, 0))
        report[b.key] = (tris(objs), max(tris([o]) for o in objs))
        allobjs += objs
        x += 150
    bpy.ops.object.select_all(action='DESELECT')
    for o in allobjs:
        o.select_set(True)
    bpy.ops.export_scene.fbx(filepath=path, use_selection=True, global_scale=1.0, apply_unit_scale=True,
                             axis_forward='-Z', axis_up='Y', object_types={'MESH'}, mesh_smooth_type='FACE')
    print("export", path)
    for k, (t, big) in report.items():
        print("  %-14s %6d triangles (plus gros maillage %d)" % (k, t, big))


if __name__ == "__main__":
    export(os.path.join(OUT, "centre_ville.fbx"))
