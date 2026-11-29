-- Quartiers autour du centre-ville : collines des villas (villa du président
-- avec garage, 3 niveaux), bord de mer (plage, restaurants, marina et yacht du
-- club), zone tuning (jantes, turbo) et station-service (plein de super).
local S = H.boot(MODULES)
local City = mock.run(MODULES.City)
local CityService = mock.run(MODULES.CityService)

local p = H.join(1, "Testeur")
local data = S.PlayerDataService.GetData(p)

local function request(player, ...)
	H.advance(City.CAR_SPAWN_COOLDOWN + 1)
	H.fire(player, "RequestCity", ...)
	local message, kind = H.lastNotify(player)
	return kind == "success", message
end

local function find(root, name)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

local function count(root, predicate): number
	local n = 0
	for _, d in root:GetDescendants() do
		if predicate(d) then
			n += 1
		end
	end
	return n
end

local function giveCharacter(player, pos)
	local character = Instance.new("Model")
	character.Name = player.Name
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.CFrame = CFrame.new(pos)
	root.Parent = character
	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.Parent = character
	character.PivotTo = function(self, cf)
		root.CFrame = cf
	end
	character.Parent = workspace
	player.Character = character
	return character, root, humanoid
end

local hills = workspace:FindFirstChild("CityHills")
local coast = workspace:FindFirstChild("CityCoast")

