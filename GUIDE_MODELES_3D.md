# Mettre les modèles 3D faits dans Blender dans le jeu (environ 5 minutes par modèle)

Aujourd'hui, tous les bâtiments et véhicules du jeu sont construits en **blocs** par le
code. Ça marche partout. Ce guide sert à remplacer certains objets par un **modèle 3D
détaillé** fait dans Blender (formes arrondies, roues, jantes, vitres).

Roblox n'accepte que les modèles envoyés par **ton compte**. Claude ne peut pas le
faire à ta place. Tu importes le fichier, tu le publies, tu me donnes le numéro : c'est tout.
Si un numéro est faux ou vide, le jeu garde simplement la version en blocs.

Modèles disponibles (chacun = **un seul numéro** à me donner) :

| Fichier | Ce qu'il change dans le jeu | Clé du numéro |
| --- | --- | --- |
| `bus_du_club.fbx` | le bus du dépôt des véhicules (mode Création) | `bus` |
| `voitures.fbx` | les 6 voitures : la tienne, celles du concessionnaire, des villas et de la circulation (peinture, jantes et néons du garage restent réglables) | `voitures` |
| `centre_ville.fbx` | concessionnaire, hôtel, banque, cafés, tours de bureaux et ballon géant du rond-point (enseignes, guichets et publicités restent pareils) | `centre-ville` |

Les images `voiture-…png` et `ville-…png` du dossier **apercus/blender** montrent le résultat.

---

## Étape 1. Récupérer le fichier

Dans les fichiers du projet Claude, dossier **modeles-3d** : `bus_du_club.fbx`,
`voitures.fbx` ou `centre_ville.fbx` (les images montrent à quoi ils ressemblent).
Télécharge-le sur ton ordinateur. Il est aussi sur GitHub, dossier `assets/models`.

## Étape 2. L'importer dans Roblox Studio

1. Ouvre ton jeu dans Roblox Studio.
2. En haut, onglet **Accueil** (Home), clique sur **Importer 3D** (Import 3D).
3. Choisis le fichier. Une fenêtre d'aperçu s'ouvre : **ne change aucun réglage**
   (surtout, ne coche pas « fusionner les maillages »), clique sur **Importer**.
4. Le modèle apparaît dans la scène (pour `voitures.fbx`, les 6 voitures côte à côte ;
   pour `centre_ville.fbx`, les 7 bâtiments en ligne). C'est normal : le jeu les range
   lui-même à leur place.

## Étape 3. Le publier sur Roblox

1. Dans la fenêtre **Explorateur** (à droite), clic droit sur le modèle importé
   (`bus_du_club`, `voitures` ou `centre_ville`).
2. Choisis **Enregistrer sur Roblox…** (Save to Roblox).
3. Donne-lui un nom (« Voitures de la ville », par exemple), puis **Envoyer** (Submit).
4. Clic droit à nouveau dessus, puis **Copier l'ID de la ressource** (Copy Asset ID).
5. Supprime-le ensuite de la scène : le jeu le placera lui-même.

## Étape 4. Me donner le numéro

Colle simplement le numéro dans le chat Claude (par exemple « voitures : 1234567890 »
ou « centre-ville : 1234567890 »).
Je le mets dans le jeu (fichier `src/shared/Models.lua`) et je vérifie.

---

### Pour les développeurs

- Numéros : `src/shared/Models.lua` (`Models.ASSET_IDS` : `ClubBus`, `CityCars`, `CityBuildings`).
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
  au démarrage (`InsertService:LoadAsset`), retire tout script, met le modèle à
  l'échelle de la place prévue, puis reconstruit les terrains. Tant que rien n'est
  chargé, `ModelLoader.Place` renvoie `nil` et le code garde sa version en Parts.
- Le jeu doit appartenir au même compte (ou groupe) que le modèle publié.
- Fabriquer un modèle : `tools/blender/bus_du_club.py`, lancé avec Blender ou le
  module Python `bpy` (`python3 tools/blender/bus_du_club.py -- assets/models`).
  Un objet par matériau pour que l'Importateur 3D crée des MeshParts simples.
