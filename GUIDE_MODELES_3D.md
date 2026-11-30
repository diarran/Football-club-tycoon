# Mettre les modèles 3D faits dans Blender dans le jeu (environ 5 minutes par modèle)

Aujourd'hui, tous les bâtiments et véhicules du jeu sont construits en **blocs** par le
code. Ça marche partout. Ce guide sert à remplacer certains objets par un **modèle 3D
détaillé** fait dans Blender (formes arrondies, roues, jantes, vitres).

Roblox n'accepte que les modèles envoyés par **ton compte**. Claude ne peut pas le
faire à ta place. Tu importes le fichier, tu le publies, tu me donnes le numéro : c'est tout.
Si un numéro est faux ou vide, le jeu garde simplement la version en blocs.

Modèles disponibles (chacun = **un seul numéro** à me donner) :

| Fichier | Ce que c'est | Où il apparaît | Nom à me donner |
|---|---|---|---|
| `bus_du_club.fbx` | Bus du club | Dépôt des véhicules (mode Création) | « bus » |
| `siege_du_club.fbx` | Siège du club, 4 étages vitrés | Bureaux au niveau 5 | « siège » |
| `stade_du_club.fbx` | Les 4 tribunes du stade | Tribunes au niveau 5 | « stade » |
| `boutique_du_club.fbx` | Boutique officielle | Boutique au niveau 5 | « boutique » |
| `centre_de_formation.fbx` | Centre de formation | Centre de formation au niveau 5 | « formation » |
| `vestiaires_du_club.fbx` | Vestiaires et salle de récupération | Vestiaires au niveau 5 | « vestiaires » |
| `espace_vip.fbx` | Pavillon VIP | Espace VIP au niveau 5 | « vip » |
| `campus_esport.fbx` | Centre e-sport | Mode Création, niveau 3 | « e-sport » |
| `campus_musee.fbx` | Musée du club | Mode Création, niveau 3 | « musée » |
| `campus_president.fbx` | Bureau présidentiel | Mode Création, niveau 3 | « président » |
| `campus_recuperation.fbx` | Centre de récupération | Mode Création, niveau 3 | « récupération » |
| `campus_pavillon.fbx` | Pavillon du complexe sportif | Mode Création, niveau 3 | « complexe » |
| `campus_terrain_couvert.fbx` | Terrain couvert | Mode Création, niveau 3 | « terrain couvert » |
| `campus_securite.fbx` | Centre de sécurité | Mode Création, niveau 3 | « sécurité » |
| `campus_atelier.fbx` | Atelier technique | Mode Création, niveau 3 | « atelier » |
| `voitures.fbx` | Les 6 voitures : la tienne, le concessionnaire, les villas, la circulation (peinture, jantes et néons du garage restent réglables) | Ville | « voitures » |
| `centre_ville.fbx` | Concessionnaire, hôtel, banque, cafés, tours de bureaux, ballon géant du rond-point (enseignes, guichets et publicités restent pareils) | Centre-ville | « centre-ville » |

Pas besoin de tout faire d'un coup : chaque modèle publié remplace son bâtiment, les
autres restent en blocs. La place des champions et le dépôt des véhicules n'ont pas de
modèle (ce sont une place et un hangar ouvert ; le dépôt utilise le bus).

Les images d'aperçu sont dans les fichiers du projet, dossier **apercus/blender**.
Le stade est un gros modèle : l'import prend une ou deux minutes, c'est normal.

---

## Étape 1. Récupérer le fichier

Dans les fichiers du projet Claude, dossier **modeles-3d** : par exemple `siege_du_club.fbx`.
Télécharge-le sur ton ordinateur. Les fichiers sont aussi sur GitHub, dossier `assets/models`.

## Étape 2. L'importer dans Roblox Studio

1. Ouvre ton jeu dans Roblox Studio.
2. En haut, onglet **Accueil** (Home), clique sur **Importer 3D** (Import 3D).
3. Choisis le fichier (par exemple `siege_du_club.fbx`). Une fenêtre d'aperçu s'ouvre.
4. Laisse tous les réglages comme ils sont (surtout, ne coche pas « fusionner les
   maillages ») et clique sur **Importer**.
5. Le modèle apparaît dans la scène. Les couleurs peuvent sembler ternes : c'est normal,
   le jeu met lui-même le verre, l'or, le béton et les couleurs. Pour `voitures.fbx`,
   les 6 voitures arrivent côte à côte, et pour `centre_ville.fbx` les 7 bâtiments en
   ligne : c'est normal aussi, le jeu range chacun à sa place.

## Étape 3. Le publier sur Roblox

1. Dans la fenêtre **Explorateur** (à droite), clic droit sur le modèle (`siege_du_club`).
2. Choisis **Enregistrer sur Roblox…** (Save to Roblox).
3. Donne-lui un nom (« Siège du club »), puis **Envoyer** (Submit).
4. Clic droit à nouveau sur le modèle, puis **Copier l'ID de la ressource** (Copy Asset ID).
5. Tu peux ensuite supprimer le modèle de la scène : le jeu le placera lui-même.

