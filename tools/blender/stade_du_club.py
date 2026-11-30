# Stade du club (Tribunes niveau 5) : 4 tribunes couvertes autour du terrain, loges VIP,
# sièges individuels, façades à ailettes, toits en porte-à-faux sur fermes métalliques.
# Lancer : python3 tools/blender/stade_du_club.py -- assets/models [--render dossier_apercus]
# Mêmes dimensions que Stands.lua niveau 5 (terrain 100 × 64, bande 7, rang 2,5 × 1,5 studs).
# Les angles restent libres pour les pylônes d'éclairage et les écrans du terrain (Pitch.lua).
# Un groupe d'objets par tribune (Nord, Sud, Est, Ouest) : chaque MeshPart reste petite.
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, mathutils
import fc_kit as K

out = K.out_dir("/tmp/stade")
render_dir = sys.argv[sys.argv.index("--render") + 1] if "--render" in sys.argv else None
K.reset()
k = K.Kit("Stade")
PL, PW, RUNOFF = 100.0, 64.0, 7.0
D, H = 2.5, 1.5

def stand(g, length, rows, segments, vip):
    depth, top = rows * D, rows * H
    x0, x1 = -length / 2, length / 2
    aisle = 2.0
    seg = (length - aisle * (segments - 1)) / segments
    # Gradins en béton : profil en escalier extrudé sur la longueur (seul objet solide dans le jeu)
    pts = [(0, 0), (0, H)]
    for r in range(rows):
        pts += [((r + 1) * D, (r + 1) * H)]
        if r < rows - 1:
            pts += [((r + 1) * D, (r + 2) * H)]
    pts += [(depth, 0)]
    k.profile(pts, x0, x1, "Beton", group=g)
    # Sièges : assise continue par bloc + dossiers individuels, un rang sur trois en 2e couleur
    for r in range(rows):
        z = (r + 1) * H
        y = r * D
        mat = "Siege2" if r % 3 == 2 else "Siege"
        for s in range(segments):
            a = x0 + s * (seg + aisle)
            k.fastbox((seg - 0.2, 0.85, 0.14), (a + seg / 2, y + 1.0, z + 0.5), mat, g)
            k.fastbox((seg - 0.2, 0.25, 0.4), (a + seg / 2, y + 1.0, z + 0.22), "Noir", g)  # pied d'assise
            n = int((seg - 0.2) / 1.05)
            for i in range(n):
                cx = a + 0.1 + (i + 0.5) * (seg - 0.2) / n
                k.fastbox((0.82, 0.14, 0.8), (cx, y + 1.5, z + 0.95), mat, g)
        # marches intermédiaires dans les escaliers + main courante
        for s in range(1, segments):
            ax = x0 + s * (seg + aisle) - aisle / 2
            k.fastbox((aisle - 0.2, D / 2, H / 2), (ax, y + D * 0.25, z + H / 4), "Beton", g)
            k.fastbox((0.08, D, 0.08), (ax, y + D / 2, z + 1.9), "Metal", g)
            k.fastbox((0.08, 0.08, 1.0), (ax, y + 0.2, z + 1.4), "Metal", g)
    # Vomitoires (entrées des tribunes)
    for s in range(segments):
        cx = x0 + s * (seg + aisle) + seg / 2
        r0 = rows // 2
        k.span(cx - 1.6, cx + 1.6, r0 * D - 0.02, r0 * D + 0.1, (r0) * H - 1.2, (r0 + 1) * H, "Noir", group=g)
        k.span(cx - 1.8, cx + 1.8, r0 * D - 0.06, r0 * D, (r0 + 1) * H, (r0 + 1) * H + 0.25, "Or", group=g)
    # Mur de bord de terrain avec bandeau LED aux couleurs du club
    k.span(x0, x1, -0.45, -0.05, 0.25, 1.25, "Accent", group=g)
    k.span(x0, x1, -0.5, 0.0, 0.0, 0.25, "Noir", group=g)
    k.span(x0, x1, -0.5, 0.0, 1.25, 1.45, "Noir", group=g)
    # Façade arrière : hall vitré, bardage noir, ailettes et bandeau doré
    k.span(x0, x1, depth, depth + 0.3, 0, top + 1.0, "Noir", group=g)
    k.span(x0 + 2, x1 - 2, depth + 0.3, depth + 0.4, 0.6, 5.0, "Verre", group=g)
    k.span(x0 + 2, x1 - 2, depth + 0.3, depth + 0.42, 4.6, 5.0, "Lumiere", group=g)
    k.span(x0 - 0.2, x1 + 0.2, depth + 0.3, depth + 0.7, top - 2.0, top - 1.0, "Or", group=g)
    n = int(length / 3)
    for i in range(n + 1):
        x = x0 + 0.3 + i * (length - 0.6) / n
        k.fastbox((0.4, 0.7, top - 2.4 - 5.4), (x, depth + 0.65, 5.4 + (top - 2.4 - 5.4) / 2), "Noir", g)
    # Loges VIP vitrées en haut de tribune
    roofY = top + 9
    if vip:
        vl = length * 0.6
        k.span(-vl / 2, vl / 2, depth - 3.0, depth, top, top + 4.0, "Verre", group=g)
        k.span(-vl / 2 - 0.3, vl / 2 + 0.3, depth - 3.2, depth + 0.3, top + 4.0, top + 4.8, "Noir", group=g)
        k.span(-vl / 2 - 0.3, vl / 2 + 0.3, depth - 3.25, depth - 3.15, top + 4.2, top + 4.6, "Or", group=g)
        k.span(-vl / 2 + 0.2, vl / 2 - 0.2, depth - 2.5, depth - 0.3, top + 3.85, top + 3.95, "Lumiere", group=g)
        boxes = int(vl / 6)
        for i in range(boxes + 1):
            x = -vl / 2 + i * vl / boxes
            k.fastbox((0.25, 3.1, 4.0), (x, depth - 1.5, top + 2.0), "Noir", g)
        k.span(-vl / 2, vl / 2, depth - 3.0, depth, top - 0.05, top + 0.05, "Noir", group=g)
    # Toit en porte-à-faux : couverture, fermes triangulées, poteaux arrière, rampe lumineuse
    front, back = -3.0, depth + 1.0
    rise = 2.5
    # couverture : partie arrière opaque à nervures, avant en verre (laisse passer la lumière)
    mid = front + (back - front) * 0.45
    zm = roofY + rise * (mid - front) / (back - front)
    k.profile([(mid, zm), (back, roofY + rise), (back, roofY + rise + 0.45), (mid, zm + 0.45)], x0 - 1, x1 + 1, "Toit", group=g)
    k.profile([(front, roofY + 0.1), (mid, zm + 0.1), (mid, zm + 0.3), (front, roofY + 0.3)], x0 - 1, x1 + 1, "Verre", group=g)
    for i in range(int(length / 2.5) + 1):
        x = x0 - 1 + i * (length + 2) / int(length / 2.5)
        k.profile([(mid, zm + 0.45), (back, roofY + rise + 0.45), (back, roofY + rise + 0.7), (mid, zm + 0.7)], x - 0.08, x + 0.08, "Toit", group=g)
    k.profile([(front - 0.4, roofY - 0.9), (front, roofY - 0.9), (front, roofY + 0.6), (front - 0.4, roofY + 0.6)], x0 - 1, x1 + 1, "Noir", group=g)
    k.span(x0 - 1, x1 + 1, front - 0.48, front - 0.4, roofY - 0.6, roofY + 0.3, "Accent", group=g)
    k.span(x0, x1, front + 0.2, front + 0.6, roofY - 0.25, roofY - 0.1, "Lumiere", group=g)
    trusses = max(3, int(length / 10))
    for i in range(trusses + 1):
        x = x0 + i * length / trusses
        k.profile([(front, roofY), (back, roofY + rise), (back, roofY - 3.0)], x - 0.18, x + 0.18, "Metal", group=g)
        k.cyl(0.45, roofY + rise, (x, back, (roofY + rise) / 2), "Metal", verts=12, group=g)

