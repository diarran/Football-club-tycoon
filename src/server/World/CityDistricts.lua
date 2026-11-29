--!strict
--[[
	CityDistricts — quartiers autour du centre-ville (décor fixe, construit une fois) :

	  « CityHills » (nord) : collines des villas. Pente herbeuse, route qui monte
	    dans le prolongement du boulevard, plateau avec 6 terrains de villa (un par
	    club), rue des villas, conifères, agence immobilière au pied de la colline.
	  « CityCoast » (sud) : route côtière, zone tuning (garage + station-service),
	    promenade avec palmiers, plage, restaurants, mer, deux pontons et la
	    capitainerie de la marina.

	Les villas et les yachts des clubs sont construits à part (CityProperties),
	selon ce que chaque club a acheté. Chaque quartier est un Model de premier
	niveau du Workspace : le client masque ses détails quand on est loin.
	Plan : ReplicatedStorage.Shared.City (HILL, COAST, VILLA_LOTS, MOORINGS…).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityConfig = require(Shared:WaitForChild("City"))
local WorldConfig = require(Shared:WaitForChild("WorldConfig"))
local World = script.Parent
local PartUtil = require(World:WaitForChild("PartUtil"))
local Props = require(World:WaitForChild("Props"))
local CityBuildings = require(World:WaitForChild("CityBuildings"))

local CityDistricts = {}

local C = WorldConfig.COLORS
local TRIM = PartUtil.TRIM
local GOLD = C.Gold
local GRASS = Color3.fromRGB(84, 128, 62)
local SAND = Color3.fromRGB(226, 206, 160)
local WET_SAND = Color3.fromRGB(190, 170, 128)
local SEA = Color3.fromRGB(40, 120, 160)
local DECK = Color3.fromRGB(150, 112, 74)
local SIDEWALK = Color3.fromRGB(196, 192, 184)

local HALF_X = CityConfig.SIZE.X / 2

local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

local function road(parent: Instance, origin: CFrame, size: Vector2, center: Vector3)
	return PartUtil.block(parent, origin, "Road", v(size.X, 0.15, size.Y), center, C.Asphalt, Enum.Material.Asphalt, { castShadow = false })
end

-- Palmier : tronc légèrement penché, couronne de 4 palmes plates (détails) et une boule.
local function palm(parent: Instance, origin: CFrame, x: number, z: number, lean: number)
	local m = PartUtil.model(parent, "Palm")
	local o = origin * CFrame.new(x, 0, z)
	PartUtil.box(m, o, "Trunk", v(1.1, 12, 1.1), v(lean * 0.6, 6, 0), Color3.fromRGB(130, 100, 70), Enum.Material.Wood, { rotZ = -lean * 6 })
	local top = v(lean * 1.2, 12, 0)
	PartUtil.ball(m, o, "Crown", 2.2, top, Color3.fromRGB(70, 110, 50), Enum.Material.LeafyGrass)
	for i = 0, 3 do
		PartUtil.detail(PartUtil.box(m, o, "Frond", v(7, 0.2, 1.6), top + v(math.cos(i * math.pi / 2) * 3, -0.6, math.sin(i * math.pi / 2) * 3), Color3.fromRGB(64, 128, 54), Enum.Material.LeafyGrass, {
			canCollide = false,
			rotY = i * 90,
			rotZ = -14,
		}))
	end
	return m
end

--------------------------------------------------------------------------------
-- Collines des villas (nord)
--------------------------------------------------------------------------------

local function buildHills(parent: Instance, origin: CFrame): Model
	local hill = CityConfig.HILL
	local m = PartUtil.model(nil, "CityHills", { Facility = "CityHills" })
	local depth = math.abs(hill.z2 - hill.z1) + 10
	local ground = PartUtil.box(m, origin, "Ground", v(CityConfig.SIZE.X, 2, depth), v(0, -0.95, (hill.z1 + hill.z2) / 2 - 5), GRASS, Enum.Material.Grass)
	m.PrimaryPart = ground

	-- Pente : un grand coin d'herbe du pied de la colline jusqu'au plateau.
	local slopeLen = math.abs(hill.plateau - hill.z1)
	PartUtil.box(m, origin, "Slope", v(CityConfig.SIZE.X, hill.height, slopeLen), v(0, hill.height / 2, (hill.z1 + hill.plateau) / 2), GRASS, Enum.Material.Grass, {
		className = "WedgePart",
		rotY = 180,
	})
	local plateauLen = math.abs(hill.z2 - hill.plateau)
	PartUtil.block(m, origin, "Plateau", v(CityConfig.SIZE.X, hill.height, plateauLen), v(0, 0, (hill.plateau + hill.z2) / 2), GRASS, Enum.Material.Grass)
	-- Rochers sur la pente (relief) et bordure de pierre en haut.
	for i, x in { -260, -170, 150, 240, -60, 300 } do
		PartUtil.ball(m, origin, "Rock", 6 + (i % 3) * 2, v(x, hill.height * 0.35, hill.z1 - slopeLen * 0.4 - (i % 2) * 18), Color3.fromRGB(120, 116, 108), Enum.Material.Slate)
	end

	-- Conifères plantés sur la pente, de chaque côté de la route.
	for i = 0, 9 do
		local x = (if i % 2 == 0 then -1 else 1) * (40 + (i // 2) * 52)
		local z = hill.z1 - slopeLen * (0.3 + 0.12 * (i % 3))
		local y = hill.height * (hill.z1 - z) / slopeLen
		Props.conifer(m, origin * CFrame.new(0, y - 0.5, 0), x, z, 1.1)
	end

	-- Route qui monte (posée sur la pente) puis avenue du plateau.
	local roads = PartUtil.model(m, "Roads")
	local angle = math.deg(math.atan(hill.height / slopeLen))
	local rampLen = math.sqrt(slopeLen * slopeLen + hill.height * hill.height)
	PartUtil.box(roads, origin, "Road", v(hill.road, 0.4, rampLen + 1), v(0, hill.height / 2 + 0.25, (hill.z1 + hill.plateau) / 2), C.Asphalt, Enum.Material.Asphalt, {
		rotX = angle,
		castShadow = false,
	})
	road(roads, origin, Vector2.new(hill.road, 12), v(0, 0, hill.z1 + 6 - 12))
	local top = hill.height
	road(roads, origin, Vector2.new(hill.road, plateauLen - 30), v(0, top, (hill.plateau + hill.z2 + 30) / 2))
	-- Rue des villas (est-ouest) devant les terrains.
	local streetZ = CityConfig.VILLA_LOTS[1].z + CityConfig.VILLA_LOTS[1].size / 2 + 12
	road(roads, origin, Vector2.new(CityConfig.SIZE.X - 20, 16), v(0, top, streetZ))
	-- Garde-corps le long de la montée (détails).
	for _, side in { -1, 1 } do
		PartUtil.detail(PartUtil.box(roads, origin, "Guardrail", v(0.4, 1, rampLen), v(side * (hill.road / 2 + 0.6), hill.height / 2 + 1.1, (hill.z1 + hill.plateau) / 2), C.Metal, Enum.Material.Metal, {
			rotX = angle,
			canCollide = false,
		}))
	end

	-- Terrains : bordure, allée jusqu'à la rue, haies.
	for i, lot in CityConfig.VILLA_LOTS do
		local s = lot.size
		local lm = PartUtil.model(m, "VillaLotBase", { Lot = i })
		PartUtil.block(lm, origin, "LotPaving", v(s, 0.2, s), v(lot.x, top, lot.z), Color3.fromRGB(98, 146, 72), Enum.Material.Grass, { castShadow = false })
		PartUtil.block(lm, origin, "Driveway", v(8, 0.25, 14), v(lot.x + s / 2 - 10, top, lot.z + s / 2 + 3), Color3.fromRGB(176, 172, 164), Enum.Material.Pavement, { castShadow = false })
		local high = origin * CFrame.new(0, top, 0)
		Props.hedge(lm, high, Vector2.new(lot.x - s / 2, lot.z - s / 2), Vector2.new(lot.x + s / 2, lot.z - s / 2), 2)
		for _, sx in { -1, 1 } do
			Props.hedge(lm, high, Vector2.new(lot.x + sx * s / 2, lot.z - s / 2), Vector2.new(lot.x + sx * s / 2, lot.z + s / 2 - 4), 2)
		end
	end

	-- Conifères et lampadaires du plateau.
	local green = PartUtil.model(m, "Trees")
	for i = 0, 11 do
		local x = -300 + i * 54
		local tree = Props.conifer(green, origin * CFrame.new(0, top, 0), x, CityConfig.HILL.z2 + 14, 1.2)
		tree:SetAttribute("Hill", true)
	end
	for _, x in { -230, -130, 130, 230 } do
		Props.lamp(green, origin * CFrame.new(0, top, 0), x, streetZ + 10, 180)
	end

	-- Agence immobilière en haut de la montée, façade vers la route (ouest).
	local place = CityConfig.PLACES.Realty
	local am = PartUtil.model(m, "Realty", { CityPlace = "Realty" })
	local o = CityBuildings.frame(origin * CFrame.new(0, top, 0), place.x, place.z, 90)
	PartUtil.shell(am, o, v(place.size.X, 9, place.size.Y), {
		wallColor = Color3.fromRGB(236, 232, 222),
		wallMaterial = Enum.Material.Plaster,
		roofColor = TRIM,
		doorWidth = 5,
		glassFront = true,
		accent = GOLD,
		canopy = true,
		roofUnits = false,
	})
	CityBuildings.sign(am, o, "city.realty.sign", Vector2.new(22, 2.2), v(0, 10.8, -place.size.Y / 2 + 0.3))
	CityBuildings.counter(am, o, v(0, 0.4, -place.size.Y / 2 + 4), "realty")

	PartUtil.optimize(m) -- décor fixe : allègement téléphone
	m.Parent = parent
	return m
end

--------------------------------------------------------------------------------
-- Bord de mer (sud) : route côtière, tuning, station, plage, marina
--------------------------------------------------------------------------------

local function tuningGarage(parent: Instance, origin: CFrame)
	local place = CityConfig.PLACES.Tuning
	local m = PartUtil.model(parent, "TuningGarage", { CityPlace = "Tuning" })
	local o = CityBuildings.frame(origin, place.x, place.z, 0) -- façade vers la route (nord)
	local w, d, h = place.size.X, place.size.Y, 12
	PartUtil.shell(m, o, v(w, h, d), {
		wallColor = C.Charcoal,
		wallMaterial = Enum.Material.CorrodedMetal,
		roofColor = TRIM,
		doorWidth = 16,
		doorHeight = 9,
		accent = Color3.fromRGB(220, 40, 40),
		roofUnits = false,
	})
	CityBuildings.sign(m, o, "city.tuning.sign", Vector2.new(30, 3), v(0, h + 2.2, -d / 2 + 0.3), Color3.fromRGB(255, 70, 60))
	-- Pont élévateur avec une voiture, établis, pneus empilés, néons.
	PartUtil.block(m, o, "Lift", v(6, 3, 12), v(-10, 0.4, 2), Color3.fromRGB(200, 40, 40), Enum.Material.Metal)
	CityBuildings.displayCar(m, o, CityConfig.CARS[5], v(-10, 3.4, 2), 0, Color3.fromRGB(240, 200, 40))
	CityBuildings.displayCar(m, o, CityConfig.CARS[3], v(12, 0.4, 4), 15, Color3.fromRGB(30, 70, 170))
	for i = 0, 2 do
		PartUtil.detail(PartUtil.cylinder(m, o, "Tyres", 2.4, 0.9, v(w / 2 - 4, 0.4 + i * 0.9, d / 2 - 4), Color3.fromRGB(24, 24, 26), Enum.Material.Rubber))
	end
	PartUtil.block(m, o, "Workbench", v(10, 3, 2), v(0, 0.4, d / 2 - 2), TRIM, Enum.Material.Metal)
	PartUtil.detail(PartUtil.box(m, o, "NeonStrip", v(w - 4, 0.3, 0.3), v(0, h - 1, -d / 2 + 0.7), Color3.fromRGB(255, 50, 60), Enum.Material.Neon, { canCollide = false }))
	PartUtil.block(m, o, "Apron", v(w, 0.12, 16), v(0, 0, -d / 2 - 8), C.Asphalt, Enum.Material.Asphalt, { castShadow = false })
	CityBuildings.counter(m, o, v(0, 0.4, -d / 2 + 5), "tuning")
end

local function petrolStation(parent: Instance, origin: CFrame)
	local place = CityConfig.PLACES.Station
	local m = PartUtil.model(parent, "PetrolStation", { CityPlace = "Station" })
	local o = CityBuildings.frame(origin, place.x, place.z, 0)
	local w, d = place.size.X, place.size.Y
	PartUtil.block(m, o, "Forecourt", v(w + 10, 0.14, d + 16), v(0, 0, -6), Color3.fromRGB(170, 168, 162), Enum.Material.Concrete, { castShadow = false })
	-- Auvent sur 4 poteaux, bandeau doré lumineux.
	PartUtil.block(m, o, "Canopy", v(w, 1.4, 18), v(0, 9, -10), C.Charcoal, Enum.Material.Metal)
	PartUtil.detail(PartUtil.box(m, o, "CanopyGlow", v(w + 0.2, 0.4, 18.2), v(0, 9.2, -10), GOLD, Enum.Material.Neon, { canCollide = false }))
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			PartUtil.block(m, o, "CanopyPost", v(1, 9, 1), v(sx * (w / 2 - 3), 0.14, -10 + sz * 6), TRIM, Enum.Material.Metal)
		end
	end
	-- Îlots de pompes.
	for i, x in { -10, 10 } do
		PartUtil.block(m, o, "PumpIsland", v(3, 0.5, 9), v(x, 0.14, -10), Color3.fromRGB(200, 196, 188), Enum.Material.Concrete)
		local pump = PartUtil.block(m, o, "Pump", v(1.6, 4.2, 2.4), v(x, 0.64, -10), Color3.fromRGB(30, 30, 34), Enum.Material.Metal)
		PartUtil.detail(PartUtil.box(m, o, "PumpScreen", v(1.7, 0.8, 1.2), v(x, 4, -10), Color3.fromRGB(80, 200, 120), Enum.Material.Neon, { canCollide = false }))
		pump:SetAttribute("PumpIndex", i)
	end
	-- Boutique de la station au fond.
	PartUtil.shell(m, o * CFrame.new(0, 0, 8), v(w - 10, 8, 12), {
		wallColor = Color3.fromRGB(236, 232, 222),
		wallMaterial = Enum.Material.Plaster,
		roofColor = TRIM,
		doorWidth = 4,
		glassFront = true,
		roofUnits = false,
	})
	CityBuildings.sign(m, o, "city.station.sign", Vector2.new(18, 2.4), v(0, 11.6, -10 - 9.1))
	-- Totem des prix.
	PartUtil.block(m, o, "PriceTotem", v(3, 12, 1), v(w / 2 + 3, 0.14, -24), TRIM, Enum.Material.Metal)
	local panel = PartUtil.box(m, o, "PricePanel", v(2.6, 3, 0.2), v(w / 2 + 3, 10, -24.6), C.SignBack, Enum.Material.SmoothPlastic, { canCollide = false })
	PartUtil.label(panel, Enum.NormalId.Front, "city.station.short", GOLD)
	CityBuildings.counter(m, o, v(0, 0.14, -10), "fuel")
end

-- Yacht de décor (non attribué) au bout des pontons.
local function decorYacht(parent: Instance, origin: CFrame, x: number, z: number)
	local m = PartUtil.model(parent, "DecorYacht")
	local o = origin * CFrame.new(x, -0.6, z)
	PartUtil.block(m, o, "Hull", v(7, 2.6, 22), v(0, 0, 0), Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic)
	PartUtil.block(m, o, "Deck", v(5.6, 2, 10), v(0, 2.6, 2), Color3.fromRGB(40, 50, 60), Enum.Material.Glass)
	PartUtil.cylinder(m, o, "Mast", 0.4, 14, v(0, 4.6, -2), Color3.fromRGB(220, 220, 220), Enum.Material.Metal)
	return m
end

local function buildCoast(parent: Instance, origin: CFrame): Model
	local coast = CityConfig.COAST
	local m = PartUtil.model(nil, "CityCoast", { Facility = "CityCoast" })
	local zStart = CityConfig.SIZE.Y / 2 -- 300 : bord sud du centre-ville
	local landDepth = coast.sea - zStart
	local ground = PartUtil.box(m, origin, "Ground", v(CityConfig.SIZE.X, 2, landDepth), v(0, -0.95, zStart + landDepth / 2), Color3.fromRGB(150, 148, 144), Enum.Material.Pavement)
	m.PrimaryPart = ground

	-- Route côtière + raccord avec le boulevard nord-sud.
	local roads = PartUtil.model(m, "Roads")
	road(roads, origin, Vector2.new(CityConfig.SIZE.X, coast.roadWidth), v(0, 0, coast.road))
	road(roads, origin, Vector2.new(CityConfig.BOULEVARD, coast.road - zStart), v(0, 0, (zStart + coast.road) / 2))
	local x = -HALF_X + 6
	while x + 7 < HALF_X - 6 do
		PartUtil.detail(PartUtil.block(roads, origin, "LaneMarking", v(7, 0.04, 0.45), v(x + 3.5, 0.15, coast.road), C.Line, Enum.Material.SmoothPlastic, { canCollide = false }))
		x += 16
	end
	PartUtil.block(roads, origin, "Sidewalk", v(CityConfig.SIZE.X, 0.3, 6), v(0, 0, coast.road + coast.roadWidth / 2 + 3), SIDEWALK, Enum.Material.Concrete, { castShadow = false })

	-- Zone tuning (ouest) : enrobé, garage et station-service.
	local lotW = coast.tuningEnd + HALF_X
	PartUtil.block(m, origin, "TuningLot", v(lotW, 0.12, coast.sea - coast.lot), v(-HALF_X + lotW / 2, 0, (coast.lot + coast.sea) / 2), Color3.fromRGB(70, 72, 78), Enum.Material.Asphalt, { castShadow = false })
	tuningGarage(m, origin)
	petrolStation(m, origin)
	-- Voitures préparées garées devant le garage (couleurs vives, jantes dorées).
	for i, def in { { CityConfig.CARS[6], -275, Color3.fromRGB(255, 120, 20) }, { CityConfig.CARS[4], -262, Color3.fromRGB(120, 40, 160) }, { CityConfig.CARS[5], -198, Color3.fromRGB(20, 160, 120) } } do
		local car = CityBuildings.displayCar(m, origin, def[1], v(def[2], 0.12, 362), 90, def[3])
		car.Name = "TunedCar"
		for _, part in car:GetChildren() do
			if part.Name == "Rim" and part:IsA("BasePart") then
				part.Color = GOLD
			end
		end
	end
	-- Muret le long de la mer côté tuning.
	PartUtil.block(m, origin, "SeaWall", v(lotW, 2, 1.5), v(-HALF_X + lotW / 2, 0, coast.sea - 1), Color3.fromRGB(176, 176, 172), Enum.Material.Concrete)

	-- Plage et promenade (est).
	local beachW = HALF_X - coast.tuningEnd
	local beachX = coast.tuningEnd + beachW / 2
	PartUtil.block(m, origin, "Promenade", v(beachW, 0.3, 14), v(beachX, 0, coast.lot + 7), Color3.fromRGB(214, 206, 190), Enum.Material.Pebble, { castShadow = false })
	PartUtil.block(m, origin, "Beach", v(beachW, 0.4, coast.sea - coast.lot - 14), v(beachX, 0, (coast.lot + 14 + coast.sea) / 2), SAND, Enum.Material.Sand, { castShadow = false })
	PartUtil.block(m, origin, "Shore", v(beachW, 0.3, 8), v(beachX, 0, coast.sea - 4), WET_SAND, Enum.Material.Sand, { castShadow = false })
	local palms = PartUtil.model(m, "Palms")
	local px = coast.tuningEnd + 12
	local i = 0
	while px < HALF_X - 8 do
		palm(palms, origin, px, coast.lot + 16, if i % 2 == 0 then 1 else -1)
		px += 34
		i += 1
	end
	-- Parasols et transats sur le sable (détails).
	for _, sx in { 20, 70, 200, 300 } do
		PartUtil.detail(PartUtil.cylinder(m, origin, "UmbrellaPole", 0.2, 4.6, v(sx, 0.4, coast.sea - 30), TRIM, Enum.Material.Metal, { canCollide = false }))
		PartUtil.detail(PartUtil.cylinder(m, origin, "Umbrella", 6, 0.3, v(sx, 5, coast.sea - 30), if sx % 20 == 0 then GOLD else Color3.fromRGB(200, 60, 60), Enum.Material.Fabric, { canCollide = false }))
		PartUtil.detail(PartUtil.block(m, origin, "Lounger", v(2, 0.6, 5), v(sx + 3, 0.4, coast.sea - 27), Color3.fromRGB(240, 240, 236), Enum.Material.Fabric))
	end

	-- Restaurants du bord de mer (terrasse côté plage) et capitainerie.
	for _, def in {
		{ key = "city.shop.seafood", x = 120, z = 375, awning = Color3.fromRGB(30, 90, 140), rotY = 180 },
		{ key = "city.shop.beachbar", x = 230, z = 375, awning = Color3.fromRGB(220, 150, 40), rotY = 180 },
	} do
		CityBuildings.shop(m, origin, def)
	end
	local place = CityConfig.PLACES.MarinaOffice
	local om = PartUtil.model(m, "MarinaOffice", { CityPlace = "Marina" })
	local o = CityBuildings.frame(origin, place.x, place.z, 0)
	PartUtil.shell(om, o, v(place.size.X, 8, place.size.Y), {
		wallColor = Color3.fromRGB(240, 240, 236),
		wallMaterial = Enum.Material.Plaster,
		roofColor = Color3.fromRGB(30, 60, 100),
		doorWidth = 5,
		glassFront = true,
		accent = Color3.fromRGB(30, 60, 100),
		canopy = true,
		roofUnits = false,
	})
	CityBuildings.sign(om, o, "city.marina.sign", Vector2.new(20, 2.2), v(0, 9.8, -place.size.Y / 2 + 0.3), Color3.fromRGB(255, 255, 255))
	PartUtil.cylinder(om, o, "Lighthouse", 4, 22, v(place.size.X / 2 + 5, 0, 4), Color3.fromRGB(240, 240, 236), Enum.Material.Plaster)
	PartUtil.cylinder(om, o, "LighthouseBand", 4.2, 3, v(place.size.X / 2 + 5, 12, 4), Color3.fromRGB(200, 40, 40), Enum.Material.Plaster)
	PartUtil.detail(PartUtil.cylinder(om, o, "Beacon", 3, 2, v(place.size.X / 2 + 5, 22, 4), PartUtil.WARM_LIGHT, Enum.Material.Neon, { canCollide = false }))
	CityBuildings.counter(om, o, v(0, 0.4, -place.size.Y / 2 + 4), "marina")

	-- Mer : surface d'eau juste au-dessus du sol (sans collision, on peut y marcher dans l'eau).
	local seaDepth = coast.z2 - coast.sea
	local water = PartUtil.box(m, origin, "Sea", v(CityConfig.SIZE.X, 0.6, seaDepth), v(0, -0.22, coast.sea + seaDepth / 2), SEA, Enum.Material.SmoothPlastic, {
		canCollide = false,
		reflectance = 0.2,
		castShadow = false,
	})
	-- Écume le long du rivage (détail).
	PartUtil.detail(PartUtil.box(m, origin, "Foam", v(CityConfig.SIZE.X, 0.62, 2), v(0, -0.21, coast.sea + 1), Color3.fromRGB(230, 240, 245), Enum.Material.SmoothPlastic, { canCollide = false, castShadow = false }))
	water.CanQuery = false

	-- Pontons en bois avec poteaux et bittes d'amarrage.
	for _, pierX in CityConfig.PIERS do
		local length = 170
		local pm = PartUtil.model(m, "Pier")
		PartUtil.block(pm, origin, "Deck", v(8, 0.6, length), v(pierX, 0.4, coast.sea - 15 + length / 2), DECK, Enum.Material.WoodPlanks)
		for k = 0, 6 do
			local z = coast.sea + k * 25
			for _, sx in { -1, 1 } do
				PartUtil.detail(PartUtil.cylinder(pm, origin, "Piling", 0.9, 2.6, v(pierX + sx * 4.3, -0.4, z), Color3.fromRGB(110, 84, 58), Enum.Material.Wood))
			end
		end
		PartUtil.detail(PartUtil.block(pm, origin, "PierLamp", v(0.4, 5, 0.4), v(pierX, 1, coast.sea + length - 22), TRIM, Enum.Material.Metal))
	end
	decorYacht(m, origin, CityConfig.PIERS[1] - 30, coast.sea + 150)
	decorYacht(m, origin, CityConfig.PIERS[2] + 32, coast.sea + 165)

	PartUtil.optimize(m) -- décor fixe : allègement téléphone
	m.Parent = parent
	return m
end

function CityDistricts.build(parent: Instance)
	if not parent:FindFirstChild("CityHills") then
		buildHills(parent, CFrame.new(CityConfig.ORIGIN))
	end
	if not parent:FindFirstChild("CityCoast") then
		buildCoast(parent, CFrame.new(CityConfig.ORIGIN))
	end
end

return CityDistricts
