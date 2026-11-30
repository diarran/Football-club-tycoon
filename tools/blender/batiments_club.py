# Bâtiments du club, niveau 5 : boutique, centre de formation, vestiaires, espace VIP.
# Lancer : python3 tools/blender/batiments_club.py -- assets/models [--render dossier] [--only boutique]
# Chaque modèle remplace la « coque » en blocs (PartUtil.shell) : mêmes largeur, hauteur et
# profondeur que dans le code (avant à y = -D/2, sol à 0,4, toit à 0,4 + H). Le jeu garde ses
# propres décors intérieurs, enseignes et objets sur le toit (maillot géant, ballon, couronne).
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
import fc_kit as K

out = K.out_dir("/tmp/batiments")
render_dir = sys.argv[sys.argv.index("--render") + 1] if "--render" in sys.argv else None
only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else None
B = 0.4  # dessus du socle (= plancher des Parts)

def glazing(k, x0, x1, y, z0, z1, step=2.2, mat_mullion="Noir"):
    k.span(x0, x1, y, y + 0.1, z0, z1, "Verre")
    n = max(1, round((x1 - x0) / step))
    for i in range(1, n):
        x = x0 + i * (x1 - x0) / n
        k.fastbox((0.14, 0.25, z1 - z0), (x, y - 0.05, (z0 + z1) / 2), mat_mullion)

def shell(k, W, D, H, floors, side="Noir", back="Pierre", glass_front=True, door=6.0, top_band=3.0):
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
            glazing(k, x0 + 0.6, x1 - 0.6, y0 + 0.05, a2, b2)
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

# ------------------------------------------------------------------ boutique officielle
def boutique():
    k = K.Kit("Boutique"); W, D, H = 36.0, 16.0, 18.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    levels, band, top = shell(k, W, D, H, 2, door=8.0)
    # grand cadre doré autour de la façade (vitrine de luxe)
    k.span(x0 - 0.2, x0 + 0.9, y0 - 1.2, y0 + 0.2, B, band, "Or", bevel=0.05)
    k.span(x1 - 0.9, x1 + 0.2, y0 - 1.2, y0 + 0.2, B, band, "Or", bevel=0.05)
    # auvent noir sur toute la largeur, éclairé dessous
    k.span(x0 + 1, x1 - 1, y0 - 3.4, y0, levels[1] - 0.8, levels[1] - 0.3, "Noir", bevel=0.05)
    k.span(x0 + 1.5, x1 - 1.5, y0 - 3.0, y0 - 2.6, levels[1] - 0.85, levels[1] - 0.8, "Lumiere")
    k.span(x0 + 1, x1 - 1, y0 - 3.45, y0 - 3.35, levels[1] - 0.75, levels[1] - 0.35, "Accent")
    # ailettes lumineuses aux couleurs du club à l'étage
    for i in range(9):
        x = x0 + 2.5 + i * (W - 5) / 8
        k.span(x - 0.15, x + 0.15, y0 - 0.9, y0, levels[1] + 0.4, band - 0.1, "Accent")
    # podiums de vitrine
    for sx in (-1, 1):
        k.span(sx * 11 - 2, sx * 11 + 2, y0 + 1.0, y0 + 3.5, B, B + 0.8, "Noir", bevel=0.08)
        k.span(sx * 11 - 2.05, sx * 11 + 2.05, y0 + 0.95, y0 + 3.55, B + 0.8, B + 0.9, "Or")
    return k

# ------------------------------------------------------------------ centre de formation
def formation():
    k = K.Kit("Formation"); W, D, H = 22.0, 18.0, 20.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    levels, band, top = shell(k, W, D, H, 3, door=7.0)
    # lames de bois horizontales devant les étages (brise-soleil)
    for a, b in zip(levels[1:-1], levels[2:]):
        z = a + 0.6
        while z < b - 0.5:
            k.fastbox((W - 1.6, 0.5, 0.14), (0, y0 - 0.55, z), "Bois")
            z += 0.75
    for x in (x0 + 0.8, -3.5, 3.5, x1 - 0.8):
        k.span(x - 0.12, x + 0.12, y0 - 0.85, y0 - 0.25, levels[1] + 0.35, band, "Noir")
    # bande verticale aux couleurs du club sur l'angle gauche
    k.span(x0 - 0.5, x0 + 0.5, y0 - 0.5, y0 + 1.5, B, top + 1.1, "Accent", bevel=0.05)
    # auvent en bois
    k.span(-6, 6, y0 - 3.0, y0, levels[1] - 0.7, levels[1] - 0.3, "Bois", bevel=0.04)
    k.span(-5.6, 5.6, y0 - 2.6, y0 - 2.3, levels[1] - 0.75, levels[1] - 0.7, "Lumiere")
    for x in (-5.6, 5.6):
        k.span(x - 0.1, x + 0.1, y0 - 2.8, y0 - 2.6, B, levels[1] - 0.7, "Metal")
    return k

