# Siège du club (Bureaux niveau 5) : immeuble de 4 niveaux, façade vitrée, ailettes dorées.
# Lancer : python3 tools/blender/siege_du_club.py -- assets/models [--render dossier_apercus]
# Taille dans le jeu : 38 × 30 × 18 studs (WorldConfig / Offices niveau 5), avant vers -Y.
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
import fc_kit as K

out = K.out_dir("/tmp/siege")
render_dir = sys.argv[sys.argv.index("--render") + 1] if "--render" in sys.argv else None
K.reset()
k = K.Kit("Siege")
W0, W1, D0, D1, H = -19.0, 19.0, -9.0, 9.0, 30.0
CORE = -12.0                     # le noyau en pierre occupe x = -19 … -12
FLOORS = [8.0, 14.5, 21.0, 27.5] # dessus de chaque dalle

# Socle et marches
k.span(W0 - 0.5, W1 + 0.5, D0 - 1.0, D1 + 0.5, 0, 0.6, "Pierre", bevel=0.08)
k.span(-6, 6, D0 - 2.2, D0 - 1.0, 0, 0.4, "Pierre", bevel=0.05)
k.span(-6, 6, D0 - 3.4, D0 - 2.2, 0, 0.2, "Pierre", bevel=0.05)

# Noyau en pierre sombre, rainures dorées verticales
k.span(W0, CORE, D0, D1, 0.6, H + 0.6, "Pierre", bevel=0.12)
for x in (-17.6, -15.5, -13.4):
    k.span(x - 0.06, x + 0.06, D0 - 0.05, D0 + 0.02, 1.2, 9.2, "Or")
# Grand panneau aux couleurs du club sur le noyau (bannière)
k.span(-18.2, -12.8, D0 - 0.35, D0 - 0.05, 10.0, 26.5, "Accent", bevel=0.05)
k.span(-18.4, -12.6, D0 - 0.45, D0 - 0.3, 26.5, 26.9, "Or")
k.span(-18.4, -12.6, D0 - 0.45, D0 - 0.3, 9.6, 10.0, "Or")

# Hall d'accueil double hauteur (vitrage en retrait) et poteaux noirs
LOBBY_Y = D0 + 1.8
k.span(CORE, W1 - 1.5, LOBBY_Y, LOBBY_Y + 0.12, 0.6, FLOORS[0] - 0.4, "Verre")
k.span(W1 - 1.62, W1 - 1.5, LOBBY_Y, D1 - 0.5, 0.6, FLOORS[0] - 0.4, "Verre")
for x in (-9.0, -3.5, 3.5, 9.0, 14.0):
    k.span(x - 0.12, x + 0.12, LOBBY_Y - 0.08, LOBBY_Y + 0.2, 0.6, FLOORS[0] - 0.4, "Noir")  # montants du vitrage
for x in (-11.4, -6.0, 6.0, 12.0, 18.4):
    k.span(x - 0.45, x + 0.45, D0 - 0.45, D0 + 0.45, 0.6, FLOORS[0] - 0.4, "Noir", bevel=0.1)
# Porte d'entrée : cadre doré
k.span(-3.0, -2.6, LOBBY_Y - 0.15, LOBBY_Y + 0.25, 0.6, 6.6, "Or")
k.span(2.6, 3.0, LOBBY_Y - 0.15, LOBBY_Y + 0.25, 0.6, 6.6, "Or")
k.span(-3.0, 3.0, LOBBY_Y - 0.15, LOBBY_Y + 0.25, 6.6, 7.0, "Or")
k.span(-0.05, 0.05, LOBBY_Y - 0.1, LOBBY_Y + 0.2, 0.6, 6.6, "Noir")
# Intérieur du hall : banque d'accueil, mur lumineux
k.span(-4.5, 4.5, 2.0, 3.6, 0.6, 2.4, "Noir", bevel=0.15)
k.span(-4.6, 4.6, 1.9, 3.7, 2.4, 2.6, "Or")
k.span(-8, 8, D1 - 1.2, D1 - 1.0, 2.0, 6.8, "Accent")

# Dalles (bandeaux noirs) et façades vitrées des étages
for z in FLOORS:
    k.span(CORE, W1 + 0.3, D0 - 0.3, D1 + 0.3, z - 0.45, z + 0.45, "Noir", bevel=0.06)
for z0, z1 in zip(FLOORS[:-1], FLOORS[1:]):
    a, b = z0 + 0.45, z1 - 0.45
    k.span(CORE, W1, D0 + 0.05, D0 + 0.15, a, b, "Verre")       # avant
    k.span(W1 - 0.15, W1 - 0.05, D0, D1, a, b, "Verre")         # côté droit
    k.span(CORE, W1, D1 - 0.15, D1 - 0.05, a, b, "Verre")       # arrière
    # montants fins
    n = 16
    for i in range(1, n):
        x = CORE + i * (W1 - CORE) / n
        k.span(x - 0.07, x + 0.07, D0 - 0.05, D0 + 0.2, a, b, "Noir")
    for i in range(1, 8):
        y = D0 + i * (D1 - D0) / 8
        k.span(W1 - 0.2, W1 + 0.05, y - 0.07, y + 0.07, a, b, "Noir")
    # intérieur : plafond lumineux et cloison du fond
    for j in range(4):
        y = D0 + 2.0 + j * 4.0
        k.span(CORE + 0.5, W1 - 1.0, y - 0.25, y + 0.25, b - 0.06, b, "Lumiere")
    k.span(CORE, W1 - 0.3, D1 - 2.5, D1 - 2.3, a, b, "Interieur")
    for x in (-6.0, 2.0, 10.0):       # bureaux
        k.span(x - 2, x + 2, -4.5, -3.0, a, a + 1.2, "Interieur")

