# Rendus d'aperçu des voitures (Cycles) : python3 tools/blender/apercu_voitures.py -- dossier [samples]
import bpy, math, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "/tmp/apercus"
SAMPLES = int(argv[1]) if len(argv) > 1 else 96
sys.argv = [sys.argv[0], "--", "/tmp/voitures_tmp"]
import voitures as V

os.makedirs(OUT, exist_ok=True)


def scene_base(sun_elev=38, sun_rot=150, strength=1.0):
    scn = bpy.context.scene
    world = bpy.data.worlds.new("W"); scn.world = world; world.use_nodes = True
    nt = world.node_tree
    sky = nt.nodes.new("ShaderNodeTexSky")
    try:
        sky.sky_type = 'NISHITA'
    except Exception:
        pass
    try:
        sky.sun_elevation = math.radians(sun_elev); sky.sun_rotation = math.radians(sun_rot)
    except Exception:
        pass
    nt.links.new(sky.outputs[0], nt.nodes["Background"].inputs[0])
    nt.nodes["Background"].inputs[1].default_value = 0.09 * strength
    bpy.ops.object.light_add(type='SUN', rotation=(math.radians(90 - sun_elev), 0, math.radians(sun_rot)))
    sun = bpy.context.object; sun.data.energy = 4.5 * strength; sun.data.angle = math.radians(1.5)
    sun.data.color = (1.0, 0.95, 0.88)
    scn.render.engine = 'CYCLES'; scn.cycles.samples = SAMPLES; scn.cycles.device = 'CPU'
    scn.cycles.use_denoising = True
    try:
        scn.view_settings.view_transform = 'AgX'
        scn.view_settings.look = 'AgX - Punchy'
        scn.view_settings.exposure = 0.0
    except Exception:
        pass
    return scn


def asphalt(size=200):
    m = bpy.data.materials.new("Asphalt"); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]
    noise = nt.nodes.new("ShaderNodeTexNoise"); noise.inputs["Scale"].default_value = 180; noise.inputs["Detail"].default_value = 8
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.03, 0.03, 0.032, 1); ramp.color_ramp.elements[1].color = (0.11, 0.11, 0.115, 1)
    nt.links.new(noise.outputs[0], ramp.inputs[0]); nt.links.new(ramp.outputs[0], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.82
    bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.15
    nt.links.new(noise.outputs[0], bump.inputs["Height"]); nt.links.new(bump.outputs[0], b.inputs["Normal"])
    bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, 0))
    bpy.context.object.data.materials.append(m)
    return m


def paint_line(x, y, sx, sy, rgb=(0.85, 0.85, 0.8)):
    m = bpy.data.materials.get("Line") or V.mat("Line", rgb, 0, 0.6)
    bpy.ops.mesh.primitive_plane_add(size=1, location=(x, y, 0.01))
    o = bpy.context.object; o.scale = (sx, sy, 1); o.data.materials.append(m)


def camera(loc, target, lens=40):
    bpy.ops.object.camera_add(location=loc); cam = bpy.context.object
    bpy.context.scene.camera = cam; cam.data.lens = lens
    bpy.ops.object.empty_add(location=target); t = bpy.context.object
    c = cam.constraints.new('TRACK_TO'); c.target = t; c.track_axis = 'TRACK_NEGATIVE_Z'; c.up_axis = 'UP_Y'
    return cam


def render(name, w=1600, h=900):
    scn = bpy.context.scene
    scn.render.resolution_x, scn.render.resolution_y = w, h
    scn.render.filepath = os.path.join(OUT, name)
    bpy.ops.render.render(write_still=True)
    print("rendu", scn.render.filepath)


def building_backdrop():
    # fond : façades vitrées sombres et dorées (ambiance centre-ville)
    glass = V.mat("FacadeGlass", (0.05, 0.07, 0.09), 0.9, 0.05)
    gold = V.mat("FacadeGold", (0.8, 0.6, 0.2), 1.0, 0.3)
    stone = V.mat("FacadeStone", (0.12, 0.12, 0.13), 0.0, 0.6)
    for i, (x, h) in enumerate(((-40, 40), (-12, 60), (18, 34), (44, 52))):
        bpy.ops.mesh.primitive_cube_add(size=1, location=(x, 38, h / 2)); o = bpy.context.object
        o.scale = (24, 14, h); o.data.materials.append(glass if i % 2 == 0 else stone)
        for k in range(int(h / 4)):
            bpy.ops.mesh.primitive_cube_add(size=1, location=(x, 30.9, 2 + k * 4)); b = bpy.context.object
            b.scale = (24.2, 0.3, 0.25); b.data.materials.append(gold if i % 2 == 0 else glass)
    # trottoir
    curb = V.mat("Curb", (0.35, 0.35, 0.36), 0, 0.7)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 22, 0.25)); o = bpy.context.object
    o.scale = (200, 10, 0.5); o.data.materials.append(curb)


def lineup():
    V.reset(); scene_base()
    asphalt(); building_backdrop()
    colors = {
        "hatch": (0.85, 0.85, 0.86), "sedan": (0.03, 0.03, 0.035), "coupe": (0.05, 0.12, 0.45),
        "suv": (0.35, 0.36, 0.38), "sport": (0.7, 0.02, 0.02), "super": (0.75, 0.52, 0.08),
    }
    x = -33
    for sh in ("hatch", "sedan", "coupe", "suv", "sport", "super"):
        w = V.SHAPES[sh]["W"]
        V.build_car(sh, body_rgb=colors[sh], location=(0, x, 0), rot_z=math.radians(-62), tag="_" + sh)
        paint_line(0, x - 5.5, 14, 0.25)
        x += 11.5
    paint_line(0, x - 5.5, 14, 0.25)
    camera((34, -24, 13), (0, -2, 1.8), lens=32)
    render("voiture-1-gamme.png")


def hero(shape="super", rgb=(0.03, 0.03, 0.035), name="voiture-2-supercar.png", cam=(13, -9.5, 3.6), rims=(0.83, 0.62, 0.2)):
    V.reset(); scene_base(sun_elev=22, sun_rot=210, strength=0.9)
    asphalt(); building_backdrop()
    V.build_car(shape, body_rgb=rgb, rims_rgb=rims, location=(0, 0, 0), rot_z=0, tag="_h")
    paint_line(0, -6, 30, 0.3); paint_line(0, 6, 30, 0.3)
    camera(cam, (0, 0, 1.6), lens=45)
    render(name)


def side():
    V.reset(); scene_base()
    asphalt()
    x = -33
    for sh in ("hatch", "sedan", "coupe", "suv", "sport", "super"):
        V.build_car(sh, body_rgb=(0.6, 0.6, 0.62), location=(x, 0, 0), tag="_" + sh)
        x += 13
    bpy.ops.object.camera_add(location=(0, -80, 3)); cam = bpy.context.object; cam.rotation_euler = (math.radians(90), 0, 0)
    cam.data.type = 'ORTHO'; cam.data.ortho_scale = 82; bpy.context.scene.camera = cam
    render("voiture-profils.png", 2000, 400)


if __name__ == "__main__":
    if os.environ.get("ONLY") == "side":
        side(); sys.exit(0)
    which = os.environ.get("ONLY", "all")
    if which in ("all", "lineup"):
        lineup()
    if which in ("all", "hero"):
        hero()
        hero("sedan", (0.55, 0.56, 0.58), "voiture-3-berline.png", cam=(-12, -10, 4.2), rims=None)