# ------------------------------------------------------------------ vestiaires
def vestiaires():
    k = K.Kit("Vestiaires"); W, D, H = 36.0, 20.0, 18.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    levels, band, top = shell(k, W, D, H, 2, door=6.0, glass_front=False)
    mid = levels[1]
    # rez-de-chaussée vitré
    glazing(k, x0 + 0.6, x1 - 0.6, y0 + 0.05, B, mid - 0.35)
    # étage (salle de récupération) : bardage noir et deux rubans de fenêtres
    k.span(x0 + 0.6, x1 - 0.6, y0, y0 + 0.4, mid + 0.35, band, "Noir")
    for z0, z1 in ((mid + 1.2, mid + 2.4), (mid + 3.2, mid + 4.4)):
        if z1 < band - 0.3:
            glazing(k, x0 + 2, x1 - 2, y0 - 0.06, z0, z1, step=3.0)
            k.span(x0 + 1.9, x1 - 1.9, y0 - 0.25, y0, z0 - 0.12, z0, "Or")
    # bandeau LED aux couleurs du club entre les deux niveaux
    k.span(x0, x1, y0 - 0.4, y0 - 0.3, mid - 0.25, mid + 0.25, "Accent")
    # tunnel d'entrée doré qui avance vers l'allée
    k.span(-4.6, -3.6, y0 - 3.0, y0, B, B + 8.6, "Or", bevel=0.05)
    k.span(3.6, 4.6, y0 - 3.0, y0, B, B + 8.6, "Or", bevel=0.05)
    k.span(-4.6, 4.6, y0 - 3.0, y0, B + 8.6, B + 9.4, "Or", bevel=0.05)
    k.span(-3.6, 3.6, y0 - 2.6, y0, B + 8.2, B + 8.3, "Lumiere")
    k.span(-3.6, 3.6, y0 - 3.0, y0, 0.1, B + 0.02, "Noir")  # tapis d'entrée
    return k

# ------------------------------------------------------------------ espace VIP
def vip():
    k = K.Kit("VIP"); W, D, H = 27.0, 16.0, 18.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    levels, band, top = shell(k, W, D, H, 2, side="Marbre", back="Marbre", door=6.0)
    # ailettes dorées serrées sur les deux niveaux
    for i in range(15):
        x = x0 + 1.2 + i * (W - 2.4) / 14
        if abs(x) < 3.6:
            continue
        k.span(x - 0.1, x + 0.1, y0 - 0.8, y0, B + 0.2, band, "Or")
    # colonnes en marbre et marquise dorée
    for x in (-5.5, 5.5):
        k.span(x - 0.5, x + 0.5, y0 - 3.4, y0 - 2.4, B, levels[1] - 0.6, "Marbre", bevel=0.12)
    k.span(-6.5, 6.5, y0 - 4.0, y0, levels[1] - 0.6, levels[1] - 0.1, "Or", bevel=0.06)
    k.span(-6.0, 6.0, y0 - 3.6, y0 - 0.4, levels[1] - 0.65, levels[1] - 0.6, "Lumiere")
    # marches en marbre
    k.span(-5, 5, y0 - 1.8, y0 - 0.8, 0, 0.3, "Marbre", bevel=0.04)
    return k

BUILDINGS = {
    "boutique": (boutique, "boutique_du_club", ((34, -48, 8), (0, 0, 9)), ("BOUTIQUE OFFICIELLE", 16, 18)),
    "formation": (formation, "centre_de_formation", ((30, -40, 8), (0, 0, 10)), ("CENTRE DE FORMATION", 18, 20)),
    "vestiaires": (vestiaires, "vestiaires_du_club", ((34, -50, 8), (0, 0, 9)), ("VESTIAIRES", 20, 18)),
    "vip": (vip, "espace_vip", ((28, -40, 7), (0, 0, 9)), ("ESPACE VIP", 16, 18)),
}

for key, (fn, name, (cam, target), (label, D, H)) in BUILDINGS.items():
    if only and key != only:
        continue
    K.reset()
    k = fn()
    report = k.join()
    print(name, ":", sum(t for _, t in report), "triangles,", len(report), "MeshParts")
    k.export(os.path.join(out, name + ".fbx"))
    K.save_fit(k, os.path.join(out, name + ".fit.json"))
    if render_dir:
        os.makedirs(render_dir, exist_ok=True)
        K.ground(k.M)
        K.paving((70, 30), (0, -24, 0.03))
        K.text(label, (0, -D / 2 - 0.42, B + H - 1.3), 1.3 if len(label) > 12 else 1.6)  # aperçu : le jeu pose sa propre enseigne
        for x in (-30, 30):
            K.tree((x, -12), h=10, r=3.4)
        K.skyline(0, 170, n=10, seed=5, spread=260)
        K.day_render(os.path.join(render_dir, name + ".png"), cam, target)
print("ok")
