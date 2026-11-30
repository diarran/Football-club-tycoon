# Rendus d'aperçu du centre-ville (Cycles) avec le plan réel du jeu (src/shared/City.lua,
# src/server/World/CityBuildings.lua) et les voitures Blender :
#   python3 tools/blender/apercu_centre_ville.py -- dossier [samples] [vues]
import bpy, math, sys, os, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "/tmp/apercus"
SAMPLES = int(argv[1]) if len(argv) > 1 else 64
VIEWS = argv[2].split(",") if len(argv) > 2 else None
sys.argv = [sys.argv[0], "--", "/tmp/cv_tmp"]
import centre_ville as CV
import voitures as V
from mathutils import Vector, Matrix

os.makedirs(OUT, exist_ok=True)
random.seed(7)

g = CV.Build.g


ASSETS = {}


def load_assets(paths):
    """Importe les FBX exportés (vérifie aussi les fichiers livrés) et range les pièces par clé."""
    hidden = bpy.data.collections.new("Assets")
    bpy.context.scene.collection.children.link(hidden)
    for path in paths:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=path)
        for o in [o for o in bpy.data.objects if o not in before]:
            piece, _, key = o.name.partition("@")
            key = key.split(".")[0]
            ASSETS.setdefault(key, {})[piece] = o
            for c in o.users_collection:
                c.objects.unlink(o)
            hidden.objects.link(o)
    # vitres plus transparentes pour les aperçus (dans Roblox : verre à 25 %)
    for m in bpy.data.materials:
        if m.name.startswith("Glass") and m.use_nodes:
            bsdf = m.node_tree.nodes.get("Principled BSDF")
            if bsdf:
                bsdf.inputs["Metallic"].default_value = 0.0
                bsdf.inputs["Roughness"].default_value = 0.03
                bsdf.inputs["Transmission Weight"].default_value = 0.7
    hidden.hide_render = True
    hidden.hide_viewport = True
    # repère source de chaque modèle (comme MeshKit.Frame)
    for key, parts in ASSETS.items():
        O = parts["MarkO"].matrix_world.translation
        F = parts["MarkF"].matrix_world.translation - O
        R = parts["MarkR"].matrix_world.translation - O
        up = R.normalized().cross(F.normalized()) * F.length
        M = Matrix((
            (R.x, F.x, up.x, O.x),
            (R.y, F.y, up.y, O.y),
            (R.z, F.z, up.z, O.z),
            (0, 0, 0, 1),
        )) @ Matrix.Scale(0.1, 4)
        M[3][3] = 1
        parts["__frame"] = M


def instance(key, x, z, rot_deg, stretch=(1, 1, 1), body_rgb=None):
    """Copie liée du modèle `key` posée en (x, z) du jeu, tournée de rot_deg (façade -Z du jeu = +Y)."""
    parts = ASSETS[key]
    src = parts["__frame"]
    target = Matrix.Translation(Vector(g(x, 0, z))) @ Matrix.Rotation(math.radians(rot_deg), 4, 'Z') @ Matrix.Diagonal((*stretch, 1))
    T = target @ src.inverted()
    body = None
    if body_rgb:
        body = V.mat("Paint_%02x%02x%02x" % tuple(int(c * 255) for c in body_rgb), body_rgb, 0.6, 0.22, coat=1.0)
    for piece, o in parts.items():
        if piece.startswith("__") or piece.startswith("Mark"):
            continue
        c = o.copy()
        c.matrix_world = T @ o.matrix_world
        bpy.context.scene.collection.objects.link(c)
        if body is not None and piece == "Body":
            c.material_slots[0].link = 'OBJECT'
            c.material_slots[0].material = body


def place(builder_key, x, z, rot_deg, stretch=(1, 1, 1)):
    instance(builder_key, x, z, rot_deg, stretch)


