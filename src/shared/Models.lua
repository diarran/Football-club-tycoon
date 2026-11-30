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
--   size   : X (largeur), Y (hauteur), Z (profondeur) de la boîte englobante
--   offset : décalage du centre de la boîte par rapport au point d'origine du bâtiment
--   rotY   : rotation en degrés si le modèle arrive tourné dans le mauvais sens
--   solid  : matériaux qui bloquent le joueur (les autres sont traversables :
--            un toit ou une façade ne doit pas fermer l'accès aux gradins)
export type Fit = { size: Vector3, offset: Vector3?, rotY: number?, solid: { [string]: boolean }? }
Models.FIT = {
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