STANDS = {
    "Nord": (PL, 10, 3, True, mathutils.Matrix.Translation((0, PW / 2 + RUNOFF, 0))),
    "Sud": (PL, 10, 3, True, mathutils.Matrix.Translation((0, -(PW / 2 + RUNOFF), 0)) @ mathutils.Matrix.Rotation(math.pi, 4, 'Z')),
    "Est": (PW, 8, 2, False, mathutils.Matrix.Translation((PL / 2 + RUNOFF, 0, 0)) @ mathutils.Matrix.Rotation(-math.pi / 2, 4, 'Z')),
    "Ouest": (PW, 8, 2, False, mathutils.Matrix.Translation((-(PL / 2 + RUNOFF), 0, 0)) @ mathutils.Matrix.Rotation(math.pi / 2, 4, 'Z')),
}
for g, (length, rows, segs, vip, mtx) in STANDS.items():
    stand(g, length, rows, segs, vip)
    k.transform_group(g, mtx)

report = k.join()
for n, t in report:
    print(f"  {n:<24} {t:>6} triangles")
print("total :", sum(t for _, t in report), "triangles,", len(report), "MeshParts")
bx = k.bounds(); print("boîte :", [round(b[1] - b[0], 2) for b in bx], "centre :", [round((b[0] + b[1]) / 2, 2) for b in bx])
k.export(os.path.join(out, "stade_du_club.fbx"))