def local_to_world(x0, z0, rot_deg, lx, ly, lz):
    a = math.radians(rot_deg)
    # rotation du jeu autour de Y (même sens que CFrame.Angles(0, a, 0))
    wx = x0 + lx * math.cos(a) + lz * math.sin(a)
    wz = z0 - lx * math.sin(a) + lz * math.cos(a)
    return wx, ly, wz


def car(shape, rgb, x, z, heading_deg, tag=""):
    """Voiture au sol en (x, z) du jeu ; heading = rotation du jeu (avant -Z à 0°)."""
    instance("Car_" + shape, x, z, heading_deg, body_rgb=rgb)


def flat(name, m, size_x, size_z, x, z, y=0.0, rot=0.0):
    bpy.ops.mesh.primitive_plane_add(size=1, location=g(x, y, z), rotation=(0, 0, math.radians(rot)))
    o = bpy.context.object
    o.scale = (size_x, size_z, 1)
    o.name = name
    o.data.materials.append(m)
    return o


def text(body, x, y, z, rot_deg, size, m, depth=0.15):
    bpy.ops.object.text_add(location=g(x, y, z))
    t = bpy.context.object
    t.data.body = body
    t.data.align_x = 'CENTER'
    t.data.align_y = 'CENTER'
    t.data.size = size
    t.data.extrude = depth
    t.rotation_euler = (math.radians(90), 0, math.radians(rot_deg + 180))
    t.data.materials.append(m)
    return t


def world_setup(sun_elev=32, sun_rot=135, strength=1.0):
    scn = bpy.context.scene
    world = bpy.data.worlds.new("W"); scn.world = world; world.use_nodes = True
    nt = world.node_tree
    sky = nt.nodes.new("ShaderNodeTexSky")
    try:
        sky.sky_type = 'NISHITA'
        sky.sun_elevation = math.radians(sun_elev); sky.sun_rotation = math.radians(sun_rot)
    except Exception:
        pass
    nt.links.new(sky.outputs[0], nt.nodes["Background"].inputs[0])
    nt.nodes["Background"].inputs[1].default_value = 0.09 * strength
    bpy.ops.object.light_add(type='SUN', rotation=(math.radians(90 - sun_elev), 0, math.radians(sun_rot)))
    s = bpy.context.object; s.data.energy = 4.5 * strength; s.data.angle = math.radians(1.2); s.data.color = (1, 0.95, 0.88)
    scn.render.engine = 'CYCLES'; scn.cycles.samples = SAMPLES; scn.cycles.device = 'CPU'
    scn.cycles.use_denoising = True
    scn.cycles.max_bounces = 6
    scn.view_settings.view_transform = 'AgX'
    try:
        scn.view_settings.look = 'AgX - Punchy'
    except Exception:
        pass


def ground():
    asphalt = V.mat("Asphalt", (0.045, 0.045, 0.05), 0, 0.85)
    side = V.mat("Sidewalk", (0.42, 0.41, 0.4), 0, 0.8)
    plaza = V.mat("Plaza", (0.16, 0.16, 0.165), 0, 0.85)
    line = V.mat("RoadLine", (0.9, 0.9, 0.86), 0, 0.6)
    gold = CV.MATS["Gold"]()
    grass = V.mat("Grass", (0.08, 0.2, 0.05), 0, 0.9)
    flat("Plaza", plaza, 700, 640, 0, 0, -0.02)
    flat("Land", V.mat("Land", (0.07, 0.12, 0.05), 0, 0.95), 5000, 5000, 0, 0, -0.05)
    B, S = 40, 10
    # boulevards est-ouest et nord-sud, trottoirs
    flat("BoulevardEW", asphalt, 650, B, 0, 0, 0.0)
    flat("BoulevardNS", asphalt, B, 600, 0, 0, 0.001)
    for s in (-1, 1):
        flat("Walk", side, 650, S, 0, s * (B / 2 + S / 2), 0.15)
        flat("Walk", side, S, 600, s * (B / 2 + S / 2), 0, 0.151)
    for cx in (-180, 180):
        flat("Cross", asphalt, 22, 600, cx, 0, 0.002)
        # passages piétons sur le boulevard, de part et d'autre du carrefour
        for s in (-1, 1):
            for k in range(9):
                flat("Zebra", line, 1.2, 3.2, cx + s * 14, -16 + k * 4, 0.02)
    # marquages : axe central (terre-plein) et pointillés
    flat("Median", side, 650, 4, 0, 0, 0.12)
    for s in (-1, 1):
        x = -320
        while x < 320:
            if abs(x) > 50 and abs(abs(x) - 180) > 14:
                flat("Dash", line, 6, 0.4, x, s * 11, 0.01)
            x += 12
    # rond-point : anneau d'asphalte, îlot en gazon et bordure
    bpy.ops.mesh.primitive_cylinder_add(radius=44 + 4, depth=0.02, vertices=96, location=g(0, 0.005, 0))
    bpy.context.object.data.materials.append(asphalt)
    bpy.ops.mesh.primitive_cylinder_add(radius=24 + 0.8, depth=0.6, vertices=96, location=g(0, 0.3, 0))
    bpy.context.object.data.materials.append(side)
    bpy.ops.mesh.primitive_cylinder_add(radius=24, depth=0.9, vertices=96, location=g(0, 0.45, 0))
    bpy.context.object.data.materials.append(grass)
    return line, gold


