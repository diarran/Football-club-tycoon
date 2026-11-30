# Bâtiments du mode Création, niveau 3 : e-sport, musée, bureau présidentiel, récupération,
# pavillon du complexe sportif, terrain couvert, centre de sécurité, atelier technique.
# (La place des champions et le dépôt des véhicules n'ont pas de bâtiment fermé.)
# Lancer : python3 tools/blender/campus_creation.py -- assets/models [--render dossier] [--only esport]
# Comme batiments_club.py : le modèle remplace seulement la coque (PartUtil.shell) ; le jeu
# garde ses postes de jeu, vitrines, piscine, écrans, portes de garage, toit cintré…
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
import fc_kit as K

out = K.out_dir("/tmp/campus")
render_dir = sys.argv[sys.argv.index("--render") + 1] if "--render" in sys.argv else None
only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else None
B = K.B

def esport():
    k = K.Kit("Esport"); W, D, H = 38.0, 26.0, 20.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    lv, band, top = K.club_shell(k, W, D, H, 2, door=6.0)
    # grand écran LED sur la moitié gauche de l'étage + ailettes lumineuses
    k.span(x0 + 1.5, -2, y0 - 0.6, y0 - 0.2, lv[1] + 0.8, band - 0.6, "Accent", bevel=0.05)
    k.span(x0 + 1.3, -1.8, y0 - 0.7, y0 - 0.55, lv[1] + 0.6, band - 0.4, "Noir")
    for i in range(6):
        x = 1 + i * (x1 - 2.5) / 5
        k.span(x - 0.12, x + 0.12, y0 - 0.9, y0, lv[1] + 0.4, band - 0.1, "Lumiere")
    k.span(-7, 7, y0 - 3.2, y0, lv[1] - 0.8, lv[1] - 0.3, "Noir", bevel=0.05)
    k.span(-7, 7, y0 - 3.25, y0 - 3.15, lv[1] - 0.75, lv[1] - 0.35, "Accent")
    return k

def musee():
    k = K.Kit("Musee"); W, D, H = 40.0, 28.0, 15.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    lv, band, top = K.club_shell(k, W, D, H, 1, side="Marbre", back="Marbre", door=6.0, mullion="Or", top_band=3.4)
    # bandeau d'enseigne habillé de marbre et corniche dorée
    k.span(x0 - 0.3, x1 + 0.3, y0 - 0.6, y0 + 0.6, top + 1.1, top + 1.5, "Or", bevel=0.05)
    for x in (x0 + 0.3, x1 - 0.3):
        k.span(x - 0.9, x + 0.9, y0 - 0.9, y0 + 0.6, B, band, "Marbre", bevel=0.1)
    return k

def president():
    k = K.Kit("President"); W, D, H = 34.0, 24.0, 24.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    lv, band, top = K.club_shell(k, W, D, H, 3, door=6.0)
    for z in lv[1:-1]:
        k.span(x0, x1 + 0.2, y0 - 0.42, y0 - 0.3, z - 0.1, z + 0.1, "Or")
    for i in range(7):
        x = -9 + i * 4.6
        k.span(x - 0.15, x + 0.15, y0 - 1.2, y0, lv[1] + 0.35, band - 0.1, "Or", bevel=0.03)
    k.span(-6, 6, y0 - 4.0, y0, lv[1] - 0.8, lv[1] - 0.3, "Or", bevel=0.05)
    k.span(-5.5, 5.5, y0 - 3.6, y0 - 3.2, lv[1] - 0.85, lv[1] - 0.8, "Lumiere")
    return k

def recuperation():
    k = K.Kit("Recuperation"); W, D, H = 34.0, 14.0, 12.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    lv, band, top = K.club_shell(k, W, D, H, 1, side="Marbre", back="Marbre", door=5.0, top_band=2.6)
    # pergola en bois devant la façade
    for i in range(12):
        x = x0 + 1.5 + i * (W - 3) / 11
        k.span(x - 0.15, x + 0.15, y0 - 4.0, y0, band - 0.6, band - 0.2, "Bois")
    k.span(x0 + 1, x1 - 1, y0 - 4.1, y0 - 3.7, band - 0.9, band - 0.6, "Bois")
    for x in (x0 + 1.5, -6, 6, x1 - 1.5):
        k.span(x - 0.2, x + 0.2, y0 - 4.1, y0 - 3.7, B, band - 0.9, "Bois")
    return k

def pavillon():
    k = K.Kit("Pavillon"); W, D, H = 26.0, 10.0, 9.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    lv, band, top = K.club_shell(k, W, D, H, 1, door=5.0, top_band=2.4)
    k.span(x0, x1, y0 - 0.42, y0 - 0.3, band - 0.4, band - 0.1, "Accent")
    k.span(-5, 5, y0 - 2.6, y0, band - 0.7, band - 0.35, "Noir", bevel=0.04)
    return k

