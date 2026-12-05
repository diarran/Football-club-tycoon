--[[
	UnlockPads
	Boutons de déblocage au sol, comme dans un vrai tycoon : un carré de
	couleur posé devant chaque chose à acheter, avec son prix au-dessus.
	Le joueur marche dessus : s'il a assez de FC Coins, l'achat part.

	- Une seule proposition par chose : le niveau SUIVANT de chaque
	  installation du stade, la prochaine parcelle du mode Création,
	  le prochain bâtiment à construire sur une parcelle libre, le niveau
	  suivant de chaque bâtiment déjà construit.
	- Ordre conseillé = du moins cher au plus cher. Seuls les VISIBLE
	  premiers sont posés au sol : de nouveaux boutons apparaissent au fur
	  et à mesure que le club grandit.
	- Le premier de la liste est « la prochaine amélioration » : la flèche
	  guide (PadController) et l'aide du jeu pointent vers lui.

	Tout est calculé à partir de l'instantané du profil (client) : le
	serveur ne change pas. Un bouton envoie la MÊME demande que les
	boutons de l'onglet Stade / Création (RequestUpgrade, RequestCampus) ;
	le serveur revérifie le prix, la division et le solde.

	Positions : coordonnées locales du terrain du club (WorldConfig), sur
	de l'herbe ou une allée libre, jamais sous un bâtiment (test 50).
	Textes : clés « pads.* » de Locale.
]]

local Buildings = require(script.Parent.Buildings)
local Campus = require(script.Parent.Campus)
local WorldConfig = require(script.Parent.WorldConfig)

local UnlockPads = {}

UnlockPads.VISIBLE = 3 -- boutons posés au sol en même temps
UnlockPads.SIZE = 6 -- côté du carré (studs)
UnlockPads.TRIGGER = 3.6 -- demi-côté de la zone qui déclenche l'achat (un peu plus large que le carré)
UnlockPads.RETRY_SECONDS = 2 -- délai avant de pouvoir redéclencher le même bouton
UnlockPads.GUIDE_RANGE = 600 -- au-delà (ville, quartiers…), pas de flèche