def trees():
    trunk = V.mat("Trunk", (0.18, 0.12, 0.08), 0, 0.8)
    leaf = V.mat("Leaf", (0.06, 0.16, 0.04), 0, 0.7)
    pts = [(-160, -42), (-300, 45), (-205, 45), (60, -110), (160, -110), (60, 120), (170, 120), (300, -45), (300, 45), (200, -45), (210, 45)]
    for x in range(-300, 320, 26):
        if abs(x) > 60 and abs(abs(x) - 180) > 20:
            pts += [(x, 27), (x, -27)]
    for (x, z) in pts:
        bpy.ops.mesh.primitive_cylinder_add(radius=0.5, depth=6, vertices=8, location=g(x, 3, z))
        bpy.context.object.data.materials.append(trunk)
        for k in range(3):
            r = 3.6 - k * 0.6
            bpy.ops.mesh.primitive_ico_sphere_add(radius=r, subdivisions=2, location=g(x + random.uniform(-0.8, 0.8), 7 + k * 1.8, z + random.uniform(-0.8, 0.8)))
            bpy.context.object.data.materials.append(leaf)
            for p in bpy.context.object.data.polygons:
                p.use_smooth = True


def lamps():
    metal = CV.MATS["Frame"]()
    light = CV.MATS["Light"]()
    for x in range(-300, 320, 40):
        if abs(x) < 60:
            continue
        for s in (-1, 1):
            z = s * (20 + 1.5)
            bpy.ops.mesh.primitive_cylinder_add(radius=0.25, depth=12, vertices=8, location=g(x, 6, z))
            bpy.context.object.data.materials.append(metal)
            bpy.ops.mesh.primitive_cube_add(size=1, location=g(x, 12, z - s * 1.6))
            o = bpy.context.object; o.scale = (0.8, 3.6, 0.3); o.data.materials.append(metal)
            bpy.ops.mesh.primitive_cube_add(size=1, location=g(x, 11.82, z - s * 2.2))
            o = bpy.context.object; o.scale = (0.5, 1.6, 0.05); o.data.materials.append(light)