Recommence les étapes 2 et 3 pour chaque fichier.

## Étape 4. Me donner le numéro

Colle simplement les numéros dans le chat Claude, par exemple :
« bus : 1234567890, siège : 2345678901, stade : 3456789012, voitures : …, centre-ville : … ».
Je les mets dans le jeu (fichier `src/shared/Models.lua`) et je vérifie.

Si après ça un bâtiment apparaît tourné dans le mauvais sens ou décalé, dis-le moi
simplement (« le siège est à l'envers ») : je corrige d'une ligne.

---

### Pour les développeurs

- Numéros : `src/shared/Models.lua` (`Models.ASSET_IDS` : bus, siège, stade, 4 bâtiments du club, 8 du mode Création, `CityCars`, `CityBuildings`).
- Lots (`Models.BUNDLES`) : un fichier contient plusieurs modèles ; chaque pièce
  s'appelle « Pièce@Clé » (ex. `Body@Car_sedan`, `Glass@CityBank`) et chaque modèle a
  3 repères (`MarkO` origine, `MarkF` 10 studs vers l'avant, `MarkR` 10 studs à droite).
  `ModelLoader.Unpack` les range dans `ReplicatedStorage.BlenderModels.<Clé>` ;
  `src/shared/MeshKit.lua` retrouve l'échelle et l'orientation grâce aux repères, quels
  que soient les réglages de l'Importateur 3D.
- Voitures : `CarModels.ApplyMesh` remplace caisse, vitres, roues, jantes et feux par
  les MeshParts de même nom ; châssis, néons, plaques et physique ne changent pas.
- Bâtiments : `World/MeshSwap.lua` pose le modèle, garde les murs en Parts comme
  collisions invisibles, supprime le petit décor remplacé et laisse visibles guichets,
  enseignes, publicités, voitures et mobilier. Fabriquer : `tools/blender/voitures.py`
  et `tools/blender/centre_ville.py` ; aperçus : `apercu_voitures.py`, `apercu_centre_ville.py`.
- Chargement : `src/server/World/ModelLoader.lua` charge les modèles en arrière-plan
  au démarrage (`InsertService:LoadAsset`, 3 essais espacés si le réseau échoue),
  retire tout script, puis reconstruit les terrains une seule fois quand plusieurs
  modèles arrivent ensemble. Tant que rien n'est chargé, `ModelLoader.Place` renvoie
  `nil` et le code garde sa version en Parts.
- Modèles simples (bâtiments, bus) : chaque fichier contient aussi les 3 repères
  `MarkO` / `MarkF` / `MarkR` (ajoutés par `fc_kit` et `bus_du_club.py`) : le sens et
  l'échelle viennent des repères, comme pour les lots. Un ancien fichier sans repères
  est mis à la taille de `Models.FIT`.
- Refusés (version en blocs gardée, avertissement clair dans la sortie) : un numéro
  qui n'est pas un modèle 3D (image, son), le numéro d'un lot collé sur un bâtiment,
  et un modèle dont la taille s'écarte de plus de 35 % de `Models.FIT` (autre bâtiment).
- Le jeu doit appartenir au même compte (ou groupe) que le modèle publié.
- Fabriquer un modèle : `tools/blender/*.py`, lancés avec Blender ou le module Python
  `bpy` (`pip install bpy`), par exemple
  `python3 tools/blender/stade_du_club.py -- assets/models --render apercus`.
  `fc_kit.py` regroupe les outils communs (1 unité = 1 stud, avant vers -Y).
- Un objet par matériau (et par tribune pour le stade) : chaque MeshPart reste sous
  20 000 triangles. Le nom finit par le matériau (`_Verre`, `_Accent`, `_Beton`…) :
  `ModelLoader.Dress` applique le matériau Roblox, les couleurs du club, et coupe les
  collisions de tout ce qui n'est pas listé dans `Models.FIT[...].solid`.
- `Models.FIT` donne la taille exacte de chaque modèle posé façade vers -Z (sortie
  « boîte » des scripts), le décalage (anciens fichiers sans repères) et une rotation
  de secours (`rotY`). Bus : 16,95 studs de long, caisse aux couleurs du club
  (`_Carrosserie` = couleur principale, `_Livree` = secondaire).
- Siège : 4 260 triangles, 8 MeshParts. Stade : environ 43 000 triangles, 40 MeshParts
  (4 tribunes), angles libres pour les pylônes et écrans du terrain.
- `batiments_club.py` : boutique, centre de formation, vestiaires, espace VIP (environ
  2 000 triangles chacun). Ils remplacent seulement la coque (`PartUtil.shell`) : le
  jeu garde ses meubles, enseignes et objets sur le toit. Le script écrit aussi
  `<nom>.fit.json` (taille et décalage à recopier dans `Models.FIT`).
- `campus_creation.py` : 8 bâtiments du mode Création (niveau 3 seulement), même principe.