H.test("collines et bord de mer construits autour du centre-ville, dans le budget du téléphone", function()
	H.ok(hills and coast, "modèles CityHills et CityCoast dans le Workspace")
	for _, root in { hills, coast } do
		local parts = count(root, function(d)
			return d:IsA("BasePart")
		end)
		local details = count(root, function(d)
			return d:IsA("BasePart") and d:GetAttribute("Detail") == true
		end)
		H.ok(parts > 60 and parts < 900, root.Name .. " : " .. parts .. " Parts")
		H.ok(details > parts * 0.15, root.Name .. " : petites pièces masquables " .. details)
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				H.ok(d.Anchored, "Part ancrée : " .. d.Name)
			end
		end
	end
	-- La route monte jusqu'au plateau, la mer est au sud.
	local plateau = find(hills, "Plateau")
	H.ok(plateau and math.abs(plateau.Size.Y - City.HILL.height) < 0.01, "plateau à la bonne hauteur")
	local sea = find(coast, "Sea")
	H.ok(sea and not sea.CanCollide, "mer sans collision")
	H.eq(count(hills, function(d)
		return d.Name == "VillaLotBase"
	end), #City.VILLA_LOTS, "6 terrains de villa")
	H.eq(count(coast, function(d)
		return d.Name == "Pier"
	end), #City.PIERS, "pontons")
	H.ok(find(coast, "Palm") and find(coast, "Umbrella"), "palmiers et parasols")
end)

H.test("guichets : agence, capitainerie, garage tuning et station, textes traduits", function()
	local kinds = {}
	for _, root in { hills, coast } do
		for _, d in root:GetDescendants() do
			if d.Name == "CityPrompt" then
				kinds[d:GetAttribute("CityCounter")] = true
			end
		end
	end
	for _, kind in { "realty", "marina", "tuning", "fuel" } do
		H.ok(kinds[kind], "guichet " .. kind)
		for _, lang in { "fr", "en", "es", "pt" } do
			local L = mock.run(MODULES.Locale)
			H.ok(L.Strings[lang]["city." .. kind .. ".prompt"], lang .. " city." .. kind .. ".prompt")
			H.ok(L.Strings[lang]["city." .. kind .. ".title"], lang .. " city." .. kind .. ".title")
		end
	end
	H.ok(find(coast, "TuningGarage") and find(coast, "PetrolStation") and find(coast, "MarinaOffice"), "bâtiments du bord de mer")
	H.ok(find(hills, "Realty"), "agence immobilière")
end)

H.test("villa : division, prix serveur, 3 niveaux, construite à l'emplacement du club", function()
	data.club.division = "D7"
	data.coins = 10000000
	local ok = request(p, "villa")
	H.ok(not ok, "refusée en D7")
	H.eq(data.city.villa, 0, "pas de villa")
	data.club.division = "D5"
	data.coins = City.VILLA_LEVELS[1].price - 1
	ok = request(p, "villa")
	H.ok(not ok and data.coins == City.VILLA_LEVELS[1].price - 1, "pas assez d'argent : rien débité")
	data.coins = 10000000
	ok = request(p, "villa")
	H.ok(ok, "villa achetée")
	H.eq(data.coins, 10000000 - City.VILLA_LEVELS[1].price, "prix débité une fois")
	local slot = S.ClubService.GetSlot(p)
	local villa = workspace:FindFirstChild("Villa_" .. slot)
	H.ok(villa and villa:GetAttribute("Level") == 1, "villa niveau 1 dans le Workspace")
	H.ok(find(villa, "Garage") and find(villa, "GarageDoor") and find(villa, "PoolWater") and find(villa, "VillaCar"), "garage, piscine, voiture")
	local lot = City.VILLA_LOTS[slot]
	local pos = villa.PrimaryPart.CFrame.Position
	local wanted = City.ToWorld(Vector3.new(lot.x, City.HILL.height, lot.z))
	H.ok(math.abs(pos.X - wanted.X) < lot.size / 2 and math.abs(pos.Z - wanted.Z) < lot.size / 2, "sur son terrain")
	ok = request(p, "villa")
	H.ok(not ok and data.city.villa == 1, "niveau 2 refusé en D5")
	data.club.division = "D1"
	H.ok(request(p, "villa"), "niveau 2")
	H.ok(request(p, "villa"), "niveau 3")
	H.ok(not request(p, "villa"), "pas de niveau 4")
	H.eq(data.city.villa, 3, "niveau 3")
	villa = workspace:FindFirstChild("Villa_" .. slot)
	H.ok(villa:GetAttribute("Level") == 3 and find(villa, "FountainBall"), "villa reconstruite au niveau 3")
	H.eq(count(workspace, function(d)
		return d.Name == "Villa_" .. slot
	end), 1, "une seule villa")
	local parts = count(villa, function(d)
		return d:IsA("BasePart")
	end)
	H.ok(parts < 260, "villa niveau 3 : " .. parts .. " Parts")
	data.club.division = "D7"
end)

H.test("aller à sa villa", function()
	local _, root = giveCharacter(p, Vector3.new(0, 3, 0))
	local ok = request(p, "goto", "villa")
	H.ok(ok, "téléporté")
	local lot = City.VILLA_LOTS[S.ClubService.GetSlot(p)]
	local pos = root.CFrame.Position
	H.ok(pos.Y > City.HILL.height, "sur le plateau")
	H.ok(math.abs(City.ToLocal(pos).X - lot.x) < lot.size, "devant sa villa")
	local q = H.join(2, "Autre")
	giveCharacter(q, Vector3.new(0, 3, 0))
	H.ok(not request(q, "goto", "villa"), "pas de villa : refusé")
end)

H.test("yacht : D3 minimum, acheté une fois, amarré à l'anneau du club", function()
	data.coins = 10000000
	data.club.division = "D4"
	H.ok(not request(p, "yacht"), "refusé en D4")
	data.club.division = "D3"
	H.ok(request(p, "yacht"), "yacht acheté")
	H.eq(data.coins, 10000000 - City.YACHT_PRICE, "prix débité")
	H.ok(not request(p, "yacht"), "pas deux fois")
	H.eq(data.coins, 10000000 - City.YACHT_PRICE, "pas de deuxième débit")
	local slot = S.ClubService.GetSlot(p)
	local yacht = workspace:FindFirstChild("Yacht_" .. slot)
	H.ok(yacht and find(yacht, "HullStripe") and find(yacht, "Ensign"), "yacht aux couleurs du club")
	local mooring = City.MOORINGS[slot]
	local pos = City.ToLocal(yacht.PrimaryPart.CFrame.Position)
	H.ok(math.abs(pos.X - mooring.x) < 6 and math.abs(pos.Z - mooring.z) < 20, "à son anneau")
	H.ok(pos.Z > City.COAST.sea, "dans l'eau")
	data.club.division = "D7"
end)

H.test("garage tuning : jantes achetées une fois, turbo par niveaux, vitesse max", function()
	data.coins = 10000000
	data.city.cars.Coupe = true
	data.city.car = "Coupe"
	giveCharacter(p, City.ToWorld(Vector3.new(-200, 3, 20)))
	H.ok(request(p, "spawnCar"), "voiture sortie")
	local car = CityService.GetCar(p)
	local def = City.GetCar("Coupe")
	H.eq(car:GetAttribute("MaxSpeed"), def.speed, "vitesse de base")
	H.ok(not request(p, "rims", "diamond"), "jantes inconnues refusées")
	local before = data.coins
	H.ok(request(p, "rims", "gold"), "jantes dorées")
	H.eq(data.coins, before - City.GetRims("gold").price, "prix des jantes")
	local rim = car:FindFirstChild("Rim")
	H.ok(rim and rim.Color == City.GetRims("gold").color, "jantes dorées sur la voiture")
	H.ok(request(p, "rims", "chrome"), "retour aux chromées")
	H.ok(request(p, "rims", "gold"), "dorées à nouveau")
	H.eq(data.coins, before - City.GetRims("gold").price, "déjà achetées : gratuit")
	H.ok(request(p, "rims", "club"), "couleur du club")
	H.ok(car:FindFirstChild("Rim").Color ~= City.GetRims("gold").color, "jantes repeintes")
	for level = 1, #City.TURBO do
		H.ok(request(p, "turbo"), "turbo " .. level)
	end
	H.ok(not request(p, "turbo"), "turbo au maximum")
	H.eq(data.city.turbo, #City.TURBO, "3 niveaux")
	H.eq(car:GetAttribute("MaxSpeed"), City.CarSpeed(def, 3, false), "vitesse max avec turbo")
	H.ok(car:GetAttribute("MaxSpeed") > def.speed, "plus rapide")
end)

H.test("station-service : plein de super, +10 % pendant 10 minutes, pas de double plein", function()
	local car = CityService.GetCar(p)
	local def = City.GetCar("Coupe")
	local before = data.coins
	H.ok(request(p, "fuel"), "plein fait")
	H.eq(data.coins, before - City.FUEL_PRICE, "prix du plein")
	H.eq(car:GetAttribute("MaxSpeed"), City.CarSpeed(def, 3, true), "bonus du plein")
	H.ok(not request(p, "fuel"), "réservoir déjà plein")
	H.eq(data.coins, before - City.FUEL_PRICE, "pas de double débit")
	H.advance(City.FUEL_SECONDS + 15)
	CityService.Cleanup()
	H.ok(request(p, "spawnCar"), "voiture ressortie")
	car = CityService.GetCar(p)
	H.eq(car:GetAttribute("MaxSpeed"), City.CarSpeed(def, 3, false), "fin du plein : vitesse normale")
	request(p, "despawnCar")
end)

H.test("départ et retour : villa et yacht retirés puis reconstruits", function()
	local slot = S.ClubService.GetSlot(p)
	CityService.OnPlayerLeaving(p)
	H.ok(not workspace:FindFirstChild("Villa_" .. slot), "villa retirée au départ")
	H.ok(not workspace:FindFirstChild("Yacht_" .. slot), "yacht retiré au départ")
	CityService.OnPlayerReady(p)
	H.ok(workspace:FindFirstChild("Villa_" .. slot) and workspace:FindFirstChild("Yacht_" .. slot), "reconstruits à l'arrivée")
end)

H.test("profil ancien ou abîmé : champs des quartiers réparés", function()
	local clean = City.Sanitize({ rims = "gold", rimsOwned = { gold = "yes", fake = true }, turbo = 99, villa = -3, yacht = "oui", fuelUntil = "x" })
	H.eq(clean.rims, "chrome", "jantes non achetées : chromées")
	H.ok(clean.rimsOwned.chrome and not clean.rimsOwned.fake and not clean.rimsOwned.gold, "jantes possédées nettoyées")
	H.eq(clean.turbo, #City.TURBO, "turbo plafonné")
	H.eq(clean.villa, 0, "villa")
	H.eq(clean.yacht, false, "yacht")
	H.eq(clean.fuelUntil, 0, "plein")
	local old = City.Sanitize({ cars = { Citadine = true } })
	H.eq(old.villa, 0, "ancien profil : pas de villa")
	H.eq(old.rims, "chrome", "ancien profil : jantes chromées")
end)

H.test("client : fenêtres de l'agence, de la marina, du garage tuning et de la station", function()
	H.startClient(MODULES, p)
	local gui = p.PlayerGui
	local CityUI = mock.run(MODULES.Client_CityController)
	S.PlayerDataService.MarkChanged(p)
	H.advance(1)
	CityUI.Open("realty")
	H.flush()
	H.ok(H.findText(gui, "Agence des collines"), "fenêtre de l'agence")
	H.ok(H.findText(gui, "Domaine du président"), "niveau 3 affiché")
	H.ok(H.findText(gui, "Aller à ma villa", "TextButton"), "bouton aller à ma villa")
	CityUI.Open("marina")
	H.flush()
	H.ok(H.findText(gui, "Yacht du club"), "fenêtre de la marina")
	CityUI.Open("tuning")
	H.flush()
	H.ok(H.findText(gui, "Garage tuning"), "fenêtre du garage")
	H.ok(H.findText(gui, "Turbo au maximum", "TextButton"), "turbo au maximum")
	H.click(gui, "Noires · 3 000 FC")
	H.flush()
	H.eq(data.city.rims, "black", "jantes noires depuis la fenêtre")
	CityUI.Open("fuel")
	H.flush()
	H.ok(H.findText(gui, "Plein de super"), "fenêtre de la station")
	local before = data.coins
	H.click(gui, "Faire le plein")
	H.flush()
	H.eq(data.coins, before - City.FUEL_PRICE, "plein depuis la fenêtre")
	CityUI.Close()
end)

H.test("aucune erreur dans les tâches", function()
	H.eq(#H.errors, 0, "erreurs : " .. tostring(H.errors[1]))
end)
