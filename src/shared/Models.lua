--[[
	Models — modèles 3D détaillés faits dans Blender (guide : GUIDE_MODELES_3D.md).

	👉 C'EST LE SEUL ENDROIT OÙ COLLER LES NUMÉROS DES MODÈLES.

	Chaque modèle (fichier .fbx de assets/models/) s'importe dans Roblox Studio
	avec l'Importateur 3D, puis se publie sur Roblox pour obtenir son numéro.
	On accepte le numéro seul, « rbxassetid://… » ou le lien du Creator Hub.
	Tant qu'un champ est vide, ou si Roblox ne renvoie pas le modèle, le jeu
	garde la version en blocs (Parts) construite par le code : rien ne casse.
]]

local Models = {}

Models.ASSET_IDS = {
	-- Bus du club (assets/models/bus_du_club.fbx) : dépôt des véhicules du mode Création.
	ClubBus = "",
	-- Siège du club (assets/models/siege_du_club.fbx) : bureaux au niveau 5.
	ClubHeadquarters = "",
	-- Stade du club (assets/models/stade_du_club.fbx) : les 4 tribunes au niveau 5.
	ClubStadium = "",
	-- Bâtiments du club au niveau 5 (tools/blender/batiments_club.py) :
	ClubShop = "", -- boutique_du_club.fbx
	ClubAcademy = "", -- centre_de_formation.fbx
	ClubLockerRoom = "", -- vestiaires_du_club.fbx
	ClubVip = "", -- espace_vip.fbx
	-- Bâtiments du mode Création au niveau 3 (tools/blender/campus_creation.py) :
	CampusEsport = "", -- campus_esport.fbx
	CampusMuseum = "", -- campus_musee.fbx
	CampusPresident = "", -- campus_president.fbx
	CampusRecovery = "", -- campus_recuperation.fbx
	CampusSports = "", -- campus_pavillon.fbx (pavillon du complexe sportif)
	CampusIndoor = "", -- campus_terrain_couvert.fbx
	CampusSecurity = "", -- campus_securite.fbx
	CampusWorkshop = "", -- campus_atelier.fbx
	-- Les 6 voitures de la ville (assets/models/voitures.fbx) : voitures des joueurs,
	-- concessionnaire, circulation. Peinture, jantes et néons restent réglables.
	CityCars = "",
	-- Bâtiments du centre-ville (assets/models/centre_ville.fbx) : concessionnaire,
	-- hôtel, banque, cafés, tours de bureaux, ballon géant du rond-point.
	CityBuildings = "",
}

-- Lots : un seul fichier contient plusieurs modèles (pièces nommées « Pièce@Clé »).
Models.BUNDLES = {
	CityCars = true,
	CityBuildings = true,
}

-- Taille exacte de chaque modèle en studs (sortie des scripts tools/blender/*.py) :
-- le jeu remet le modèle à cette taille quelle que soit l'unité choisie à l'import.
--   size   : X (largeur), Y (hauteur), Z (profondeur) de la boîte englobante, une fois
--            posé façade vers -Z ; un modèle d'une autre taille (mauvais numéro) est refusé
--   offset : décalage du centre de la boîte par rapport au point d'origine du bâtiment
--   rotY   : rotation en degrés si le modèle arrive tourné dans le mauvais sens
--            (rarement utile : les repères MarkO/MarkF/MarkR des fichiers donnent le sens)
--   solid  : matériaux qui bloquent le joueur (les autres sont traversables :
--            un toit ou une façade ne doit pas fermer l'accès aux gradins)
export type Fit = { size: Vector3, offset: Vector3?, rotY: number?, solid: { [string]: boolean }? }
Models.FIT = {
	-- Bus : avant vers -Z une fois posé, 17 studs de long comme la place du dépôt.
	ClubBus = { size = Vector3.new(4.35, 4.87, 16.95), solid = { Carrosserie = true } },
	ClubHeadquarters = {
		size = Vector3.new(39, 32.5, 24),
		offset = Vector3.new(0, 0, -2.5), -- marches et auvent dépassent à l'avant
		rotY = 0,
		solid = { Pierre = true, Noir = true, Verre = true, Or = true },
	},
	ClubStadium = {
		size = Vector3.new(156.9, 27.2, 130.9),
		rotY = 0,
		solid = { Beton = true },
	},
	-- Les vitres restent traversables pour qu'on puisse entrer par la porte.
	ClubShop = { size = Vector3.new(36.8, 19.5, 19.85), offset = Vector3.new(0, 0, -1.52), solid = { Pierre = true, Noir = true } },
	ClubAcademy = { size = Vector3.new(22.9, 21.5, 21.4), offset = Vector3.new(-0.05, 0, -1.3), solid = { Pierre = true, Noir = true } },
	ClubLockerRoom = { size = Vector3.new(36.8, 19.5, 23.4), offset = Vector3.new(0, 0, -1.3), solid = { Pierre = true, Noir = true } },
	CampusEsport = { size = Vector3.new(38.8, 21.5, 29.65), offset = Vector3.new(0, 0, -1.42), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	CampusMuseum = { size = Vector3.new(41.2, 16.9, 29.3), offset = Vector3.new(0, 0, -0.25), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	CampusPresident = { size = Vector3.new(36.15, 25.5, 28.4), offset = Vector3.new(0.68, 0, -1.8), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	CampusRecovery = { size = Vector3.new(34.8, 13.5, 18.5), offset = Vector3.new(0, 0, -1.85), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	CampusSports = { size = Vector3.new(26.8, 10.5, 13.0), offset = Vector3.new(0, 0, -1.1), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	CampusIndoor = { size = Vector3.new(42.8, 15.5, 43.2), offset = Vector3.new(0, 0, -0.2), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	CampusSecurity = { size = Vector3.new(28.8, 17.5, 21.0), offset = Vector3.new(0, 0, -1.1), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	CampusWorkshop = { size = Vector3.new(38.8, 15.8, 29.2), offset = Vector3.new(0, 0, -0.2), solid = { Pierre = true, Noir = true, Marbre = true, Metal = true } },
	ClubVip = { size = Vector3.new(27.8, 19.5, 20.4), offset = Vector3.new(0, 0, -1.8), solid = { Pierre = true, Noir = true, Marbre = true } },
} :: { [string]: Fit }

-- Numéro du modèle (nil si vide ou illisible).
function Models.Id(key: string): number?
	local value = Models.ASSET_IDS[key]
	if type(value) == "number" then
		return if value > 0 then math.floor(value) else nil
	end
	if type(value) ~= "string" then
		return nil
	end
	local digits = string.match(value, "(%d%d%d%d%d+)")
	return if digits then tonumber(digits) else nil
end

return Models