SHOPS = [(-125, 52), (-80, 52), (-115, -52), (85, 52), (130, 52), (105, -52)]
AWNINGS = [(0.12, 0.35, 0.2), (0.6, 0.12, 0.13), (0.77, 0.47, 0.12), (0.12, 0.2, 0.47), (0.16, 0.16, 0.17), (0.24, 0.59, 0.55)]
SHOP_NAMES = ["CAFÉ DU STADE", "LE GRILL", "PIZZA DERBY", "BRASSERIE", "BURGER FC", "JUS & SPORT"]
TOWERS = [(250, -95, 112, 34), (255, 105, 92, 32), (110, -175, 74, 30), (115, 190, 84, 30), (-95, 195, 62, 28), (-105, -195, 66, 28), (255, -225, 58, 30)]
ADS = ["DERBY CE SOIR", "CRAMPONS PRO", "FOOT TV", "BOISSON ÉNERGIE", "FC COINS", "ACADÉMIE"]
CAR_COLORS = [(0.85, 0.85, 0.86), (0.03, 0.03, 0.035), (0.05, 0.12, 0.45), (0.35, 0.36, 0.38), (0.7, 0.02, 0.02), (0.75, 0.52, 0.08), (0.1, 0.3, 0.15)]
SHAPES = ["hatch", "sedan", "coupe", "suv", "sport", "super"]


def scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    load_assets([os.environ.get("CARS_FBX", "assets/models/voitures.fbx"), os.environ.get("CITY_FBX", "assets/models/centre_ville.fbx")])
    world_setup()
    line, gold = ground()
    sign_back = CV.MATS["Frame"]()
    gold_text = V.mat("GoldText", (0.9, 0.68, 0.25), 1.0, 0.25, emit=0.0)
    white_text = V.mat("WhiteText", (0.95, 0.95, 0.92), 0, 0.4, emit=1.5)
    # concessionnaire (façade vers le boulevard : z < 0 → 180°)
    place("CityDealer", -250, -78, 180)
    w, d, h = 96, 56, 13
    t = local_to_world(-250, -78, 180, 0, h + 3.2 + 0.4, -d / 2 + 0.2)
    text("CONCESSIONNAIRE FC MOTORS", t[0], t[1], t[2], 180, 3.0, gold_text)
    turn = V.mat("Turntable", (0.04, 0.04, 0.045), 0.3, 0.3)
    for i in range(6):
        if i < 3:
            lx = -w / 2 + 16 + i * ((w - 32) / 2)
            p = local_to_world(-250, -78, 180, lx, 0.5, 4)
            bpy.ops.mesh.primitive_cylinder_add(radius=7.5, depth=0.4, vertices=48, location=g(p[0], 0.6, p[2]))
            bpy.context.object.data.materials.append(turn)
            car(SHAPES[i], CAR_COLORS[i], p[0], p[2], 180 + 30 + (i + 1) * 25, "_d%d" % i)
        else:
            lx = -w / 2 + 18 + (i - 3) * ((w - 36) / 2)
            p = local_to_world(-250, -78, 180, lx, 0, -d / 2 - 8)
            car(SHAPES[i], CAR_COLORS[i], p[0], p[2], 180 + 90, "_d%d" % i)
    # hôtel et banque
    place("CityHotel", -250, -200, 180)
    t = local_to_world(-250, -200, 180, 0, 45.8 + 4, 2 - 18 + 0.5)
    text("HÔTEL DU CLUB", t[0], t[1], t[2], 180, 3.6, gold_text)
    place("CityBank", -250, 82, 0)
    t = local_to_world(-250, 82, 0, 0, 18 + 0.3, -22 - 9.25)
    text("BANQUE DU FOOTBALL", t[0], t[1], t[2], 0, 1.3, gold_text, depth=0.05)
    # cafés : bâtiment Blender + stores colorés et terrasses (en Parts dans le jeu)
    fabric = {}
    for i, (x, z) in enumerate(SHOPS):
        rot = 180 if z < 0 else 0
        place("CityShop", x, z, rot)
        m = fabric.setdefault(i, V.mat("Awning%d" % i, AWNINGS[i], 0, 0.8))
        for k in (-1, 0, 1):
            p = local_to_world(x, z, rot, k * 28 / 3, 7.4, -9 - 2)
            bpy.ops.mesh.primitive_cube_add(size=1, location=g(*p), rotation=(math.radians(12) if rot == 0 else -math.radians(12), 0, math.radians(rot)))
            o = bpy.context.object; o.scale = (28 / 3, 4, 0.25)
            o.data.materials.append(m if k != 0 else CV.MATS["White"]())
        t = local_to_world(x, z, rot, 0, 9 + 1.8 + 0.4, -9 + 0.3)
        text(SHOP_NAMES[i], t[0], t[1], t[2], rot, 1.6, white_text, depth=0.08)
    # tours (deux modèles étirés comme dans le jeu) + panneaux publicitaires
    for i, (x, z, hh, ww) in enumerate(TOWERS):
        rot = 180 if z < 0 else 0
        tall = hh >= 80
        rw, rh = (32, 100) if tall else (29, 66)
        place("CityTowerTall" if tall else "CityTowerMid", x, z, rot, (ww / rw, ww / rw, hh / rh))
        p = local_to_world(x, z, rot, 0, hh * 0.62, -ww / 2 - 0.6)
        bpy.ops.mesh.primitive_cube_add(size=1, location=g(*p), rotation=(0, 0, math.radians(rot)))
        o = bpy.context.object; o.scale = (ww - 6, 0.6, 16); o.data.materials.append(V.mat("AdBoard", (0.03, 0.05, 0.12), 0, 0.4))
        p2 = local_to_world(x, z, rot, 0, hh * 0.62, -ww / 2 - 1.0)
        text(ADS[i % len(ADS)], p2[0], p2[1], p2[2], rot, min(4.5, (ww - 8) / 6), white_text, depth=0.05)
    # ballon géant
    place("CityBall", 0, 0, 0)
    trees(); lamps()
    # circulation : voitures sur les voies (est sur +z, ouest sur -z)
    k = 0
    for x in (-290, -230, -140, -90, 70, 120, 230, 290):
        car(SHAPES[k % 6], CAR_COLORS[(k * 3) % 7], x, 15.5 if k % 2 == 0 else 6.5, -90, "_e%d" % k); k += 1
        car(SHAPES[k % 6], CAR_COLORS[(k * 3) % 7], x + 20, -15.5 if k % 2 == 0 else -6.5, 90, "_w%d" % k); k += 1
    # autour du rond-point
    for a in (20, 140, 260):
        r = 36
        x, z = r * math.cos(math.radians(a)), r * math.sin(math.radians(a))
        car(SHAPES[k % 6], CAR_COLORS[(k * 3) % 7], x, z, -a, "_r%d" % k); k += 1