-- Emplacement du bouton de chaque installation du stade (x, z locaux).
-- Devant la façade (allée d'entrée, z = -91) ou le long de l'allée
-- latérale côté stade (x = 43, entre les tribunes et l'allée x = 50).
UnlockPads.FACILITY_SPOTS = {
	Pitch = Vector2.new(43, -44),
	Stands = Vector2.new(43, -30),
	LockerRoom = Vector2.new(43, -18),
	Training = Vector2.new(43, 24),
	Offices = Vector2.new(95, -91),
	VIP = Vector2.new(40, -91),
	Shop = Vector2.new(-50, -91),
	Academy = Vector2.new(-118, -91),
}

-- Ordre d'affichage quand deux prix sont égaux.
local KIND_ORDER = { building = 1, parcel = 2, campusBuild = 3, campusUpgrade = 4 }

-- Centre d'une parcelle du mode Création (x, z locaux).
function UnlockPads.ParcelSpot(index: number): Vector2
	local p = WorldConfig.PARCELS[index]
	return Vector2.new(p.x, p.z)
end

-- Bouton d'amélioration d'un bâtiment du campus : dans l'allée devant la
-- parcelle (le bâtiment occupe le centre).
function UnlockPads.CampusUpgradeSpot(index: number): Vector2
	local p = WorldConfig.PARCELS[index]
	return Vector2.new(p.x, p.z - WorldConfig.PARCEL_SIZE.Y / 2 - 3)
end

local function divisionOf(profile): string?
	return type(profile.club) == "table" and profile.club.division or nil
end

-- Toutes les propositions possibles, dans l'ordre conseillé.
-- Chaque entrée : { key, kind, id, parcel?, level, cost, spot }.
function UnlockPads.Candidates(profile)
	local list = {}
	if type(profile) ~= "table" then
		return list
	end
	-- Copie : l'instantané reçu du serveur n'est jamais modifié.
	local campus = Campus.Sanitize(if type(profile.campus) == "table" then table.clone(profile.campus) else nil)
	local division = divisionOf(profile)
	local levels = type(profile.buildings) == "table" and profile.buildings or {}

	-- Installations du stade : niveau suivant (avec la remise de l'atelier technique).
	for _, def in Buildings.List() do
		local level = tonumber(levels[def.id]) or 1
		local cost = Buildings.GetUpgradeCost(def.id, level)
		local spot = UnlockPads.FACILITY_SPOTS[def.id]
		if cost and spot then
			table.insert(list, {
				key = "building:" .. def.id,
				kind = "building",
				id = def.id,
				level = level + 1,
				cost = Campus.DiscountedCost(campus, cost),
				spot = spot,
				order = def.order,
			})
		end
	end

	-- Mode Création : prochaine parcelle (dans l'ordre de la grille).
	for index, rule in Campus.Parcels do
		if not Campus.HasParcel(campus, index) then
			if Campus.DivisionAllows(division, rule.division) then
				table.insert(list, {
					key = "parcel:" .. index,
					kind = "parcel",
					id = "parcel",
					parcel = index,
					level = 1,
					cost = rule.cost,
					spot = UnlockPads.ParcelSpot(index),
					order = index,
				})
			end
			break
		end
	end

	-- Prochain bâtiment à construire, sur la première parcelle libre.
	local freeParcel = nil
	for index in Campus.Parcels do
		if Campus.HasParcel(campus, index) and not Campus.BuildingOn(campus, index) then
			freeParcel = index
			break
		end
	end
	if freeParcel then
		for _, def in Campus.List() do
			if not campus.placed[def.id] and Campus.DivisionAllows(division, def.division) then
				table.insert(list, {
					key = "campusBuild:" .. def.id,
					kind = "campusBuild",
					id = def.id,
					parcel = freeParcel,
					level = 1,
					cost = def.levels[1].cost,
					spot = UnlockPads.ParcelSpot(freeParcel),
					order = def.order,
				})
				break
			end
		end
	end

	-- Bâtiments du campus déjà construits : niveau suivant.
	for id, entry in campus.placed do
		local cost = Campus.NextCost(campus, id)
		local def = Campus.Get(id)
		if cost and def and Campus.Parcels[entry.parcel] then
			table.insert(list, {
				key = "campusUpgrade:" .. id,
				kind = "campusUpgrade",
				id = id,
				parcel = entry.parcel,
				level = (tonumber(entry.level) or 1) + 1,
				cost = cost,
				spot = UnlockPads.CampusUpgradeSpot(entry.parcel),
				order = def.order,
			})
		end
	end

	table.sort(list, function(a, b)
		if a.cost ~= b.cost then
			return a.cost < b.cost
		end
		if a.kind ~= b.kind then
			return KIND_ORDER[a.kind] < KIND_ORDER[b.kind]
		end
		return a.order < b.order
	end)
	return list
end

-- Boutons posés au sol (les VISIBLE premiers de l'ordre conseillé).
function UnlockPads.Visible(profile)
	local all = UnlockPads.Candidates(profile)
	local shown = {}
	for i = 1, math.min(UnlockPads.VISIBLE, #all) do
		shown[i] = all[i]
	end
	return shown
end

-- Prochaine amélioration conseillée (ou nil quand tout est au maximum).
function UnlockPads.Next(profile)
	return UnlockPads.Candidates(profile)[1]
end

function UnlockPads.Affordable(profile, pad): boolean
	if type(profile) ~= "table" or type(pad) ~= "table" then
		return false
	end
	return profile.adminUnlimited == true or (tonumber(profile.coins) or 0) >= pad.cost
end

-- Demande à envoyer au serveur : nom du RemoteEvent puis arguments
-- (exactement ceux des boutons de l'onglet Stade / Création).
function UnlockPads.Request(pad)
	if pad.kind == "building" then
		return "RequestUpgrade", { pad.id }
	elseif pad.kind == "parcel" then
		return "RequestCampus", { "unlock", pad.parcel }
	elseif pad.kind == "campusBuild" then
		return "RequestCampus", { "build", pad.id, pad.parcel, 0 }
	else
		return "RequestCampus", { "upgrade", pad.id }
	end
end

-- Clé Locale et paramètres du titre affiché au-dessus du bouton.
-- nameOf(kind, id) renvoie le nom traduit (bâtiment du stade ou du campus).
function UnlockPads.TitleKey(pad): string
	if pad.kind == "parcel" then
		return "pads.parcel"
	elseif pad.kind == "campusBuild" then
		return "pads.build"
	end
	return "pads.level"
end

-- Clé Locale du nom de la chose (nil pour une parcelle).
function UnlockPads.NameKey(pad): string?
	if pad.kind == "building" then
		return "building." .. pad.id .. ".label"
	elseif pad.kind == "campusBuild" or pad.kind == "campusUpgrade" then
		return "campus." .. pad.id .. ".label"
	end
	return nil
end

-- Position monde du centre du bouton (au ras du sol) sur le terrain slot.
function UnlockPads.WorldPosition(slot: number, pad): Vector3
	local cf = WorldConfig.getPlotCFrame(slot) * CFrame.new(pad.spot.X, WorldConfig.PLOT_GROUND_TOP + 0.15, pad.spot.Y)
	return cf.Position
end

return UnlockPads
