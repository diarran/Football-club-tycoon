--!strict
--[[
	CityProperties — biens achetés par les clubs dans les quartiers :

	  Villa du président (collines, un terrain par emplacement de club) :
	    niveau 1 : maison moderne à étage, garage, piscine, voiture du club devant ;
	    niveau 2 : étage plus grand avec toit-terrasse, garage double, grande piscine ;
	    niveau 3 : aile en plus, piscine à débordement, palmiers et fontaine.
	  Yacht du club (marina, un anneau par emplacement) : coque blanche, bande et
	    drapeau aux couleurs du club, nom du club à l'arrière.

	Chaque bien est un Model de premier niveau du Workspace (« Villa_<n> »,
	« Yacht_<n> ») : le client masque ses détails de loin. Reconstruit quand le
	club change de niveau ou de couleurs ; retiré quand le club quitte le serveur.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityConfig = require(Shared:WaitForChild("City"))
local CarModels = require(Shared:WaitForChild("CarModels"))
local World = script.Parent
local PartUtil = require(World:WaitForChild("PartUtil"))
local Props = require(World:WaitForChild("Props"))

local CityProperties = {}

local TRIM = PartUtil.TRIM
local GOLD = Color3.fromRGB(212, 175, 55)
local WHITE = Color3.fromRGB(240, 238, 232)
local STONE = Color3.fromRGB(176, 170, 160)
local WATER = Color3.fromRGB(60, 170, 210)

local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

-- Étage vitré posé sur le rez-de-chaussée : dalle, bandeau de fenêtres, toit plat bordé d'or.
local function upperFloor(m: Instance, o: CFrame, size: Vector3, pos: Vector3, wall: Color3)
	local w, h, d = size.X, size.Y, size.Z
	PartUtil.block(m, o, "Slab", v(w + 1, 0.6, d + 1), pos, TRIM, Enum.Material.Concrete)
	PartUtil.block(m, o, "UpperWalls", v(w, h, d), pos + v(0, 0.6, 0), wall, Enum.Material.Plaster)
	PartUtil.box(m, o, "UpperGlass", v(w - 2, h - 2.4, 0.3), pos + v(0, 0.6 + h / 2, -d / 2 - 0.1), PartUtil.GLASS, Enum.Material.Glass, {
		transparency = 0.2,
		reflectance = 0.25,
	})
	for i = -2, 2 do
		PartUtil.detail(PartUtil.box(m, o, "Mullion", v(0.3, h - 2.4, 0.4), pos + v(i * (w - 2) / 5, 0.6 + h / 2, -d / 2 - 0.2), TRIM, Enum.Material.Metal, { canCollide = false }))
	end
	PartUtil.block(m, o, "UpperRoof", v(w + 1.6, 0.8, d + 1.6), pos + v(0, 0.6 + h, 0), TRIM, Enum.Material.Concrete)
	PartUtil.detail(PartUtil.block(m, o, "RoofTrim", v(w + 1.75, 0.3, d + 1.75), pos + v(0, 0.6 + h + 0.25, 0), GOLD, Enum.Material.Metal, { canCollide = false }))
end

local function pool(m: Instance, o: CFrame, size: Vector2, pos: Vector3)
	PartUtil.block(m, o, "PoolEdge", v(size.X + 3, 0.5, size.Y + 3), pos, STONE, Enum.Material.Limestone)
	PartUtil.block(m, o, "PoolWater", v(size.X, 0.15, size.Y), pos + v(0, 0.45, 0), WATER, Enum.Material.Glass, {
		transparency = 0.15,
		reflectance = 0.3,
		canCollide = false,
		castShadow = false,
	})
	for _, sx in { -1, 1 } do
		PartUtil.detail(PartUtil.block(m, o, "Lounger", v(2, 0.6, 5), pos + v(sx * (size.X / 2 - 2), 0.5, size.Y / 2 + 4), WHITE, Enum.Material.Fabric))
	end
end

-- Garage : `doors` portes de couleur club, voiture du club garée devant.
local function garage(m: Instance, o: CFrame, x: number, z: number, doors: number, primary: Color3, secondary: Color3)
	local w = 11 * doors + 2
	PartUtil.block(m, o, "Garage", v(w, 8, 14), v(x, 0, z), WHITE, Enum.Material.Plaster)
	PartUtil.block(m, o, "GarageRoof", v(w + 1, 0.6, 15), v(x, 8, z), TRIM, Enum.Material.Concrete)
	for i = 1, doors do
		local dx = x - w / 2 + 1 + 11 * (i - 1) + 5.5
		PartUtil.box(m, o, "GarageDoor", v(9, 6.5, 0.3), v(dx, 3.3, z - 7.1), primary, Enum.Material.Metal)
		PartUtil.detail(PartUtil.box(m, o, "GarageDoorTrim", v(9.4, 0.3, 0.35), v(dx, 6.7, z - 7.15), secondary, Enum.Material.Metal, { canCollide = false }))
	end
	local car = CarModels.Build(if doors > 1 then "sport" else "coupe", primary, o * CFrame.new(x - w / 2 + 6.5, 0.25, z - 16), "VillaCar")
	car.Parent = m
end

function CityProperties.VillaName(slot: number): string
	return "Villa_" .. slot
end

function CityProperties.YachtName(slot: number): string
	return "Yacht_" .. slot
end

-- Construit la villa du club `slot` au niveau `level` (1 à 3).
-- decor = ids de City.VILLA_DECOR affichés (lumières, jacuzzi, statue, héliport).
function CityProperties.BuildVilla(parent: Instance, slot: number, level: number, primary: Color3, secondary: Color3, clubName: string?, decor: { string }?): Model?
	local lot = CityConfig.VILLA_LOTS[slot]
	if not lot or level < 1 then
		return nil
	end
	level = math.min(level, #CityConfig.VILLA_LEVELS)
	local m = PartUtil.model(nil, CityProperties.VillaName(slot), { Facility = "Villa", Slot = slot, Level = level })
	-- Façade (-Z local) tournée vers la rue des villas (sud, +Z du monde).
	local o = CFrame.new(CityConfig.ToWorld(v(lot.x, CityConfig.HILL.height, lot.z))) * CFrame.Angles(0, math.pi, 0)
	local s = lot.size

	-- Rez-de-chaussée vitré + étage décalé (porte-à-faux).
	local w = 26 + level * 4
	local d = 18 + level * 2
	PartUtil.shell(m, o * CFrame.new(4, 0, -2), v(w, 9, d), {
		wallColor = WHITE,
		wallMaterial = Enum.Material.Plaster,
		roofColor = TRIM,
		doorWidth = 5,
		glassFront = true,
		accent = GOLD,
		canopy = true,
		roofUnits = false,
	})
	local root = m:FindFirstChildWhichIsA("BasePart")
	if root then
		m.PrimaryPart = root
	end
	upperFloor(m, o, v(w - 4 + level * 2, 8, d - 2), v(4 + level, 9.4, -4), WHITE)
	if level >= 2 then
		-- Toit-terrasse : garde-corps vitré et pergola.
		local topY = 9.4 + 0.6 + 8 + 0.8
		PartUtil.detail(PartUtil.box(m, o, "RoofRail", v(w - 6, 1.4, 0.2), v(4 + level, topY + 0.7, -4 - (d - 2) / 2 + 0.3), PartUtil.GLASS, Enum.Material.Glass, {
			transparency = 0.4,
			canCollide = false,
		}))
		PartUtil.block(m, o, "Pergola", v(10, 0.4, 8), v(4 + level + w / 4, topY + 4, -4), TRIM, Enum.Material.Wood)
		for _, sx in { -1, 1 } do
			PartUtil.detail(PartUtil.block(m, o, "PergolaPost", v(0.4, 4, 0.4), v(4 + level + w / 4 + sx * 4.6, topY, -4 - 3.6), TRIM, Enum.Material.Metal))
		end
	end
	if level >= 3 then
		-- Aile vitrée côté jardin et bassin avec fontaine.
		PartUtil.shell(m, o * CFrame.new(w / 2 + 14, 0, 6), v(18, 8, 16), {
			wallColor = Color3.fromRGB(30, 30, 34),
			wallMaterial = Enum.Material.Basalt,
			roofColor = TRIM,
			doorWidth = 4,
			glassFront = true,
			accent = GOLD,
			roofUnits = false,
		})
		PartUtil.cylinder(m, o, "FountainBasin", 9, 0.8, v(-10, 0, -s / 2 + 20), STONE, Enum.Material.Limestone)
		PartUtil.detail(PartUtil.cylinder(m, o, "FountainWater", 8, 0.2, v(-10, 0.7, -s / 2 + 20), WATER, Enum.Material.Glass, { canCollide = false }))
		PartUtil.detail(PartUtil.ball(m, o, "FountainBall", 2.4, v(-10, 2.6, -s / 2 + 20), GOLD, Enum.Material.Metal))
		for _, p in { { -36, 24 }, { 36, 30 }, { -36, -6 } } do
			Props.tree(m, o, p[1], p[2], 1.2)
		end
	end

	-- Piscine à l'arrière (jardin), plus grande à chaque niveau.
	pool(m, o, Vector2.new(14 + level * 5, 7 + level), v(2, 0, d / 2 + 10))
	-- Garage côté allée (allée du terrain : x monde = lot.x + s/2 - 10 => x local négatif).
	garage(m, o, -s / 2 + 10 + (if level > 1 then 6 else 0), -s / 2 + 18, if level > 1 then 2 else 1, primary, secondary)
	-- Mât aux couleurs du club et plaque au nom du club.
	Props.flag(m, o, s / 2 - 8, -s / 2 + 8, primary, 0)
	local plate = PartUtil.box(m, o, "NamePlate", v(8, 1.6, 0.3), v(s / 2 - 16, 1.6, -s / 2 + 1), TRIM, Enum.Material.Granite, { canCollide = false })
	PartUtil.label(plate, Enum.NormalId.Front, clubName or "", GOLD)
	PartUtil.block(m, o, "NamePost", v(8.4, 0.8, 0.6), v(s / 2 - 16, 0, -s / 2 + 1), STONE, Enum.Material.Limestone)

	CityProperties.VillaDecor(m, o, s, level, primary, decor or {})

	PartUtil.optimize(m)
	m.Parent = parent
	return m
end

-- Décorations achetées à l'agence (City.VILLA_DECOR). Peu de Parts, petites pièces = détail.
function CityProperties.VillaDecor(m: Instance, o: CFrame, s: number, level: number, primary: Color3, decor: { string })
	local shown = {}
	for _, id in decor do
		shown[id] = true
	end
	if shown.lights then
		-- Bornes lumineuses le long de l'allée et du jardin.
		-- Points choisis pour éviter le garage, l'aile du niveau 3 et les arbres.
		for _, p in { { -40, -10 }, { -40, 4 }, { -40, 14 }, { 39, -30 }, { 39, -16 }, { 39, 22 } } do
			PartUtil.detail(PartUtil.cylinder(m, o, "GardenLightPost", 0.5, 3, v(p[1], 0, p[2]), TRIM, Enum.Material.Metal, { canCollide = false }))
			local bulb = PartUtil.ball(m, o, "GardenLight", 1, v(p[1], 3.3, p[2]), Color3.fromRGB(255, 226, 160), Enum.Material.Neon)
			bulb.CanCollide = false
			PartUtil.detail(bulb)
		end
	end
	if shown.jacuzzi then
		local pos = v(-s / 2 + 14, 0, s / 2 - 12) -- coin du jardin, côté garage
		PartUtil.cylinder(m, o, "JacuzziRim", 8, 1.6, pos, STONE, Enum.Material.Marble)
		PartUtil.detail(PartUtil.cylinder(m, o, "JacuzziWater", 7, 0.2, pos + v(0, 1.5, 0), Color3.fromRGB(90, 210, 230), Enum.Material.Neon, { canCollide = false }))
	end
	if shown.statue then
		-- Statue dorée du président sur un socle, face à la rue.
		local pos = v(s / 2 - 14, 0, -s / 2 + 22)
		PartUtil.block(m, o, "StatuePlinth", v(4, 2.4, 4), pos, STONE, Enum.Material.Marble)
		PartUtil.block(m, o, "StatueBody", v(1.6, 4, 1.2), pos + v(0, 2.4, 0), GOLD, Enum.Material.Metal, { canCollide = false })
		PartUtil.detail(PartUtil.ball(m, o, "StatueHead", 1.3, pos + v(0, 7.1, 0), GOLD, Enum.Material.Metal))
		PartUtil.detail(PartUtil.ball(m, o, "StatueBall", 1.6, pos + v(1.4, 3.2, -0.6), Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic))
	end
	if shown.helipad and level >= 2 then
		-- Héliport sur le jardin : dalle, cercle et « H » aux couleurs du club.
		local pos = v(s / 2 - 18, 0, s / 2 - 7) -- fond du jardin, à côté de la piscine
		PartUtil.cylinder(m, o, "Helipad", 14, 0.4, pos, Color3.fromRGB(46, 48, 54), Enum.Material.Asphalt)
		PartUtil.detail(PartUtil.cylinder(m, o, "HelipadRing", 12, 0.1, pos + v(0, 0.4, 0), primary, Enum.Material.Neon, { canCollide = false }))
		PartUtil.detail(PartUtil.cylinder(m, o, "HelipadInner", 11, 0.12, pos + v(0, 0.42, 0), Color3.fromRGB(46, 48, 54), Enum.Material.Asphalt, { canCollide = false }))
		for _, sx in { -1, 1 } do
			PartUtil.detail(PartUtil.block(m, o, "HelipadH", v(0.8, 0.1, 5), pos + v(sx * 1.8, 0.5, 0), Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic, { canCollide = false }))
		end
		PartUtil.detail(PartUtil.block(m, o, "HelipadH", v(3, 0.1, 0.8), pos + v(0, 0.5, 0), Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic, { canCollide = false }))
	end
end

-- Construit le yacht du club `slot` à son anneau de la marina.
-- skin = coque choisie (City.STYLE.yacht) ; nil = coque blanche classique.
function CityProperties.BuildYacht(parent: Instance, slot: number, primary: Color3, secondary: Color3, clubName: string?, skin: any?): Model?
	local mooring = CityConfig.MOORINGS[slot]
	if not mooring then
		return nil
	end
	local m = PartUtil.model(nil, CityProperties.YachtName(slot), { Facility = "Yacht", Slot = slot })
	-- Proue vers le large (sud, +Z du monde) : la face -Z locale regarde la mer.
	local o = CFrame.new(CityConfig.ToWorld(v(mooring.x, -1.2, mooring.z))) * CFrame.Angles(0, math.pi, 0)
	local hullColor, stripeColor = WHITE, primary
	if skin and skin.club then
		hullColor, stripeColor = primary, secondary
	elseif skin and skin.hull then
		hullColor, stripeColor = skin.hull, skin.stripe or primary
	end
	m:SetAttribute("Skin", skin and skin.id or "classic")
	local hull = PartUtil.block(m, o, "Hull", v(9, 3.4, 26), v(0, 0, 2), hullColor, Enum.Material.SmoothPlastic, { reflectance = 0.05 })
	m.PrimaryPart = hull
	PartUtil.box(m, o, "Bow", v(9, 3.4, 8), v(0, 1.7, -15), hullColor, Enum.Material.SmoothPlastic, {
		className = "WedgePart",
	})
	PartUtil.detail(PartUtil.box(m, o, "HullStripe", v(9.15, 0.7, 26), v(0, 2.2, 2), stripeColor, Enum.Material.SmoothPlastic, { canCollide = false }))
	PartUtil.block(m, o, "Deck", v(8.4, 0.3, 30), v(0, 3.4, -1), Color3.fromRGB(170, 128, 86), Enum.Material.WoodPlanks)
	-- Deux ponts de cabine vitrés, le second plus court.
	PartUtil.block(m, o, "Cabin", v(7, 3, 14), v(0, 3.7, 3), WHITE, Enum.Material.SmoothPlastic)
	PartUtil.box(m, o, "CabinGlass", v(7.1, 1.4, 12), v(0, 5.4, 3), Color3.fromRGB(30, 38, 48), Enum.Material.Glass, { reflectance = 0.3, canCollide = false })
	PartUtil.block(m, o, "Flybridge", v(6, 2.4, 8), v(0, 6.7, 4), WHITE, Enum.Material.SmoothPlastic)
	PartUtil.box(m, o, "FlyGlass", v(6.1, 1, 6), v(0, 8, 4), Color3.fromRGB(30, 38, 48), Enum.Material.Glass, { reflectance = 0.3, canCollide = false })
	PartUtil.detail(PartUtil.block(m, o, "Radar", v(3, 0.3, 0.6), v(0, 9.6, 5), GOLD, Enum.Material.Metal, { canCollide = false }))
	PartUtil.detail(PartUtil.cylinder(m, o, "RadarMast", 0.3, 1.6, v(0, 9.1, 5), TRIM, Enum.Material.Metal, { canCollide = false }))
	-- Pavillon du club à l'arrière, nom du club sur le tableau arrière.
	PartUtil.detail(PartUtil.cylinder(m, o, "FlagStaff", 0.2, 5, v(0, 3.7, 14.4), TRIM, Enum.Material.Metal, { canCollide = false }))
	PartUtil.detail(PartUtil.block(m, o, "Ensign", v(0.08, 1.8, 2.6), v(0, 7, 15.6), secondary, Enum.Material.Fabric, { canCollide = false }))
	local stern = PartUtil.box(m, o, "Stern", v(8, 1.4, 0.2), v(0, 1.9, 15.1), WHITE, Enum.Material.SmoothPlastic, { canCollide = false })
	PartUtil.label(stern, Enum.NormalId.Back, clubName or "", primary)
	PartUtil.optimize(m)
	m.Parent = parent
	return m
end

return CityProperties