def camera(loc, target, lens):
    bpy.ops.object.camera_add(location=g(*loc)); cam = bpy.context.object
    bpy.context.scene.camera = cam; cam.data.lens = lens; cam.data.clip_end = 3000
    bpy.ops.object.empty_add(location=g(*target)); t = bpy.context.object
    c = cam.constraints.new('TRACK_TO'); c.target = t; c.track_axis = 'TRACK_NEGATIVE_Z'; c.up_axis = 'UP_Y'


VIEWS_DEF = {
    "ville-1-vue-ensemble": ((-20, 95, 210), (-90, 10, -20), 28),
    "ville-2-rond-point-ballon": ((70, 9, 70), (0, 12, 0), 32),
    "ville-3-concessionnaire": ((-215, 7, -2), (-255, 8, -55), 30),
    "ville-4-banque-cafes": ((-268, 9, 14), (-240, 11, 60), 26),
    "ville-5-hotel": ((-205, 12, -112), (-250, 26, -190), 26),
    "ville-6-tours": ((150, 14, 22), (250, 55, -95), 26),
}


if __name__ == "__main__":
    scene()
    scn = bpy.context.scene
    scn.render.resolution_x, scn.render.resolution_y = (int(os.environ.get("RES_X", 1600)), int(os.environ.get("RES_Y", 900)))
    for name, (loc, tgt, lens) in VIEWS_DEF.items():
        if VIEWS and name not in VIEWS and not any(name.startswith(v) for v in VIEWS):
            continue
        camera(loc, tgt, lens)
        scn.render.filepath = os.path.join(OUT, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("rendu", scn.render.filepath, flush=True)