if render_dir:
    os.makedirs(render_dir, exist_ok=True)
    K.ground(k.M, size=900)
    K.deco_box((900, 900, 0.02), (0, 0, -0.005), (0.04, 0.09, 0.03), rough=0.95)
    K.deco_box((240, 200, 0.03), (0, 0, 0.0), (0.06, 0.06, 0.062), rough=0.8)
    # Terrain : bandes de tonte, lignes, pylônes d'angle (aperçu seulement)
    for i in range(10):
        c = (0.07, 0.24, 0.05) if i % 2 == 0 else (0.055, 0.2, 0.04)
        K.deco_box((PL / 10, PW, 0.05), (-PL / 2 + (i + 0.5) * PL / 10, 0, 0.03), c, rough=0.9)
    K.deco_box((PL + 2 * RUNOFF, PW + 2 * RUNOFF, 0.04), (0, 0, 0.01), (0.05, 0.18, 0.04), rough=0.9)
    white = (0.9, 0.9, 0.9)
    for y in (-PW / 2, PW / 2):
        K.deco_box((PL, 0.3, 0.06), (0, y, 0.06), white)
    for x in (-PL / 2, 0, PL / 2):
        K.deco_box((0.3, PW, 0.06), (x, 0, 0.06), white)
    bpy.ops.mesh.primitive_torus_add(major_radius=9, minor_radius=0.15, location=(0, 0, 0.06), major_segments=64)
    for sx in (-1, 1):
        x = sx * PL / 2
        K.deco_box((0.3, 40, 0.06), (x - sx * 16, 0, 0.06), white)
        for y in (-20, 20):
            K.deco_box((16, 0.3, 0.06), (x - sx * 8, y, 0.06), white)
        K.deco_box((0.4, 7.3, 2.4), (x + sx * 1.2, 0, 1.2), (0.95, 0.95, 0.95))  # buts
    for sx in (-1, 1):
        for sy in (-1, 1):
            px, py = sx * (PL / 2 + RUNOFF + 8), sy * (PW / 2 + RUNOFF + 8)
            K.deco_box((0.9, 0.9, 40), (px, py, 20), (0.5, 0.5, 0.52), metal=1, rough=0.3)
            K.deco_box((6, 1.2, 4), (px, py, 41), (0.1, 0.1, 0.1))
            K.deco_box((5.4, 0.2, 3.4), (px - sx * 0.0, py - sy * 0.7, 41), (1, 0.95, 0.85), emit=12)
    K.paving((260, 40), (0, -95, 0.02))
    K.skyline(0, 260, n=12, seed=7, spread=420)
    for x in range(-110, 120, 22):
        K.tree((x, -80), h=11, r=3.6)
    # vue aérienne
    K.scene_setup(sun_elev=38, sun_rot=160, samples=96, strength=0.25, exposure=-1.2, sun_energy=3.0)
    cam = K.camera((110, -135, 110), (0, 4, 0), lens=30)
    K.render(os.path.join(render_dir, "stade-1-vue-aerienne.png"))
    # vue depuis le bord du terrain, en soirée
    scn = bpy.context.scene
    for o in list(scn.objects):
        if o.type == 'LIGHT':
            bpy.data.objects.remove(o)
    K.scene_setup(sun_elev=4, sun_rot=245, strength=0.12, samples=96, exposure=-0.2)
    for o in scn.objects:
        if o.type == 'LIGHT':
            o.data.energy = 0.8; o.data.color = (1.0, 0.62, 0.4)
    bpy.ops.object.light_add(type='AREA', location=(0, 0, 45)); L = bpy.context.object
    L.data.energy = 60000; L.data.size = 120; L.data.color = (1.0, 0.97, 0.9)
    cam.location = (-38, -22, 3.2)
    cam.constraints[0].target.location = (20, 30, 9)
    cam.data.lens = 22
    K.render(os.path.join(render_dir, "stade-2-bord-terrain.png"))
print("ok")