# Ailettes dorées verticales (brise-soleil) en façade
for x in (-9.5, -4.0, 1.5, 7.0, 12.5, 18.0):
    k.span(x - 0.18, x + 0.18, D0 - 1.4, D0 - 0.05, FLOORS[0] + 0.45, FLOORS[-1] - 0.45, "Or", bevel=0.04)
# Couronne : bandeau noir plein (le jeu y pose l'enseigne au nom du club)
k.span(CORE, W1 + 0.3, D0 - 0.3, D1 + 0.3, FLOORS[-1] + 0.45, H, "Noir", bevel=0.08)
k.span(CORE, W1 + 0.3, D0 - 0.42, D0 - 0.3, H - 0.4, H - 0.25, "Or")
k.span(CORE, W1 + 0.3, D0 - 0.42, D0 - 0.3, FLOORS[-1] + 0.6, FLOORS[-1] + 0.75, "Or")
k.span(CORE + 0.3, W1, D0 - 0.42, D1 - 0.3, H - 0.05, H + 0.05, "Noir")
# Toit : édicule technique et garde-corps vitré
k.span(4, 12, 0, 6, H, H + 2.2, "Metal", bevel=0.1)
for x in (5.5, 7.5, 9.5):
    k.cyl(0.7, 0.3, (x, 3, H + 2.35), "Noir", verts=16)
k.span(CORE, W1, D0 + 0.4, D0 + 0.5, H, H + 1.2, "Verre")

# Auvent d'entrée doré, éclairé en dessous
k.span(-8, 8, D0 - 5.5, LOBBY_Y, FLOORS[0] - 0.75, FLOORS[0] - 0.25, "Or", bevel=0.06)
k.span(-7.4, 7.4, D0 - 5.0, D0 - 4.6, FLOORS[0] - 0.8, FLOORS[0] - 0.75, "Lumiere")
for x in (-7.2, 7.2):
    k.span(x - 0.1, x + 0.1, D0 - 4.9, D0 - 4.7, 0.6, FLOORS[0] - 0.75, "Metal")

report = k.join()
for n, t in report:
    print(f"  {n:<22} {t:>6} triangles")
print("total :", sum(t for _, t in report), "triangles,", len(report), "MeshParts")
bx = k.bounds(); print("boîte :", [round(b[1] - b[0], 2) for b in bx])
k.export(os.path.join(out, "siege_du_club.fbx"))

if render_dir:
    os.makedirs(render_dir, exist_ok=True)
    K.ground(k.M)
    # parvis, pelouse, arbres
    K.paving((60, 26), (0, -24, 0.03))
    K.text("FOOTBALL CLUB", (3.6, -9.45, 28.75), 2.0)
    K.deco_box((30, 60, 0.12), (-42, 0, 0.05), (0.05, 0.13, 0.04), rough=0.9)
    K.deco_box((30, 60, 0.12), (42, 0, 0.05), (0.05, 0.13, 0.04), rough=0.9)
    for x in (-34, -26, 28, 36):
        K.tree((x, -14), h=10, r=3.4)
    for x in (-30, 32):
        K.tree((x, 12), h=11, r=3.8)
    for x in (-14, 14):
        for y in (-22, -30):
            K.deco_box((0.25, 0.25, 6), (x, y, 3), (0.02, 0.02, 0.02), metal=1)
            K.deco_box((0.9, 0.5, 0.25), (x, y, 6.1), (1.0, 0.85, 0.6), emit=8)
    K.skyline(0, 170, n=10, seed=4, spread=260)
    # vue de jour
    K.scene_setup(sun_elev=35, sun_rot=150, samples=96, strength=0.25, exposure=-1.2, sun_energy=3.0)
    cam = K.camera((44, -66, 9), (2, 0, 14), lens=30)
    K.render(os.path.join(render_dir, "siege-1-jour.png"))
    # vue de soirée (soleil bas, lumières intérieures)
    scn = bpy.context.scene
    for o in list(scn.objects):
        if o.type == 'LIGHT':
            bpy.data.objects.remove(o)
    K.scene_setup(sun_elev=4, sun_rot=245, strength=0.12, samples=96, exposure=-0.3)
    for o in scn.objects:
        if o.type == 'LIGHT':
            o.data.energy = 0.8; o.data.color = (1.0, 0.62, 0.4)
    cam.location = (-40, -58, 5)
    K.render(os.path.join(render_dir, "siege-2-soir.png"))
print("ok")