def terrain_couvert():
    k = K.Kit("Couvert"); W, D, H = 42.0, 42.0, 14.0
    x0, x1, y0, y1 = -W / 2, W / 2, -D / 2, D / 2
    lv, band, top = K.club_shell(k, W, D, H, 1, door=8.0, top_band=2.8)
    # nervures verticales du bardage sur les côtés
    for sx in (-1, 1):
        y = y0 + 6
        while y < y1 - 1:
            k.fastbox((0.35, 0.3, top - B - 0.2), (sx * (W / 2 + 0.15), y, (B + top) / 2), "Metal")
            y += 1.5
    # bandeau vitré en partie haute des côtés (lumière naturelle)
    for sx in (-1, 1):
        k.span(sx * (W / 2 + 0.33) - 0.04, sx * (W / 2 + 0.33) + 0.04, y0 + 6, y1 - 2, top - 3.5, top - 1.5, "Verre")
    return k

def securite():
    k = K.Kit("Securite"); W, D, H = 28.0, 18.0, 16.0
    x0, x1, y0 = -W / 2, W / 2, -D / 2
    lv, band, top = K.club_shell(k, W, D, H, 2, door=4.0)
    # lames métalliques horizontales devant l'étage, bandeau aux couleurs du club
    z = lv[1] + 0.6
    while z < band - 0.4:
        k.fastbox((W - 1.4, 0.4, 0.12), (0, y0 - 0.5, z), "Metal")
        z += 0.6
    k.span(x0, x1, y0 - 0.42, y0 - 0.3, lv[1] - 0.25, lv[1] + 0.25, "Accent")
    k.span(-4, 4, y0 - 2.6, y0, lv[1] - 0.8, lv[1] - 0.4, "Noir", bevel=0.04)
    # caméras aux angles
    for sx in (-1, 1):
        k.span(sx * (W / 2 - 0.6) - 0.3, sx * (W / 2 - 0.6) + 0.3, y0 - 1.0, y0 - 0.2, band - 0.9, band - 0.4, "Noir")
    return k

def atelier():
    k = K.Kit("Atelier"); W, D, H = 38.0, 28.0, 13.0
    x0, x1, y0, y1 = -W / 2, W / 2, -D / 2, D / 2
    lv, band, top = K.club_shell(k, W, D, H, 1, door=8.0, glass_front=False, top_band=2.4)
    # façade en tôle nervurée (le jeu pose devant ses portes de garage), bandeau vitré haut
    k.span(x0 + 0.6, x1 - 0.6, y0, y0 + 0.3, B, band - 2.2, "Metal")
    x = x0 + 1
    while x < x1 - 0.8:
        if abs(x) > 4.4:
            k.fastbox((0.25, 0.2, band - 2.2 - B), (x, y0 - 0.1, (B + band - 2.2) / 2), "Noir")
        x += 1.0
    K.glazing(k, x0 + 0.6, x1 - 0.6, y0 + 0.05, band - 2.2, band, step=3.0)
    for sx in (-1, 1):
        y = y0 + 6
        while y < y1 - 1:
            k.fastbox((0.3, 0.25, top - B - 0.2), (sx * (W / 2 + 0.12), y, (B + top) / 2), "Metal")
            y += 1.2
    # groupes techniques sur le toit
    for x in (-10, 0, 10):
        k.span(x - 2.5, x + 2.5, 2, 7, top + 0.6, top + 2.4, "Metal", bevel=0.08)
    return k

BUILDINGS = {
    "esport": (esport, "campus_esport", ("CENTRE E-SPORT", 26, 20)),
    "musee": (musee, "campus_musee", ("MUSÉE DU CLUB", 28, 15)),
    "president": (president, "campus_president", ("BUREAU PRÉSIDENTIEL", 24, 24)),
    "recuperation": (recuperation, "campus_recuperation", ("RÉCUPÉRATION", 14, 12)),
    "pavillon": (pavillon, "campus_pavillon", ("COMPLEXE SPORTIF", 10, 9)),
    "couvert": (terrain_couvert, "campus_terrain_couvert", ("TERRAIN COUVERT", 42, 14)),
    "securite": (securite, "campus_securite", ("SÉCURITÉ", 18, 16)),
    "atelier": (atelier, "campus_atelier", ("ATELIER TECHNIQUE", 28, 13)),
}

for key, (fn, name, (label, D, H)) in BUILDINGS.items():
    if only and key != only:
        continue
    K.reset()
    k = fn()
    report = k.join()
    print(name, ":", sum(t for _, t in report), "triangles,", len(report), "MeshParts")
    k.export(os.path.join(out, name + ".fbx"))
    fit = K.save_fit(k, os.path.join(out, name + ".fit.json"))
    if render_dir:
        os.makedirs(render_dir, exist_ok=True)
        K.ground(k.M)
        K.paving((80, 40), (0, -D / 2 - 14, 0.03))
        K.text(label, (0, -D / 2 - 0.42, B + H - 1.3), 1.3 if len(label) > 12 else 1.6)  # aperçu : enseigne posée par le jeu
        span = max(fit["size"][0], fit["size"][1] * 1.4)
        for x in (-span * 0.9, span * 0.9):
            K.tree((x, -D / 2 - 4), h=10, r=3.4)
        K.skyline(0, 170, n=10, seed=6, spread=260)
        K.day_render(os.path.join(render_dir, name + ".png"), (span * 0.95, -D / 2 - span * 1.35, 8), (0, 0, H * 0.45))
print("ok")
