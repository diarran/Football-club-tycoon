-- Passe de stabilité « style de la ville » (#52) + « Nouveautés » (#54) :
-- prime gardée pendant le mode argent illimité, positions des guichets publiées
-- (repère même quand le guichet n'est pas encore chargé chez le client),
-- carte de conseil cachée sous le menu / une fenêtre de la ville et placée
-- sous la bannière du tutoriel, « vue » envoyée une seule fois, appel de
-- phares jamais bloqué, style sauvegardé et rechargé, vitesse inchangée.
local S = H.boot(MODULES)
local Discovery = mock.run(MODULES.Discovery)
local City = mock.run(MODULES.City)
local CityService = mock.run(MODULES.CityService)
local DiscoveryService = mock.run(MODULES.DiscoveryService)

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
	return character
end

local function stateOf(player, id)
	for _, item in S.PlayerDataService.BuildSnapshot(player).discovery.list do
		if item.id == id then
			return item
		end
	end
	return nil
end

local function finishTutorial(player, data, played)
	data.tutorial.completed = true
	data.club.stats.played = played or 0
	S.PlayerDataService.MarkChanged(player)
	H.flush()
end

local function counters()
	local found = {}
	for _, d in workspace:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("CityCounter") then
			found[d:GetAttribute("CityCounter")] = found[d:GetAttribute("CityCounter")] or d
		end
	end
	return found
end

H.test("mode argent illimité : la prime reste à récupérer, puis versée en vrai", function()
	local p = H.join(1)
	local data = S.PlayerDataService.GetData(p)
	finishTutorial(p, data, 3)
	data.discovery.marks.city = true
	H.eq(stateOf(p, "city").state, "ready", "découverte réussie")
	data.admin.unlimited = true
	data.admin.savedCoins = 1000
	H.fire(p, "RequestDiscovery", "claim", "city")
	H.eq(data.discovery.claimed.city, nil, "pas récupérée pendant le mode admin")
	H.eq(stateOf(p, "city").state, "ready", "toujours à récupérer")
	H.ok(tostring(H.lastNotify(p)):find("admin", 1, true) or tostring(H.lastNotify(p)):find("illimité", 1, true), "message expliqué")
	-- Fin du mode : le vrai solde revient, la prime est versée dessus.
	data.admin.unlimited = false
	data.coins = 1000
	H.fire(p, "RequestDiscovery", "claim", "city")
	H.eq(data.discovery.claimed.city, true, "récupérée")
	H.eq(data.coins, 1000 + Discovery.Get("city").reward, "prime sur le vrai solde")
	H.fire(p, "RequestDiscovery", "claim", "city")
	H.eq(data.coins, 1000 + Discovery.Get("city").reward, "jamais deux fois")
	H.eq(select(1, DiscoveryService.Claim(p, "city")), "none", "déjà récupérée")
	H.leave(p)
end)

H.test("guichets : positions publiées pour le repère (chargement progressif)", function()
	local found = counters()
	for _, kind in { "dealer", "hotel", "bank", "realty", "tuning", "fuel", "marina", "race" } do
		local part = found[kind]
		H.ok(part, "guichet " .. kind)
		local published = workspace:GetAttribute("CityCounter_" .. kind)
		H.ok(typeof(published) == "Vector3", "position publiée : " .. kind)
		if part and typeof(published) == "Vector3" then
			H.ok((published - part.CFrame.Position).Magnitude < 0.01, "même position : " .. kind)
		end
	end
	-- Chaque découverte « en ville » vise un guichet qui existe.
	for _, entry in Discovery.LIST do
		if entry.go.city then
			H.ok(workspace:GetAttribute("CityCounter_" .. entry.go.city) ~= nil, "guichet visé par " .. entry.id)
		end
	end
end)

H.test("style : sauvegardé, rechargé, jamais plus rapide en course", function()
	local p = H.join(2)
	local data = S.PlayerDataService.GetData(p)
	data.coins = 10000000
	data.club.division = "D2"
	data.city = City.Default()
	data.city.villa = 2
	data.city.yacht = true
	S.PlayerDataService.MarkChanged(p)
	giveCharacter(p, City.ToWorld(Vector3.new(-200, 3, 20)))
	local base = City.CarSpeed(City.GetCar(data.city.car), 0, false)
	for _, key in { "paint:chrome", "neon:gold", "plate:gold", "horn:truck", "yacht:gold", "villa:helipad", "villa:jacuzzi" } do
		local ok, msg = CityService.Handle(p, "style", key)
		H.ok(ok, key .. " : " .. tostring(msg))
	end
	H.ok(CityService.Handle(p, "style", "villa:jacuzzi"), "jacuzzi masqué")
	H.ok(CityService.Handle(p, "spawnCar"), "voiture sortie")
	local car = CityService.GetCar(p)
	H.eq(car:GetAttribute("MaxSpeed"), base, "peinture chrome, néons or : vitesse de série")
	-- Les pièces de style ne pèsent rien (aucun effet sur l'accélération).
	for _, d in car:GetDescendants() do
		if d:IsA("BasePart") and (d.Name == "Underglow" or d.Name == "PlateFront" or d.Name == "PlateBack" or d.Name == "Body") then
			H.eq(d.Massless, true, d.Name .. " sans masse")
			H.eq(d.CanCollide, false, d.Name .. " sans collision")
		end
	end
	-- Aller-retour par la sauvegarde (copie comme le DataStore, puis réparation).
	local saved = City.Sanitize(table.clone(data.city))
	local function copy(t)
		local out = {}
		for k, v in t do
			out[k] = if type(v) == "table" then copy(v) else v
		end
		return out
	end
	local reloaded = City.Sanitize(copy(data.city))
	H.eq(reloaded.paint, "chrome", "peinture rechargée")
	H.eq(reloaded.style.neon, "gold", "néons rechargés")
	H.eq(reloaded.style.plate, "gold", "plaques rechargées")
	H.eq(reloaded.style.horn, "truck", "klaxon rechargé")
	H.eq(reloaded.style.yacht, "gold", "coque rechargée")
	H.eq(reloaded.style.villa.helipad, true, "héliport affiché")
	H.eq(reloaded.style.villa.jacuzzi, nil, "jacuzzi resté masqué")
	H.eq(reloaded.style.owned["villa:jacuzzi"], true, "jacuzzi toujours possédé")
	H.eq(saved.style.owned["paint:chrome"], true, "peinture possédée")
	-- Un profil trafiqué ne peut pas porter un objet non acheté.
	local forged = copy(data.city)
	forged.style.owned = { ["neon:gold"] = "oui", ["paint:aurora"] = false }
	forged.paint = "aurora"
	local cleaned = City.Sanitize(forged)
	H.eq(cleaned.style.neon, City.STYLE.neon[1].id, "néons non achetés : par défaut")
	H.ok(cleaned.paint ~= "aurora", "Aurore non achetée : refusée")
	CityService.Handle(p, "despawnCar")
	H.leave(p)
end)

H.test("client : carte cachée sous le menu, « vue » envoyée une fois, sous le tutoriel, repère sans guichet chargé", function()
	local p = H.join(4)
	local data = S.PlayerDataService.GetData(p)
	data.missions.list = {}
	giveCharacter(p, Vector3.new(0, 3, 0))
	local gui = H.startClient(MODULES, p)
	local DC = mock.run(MODULES.Client_DiscoveryController)
	local UI = mock.run(MODULES.Client_UIController)
	local menu = nil
	for _, d in gui:GetDescendants() do
		if d.Name == "Menu" and d.ClassName == "Frame" then
			menu = d
		end
	end
	H.ok(menu, "menu construit")
	local function setMenu(open)
		menu.Visible = open
	end
	local seen = 0
	game:GetService("ReplicatedStorage").Remotes.RequestDiscovery.OnServerEvent:Connect(function(_, action)
		if action == "seen" then
			seen += 1
		end
	end)
	-- Menu ouvert au moment où la découverte se débloque : pas de carte par-dessus.
	setMenu(true)
	finishTutorial(p, data, 3)
	H.advance(2)
	H.flush()
	local card = nil
	for _, d in gui:GetDescendants() do
		if d.Name == "DiscoveryCard" then
			card = d
		end
	end
	H.ok(card, "carte construite")
	H.eq(card.Visible, false, "menu ouvert : carte cachée")
	setMenu(false)
	H.advance(2)
	H.flush()
	H.eq(card.Visible, true, "menu fermé : carte affichée")
	H.ok(H.findText(gui, "Nouveauté : Le centre-ville"), "carte du centre-ville")
	H.eq(seen, 1, "« vue » envoyée une fois")
	-- Plusieurs instantanés (achats, matchs…) : jamais renvoyée.
	for _ = 1, 4 do
		S.PlayerDataService.MarkChanged(p)
		H.advance(1)
		H.flush()
	end
	H.eq(seen, 1, "toujours une seule fois")
	H.eq(card.Visible, true, "carte toujours là")
	-- Le menu s'ouvre : la carte s'efface, sans être oubliée.
	setMenu(true)
	H.advance(2)
	H.flush()
	H.eq(card.Visible, false, "cachée sous le menu")
	setMenu(false)
	H.advance(2)
	H.flush()
	H.eq(card.Visible, true, "revenue après le menu")
	H.eq(UI.HasOpenWindow(), false, "aucune fenêtre ouverte")

	-- Bannière du tutoriel / des objectifs visible : la carte passe dessous.
	local banner = nil
	for _, d in gui:GetDescendants() do
		if d.Name == "Tutorial" and d.ClassName == "Frame" then
			banner = d
		end
	end
	H.ok(banner, "bannière du tutoriel dans le même écran")
	if banner then
		banner.Visible = true
		banner.AbsolutePosition = Vector2.new(200, 12)
		banner.AbsoluteSize = Vector2.new(400, 120)
		DC.MaybeShowCard()
		local pos = card.Position
		local top = if type(pos) == "table" and pos[4] then pos[4] else pos.Y.Offset
		H.ok(top >= 140, "carte sous la bannière (" .. tostring(top) .. ")")
		banner.Visible = false
	end

	-- Guichet pas encore chargé chez le client (StreamingEnabled) : le repère
	-- se pose quand même, sur la position publiée par le serveur.
	local dealer = counters().dealer
	local position = dealer.CFrame.Position
	dealer.Parent = nil
	H.click(gui, "Y aller")
	H.eq(DC.Tracked(), "city", "repère posé sans le guichet")
	p.Character.HumanoidRootPart.CFrame = CFrame.new(position + Vector3.new(120, 0, 0))
	DC.UpdateMarker()
	H.ok(H.findText(gui, "· 120 m"), "distance vers la position publiée")
	p.Character.HumanoidRootPart.CFrame = CFrame.new(position + Vector3.new(4, 0, 0))
	DC.UpdateMarker()
	H.eq(DC.Tracked(), nil, "arrivé : repère retiré")
	H.leave(p)
end)

H.test("appel de phares : deux klaxons rapprochés ne bloquent pas les phares", function()
	local p = H.join(5)
	local data = S.PlayerDataService.GetData(p)
	data.city = City.Default()
	giveCharacter(p, City.ToWorld(Vector3.new(-200, 3, 20)))
	H.ok(CityService.Handle(p, "spawnCar"), "voiture sortie")
	local car = CityService.GetCar(p)
	local Car = mock.run(MODULES.Client_CarController)
	local lights = car:FindFirstChild("Headlights")
	local size, color = lights.Size, lights.Color
	workspace.CurrentCamera.CFrame = CFrame.new(car.PrimaryPart.CFrame.Position + Vector3.new(0, 20, 40))
	H.ok(Car.PlayHorn(car, "melody"), "premier klaxon")
	H.advance(0.1)
	H.ok(Car.PlayHorn(car, "melody"), "deuxième klaxon tout de suite")
	H.advance(3)
	H.ok(math.abs(lights.Size.Y - size.Y) < 0.001, "phares revenus à leur taille")
	H.eq(lights.Color, color, "phares revenus à leur couleur")
	CityService.Handle(p, "despawnCar")
	H.leave(p)
end)

H.shutdown()
