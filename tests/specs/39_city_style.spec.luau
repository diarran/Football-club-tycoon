-- Style de la ville : peintures spéciales, néons, plaques, klaxons (garage
-- tuning), décorations de la villa (agence), coques du yacht (capitainerie),
-- peinture exclusive Robux. Tout est purement visuel : la vitesse ne change
-- jamais (ni en ville, ni en course).
local S = H.boot(MODULES)
local City = mock.run(MODULES.City)
local CityService = mock.run(MODULES.CityService)
local Monetization = mock.run(MODULES.Monetization)
local MonetizationService = mock.run(MODULES.MonetizationService)
local Locale = mock.run(MODULES.Locale)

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

local function count(root, name): number
	local n = 0
	for _, d in root:GetDescendants() do
		if d.Name == name then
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
	root.Position = pos
	root.Parent = character
	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.Parent = character
	character.Parent = workspace
	player.Character = character
	return character, root, humanoid
end

H.test("catalogue : textes dans les 4 langues, prix et premier choix gratuit", function()
	for category, list in City.STYLE do
		H.eq(list[1].price, 0, "premier choix gratuit : " .. category)
		for _, lang in { "fr", "en", "es", "pt" } do
			H.ok(Locale.Strings[lang]["city.style." .. category .. "Title"], lang .. " titre " .. category)
			for _, item in list do
				H.ok(Locale.Strings[lang]["city.style." .. category .. "." .. item.id], lang .. " " .. category .. "." .. item.id)
			end
		end
	end
	for _, decor in City.VILLA_DECOR do
		H.ok(decor.price > 0 and decor.villa >= 1, "déco payante liée à la villa : " .. decor.id)
		for _, lang in { "fr", "en", "es", "pt" } do
			H.ok(Locale.Strings[lang]["city.style.villa." .. decor.id], lang .. " villa." .. decor.id)
		end
	end
	for _, paint in City.PAINTS do
		for _, lang in { "fr", "en", "es", "pt" } do
			H.ok(Locale.Strings[lang]["city.paint." .. paint.id], lang .. " paint." .. paint.id)
		end
	end
	local d = City.Default()
	H.eq(d.style.neon, "none", "aucun néon par défaut")
	H.eq(d.style.horn, "classic", "klaxon classique")
end)

H.test("profil abîmé : style réparé, rien d'acheté n'est inventé", function()
	local clean = City.Sanitize({
		paint = "chrome",
		style = { owned = { ["neon:blue"] = true, ["neon:laser"] = true, ["villa:helipad"] = "oui", [5] = true }, neon = "pink", horn = "truck", villa = { statue = true } },
	})
	H.eq(clean.paint, City.DEFAULT_PAINT, "peinture spéciale pas achetée : retirée")
	H.ok(clean.style.owned["neon:blue"], "néon acheté gardé")
	H.eq(clean.style.owned["neon:laser"], nil, "néon inconnu retiré")
	H.eq(clean.style.owned["villa:helipad"], nil, "valeur abîmée retirée")
	H.eq(clean.style.neon, "none", "néon rose pas acheté : retiré")
	H.eq(clean.style.horn, "classic", "klaxon pas acheté : retiré")
	H.eq(clean.style.villa.statue, nil, "déco pas achetée : pas affichée")
	H.eq(City.Sanitize(nil).style.plate, "classic", "profil vide")
end)

H.test("garage tuning : peinture spéciale, néons, plaques sur la voiture sortie, vitesse inchangée", function()
	data.coins = 10000000
	data.club.division = "D7"
	data.city = City.Default()
	data.city.cars.Coupe = true
	data.city.car = "Coupe"
	giveCharacter(p, City.ToWorld(Vector3.new(-200, 3, 20)))
	H.ok(request(p, "spawnCar"), "voiture sortie")
	local car = CityService.GetCar(p)
	local speed = car:GetAttribute("MaxSpeed")
	H.ok(find(car, "Underglow") and find(car, "PlateFront") and find(car, "PlateBack"), "néons et plaques sur la voiture")
	H.eq(find(car, "Underglow").Transparency, 1, "néons éteints par défaut")
	H.ok(find(car, "PlateBack"):FindFirstChild("PlateGui").Text.Text ~= "", "nom du club sur la plaque")

	-- Peinture spéciale : prix serveur, une seule fois, division.
	local before = data.coins
	local okPearl, msgPearl = request(p, "style", "paint:pearl")
	H.ok(okPearl, "blanc nacré acheté : " .. tostring(msgPearl))
	H.eq(data.coins, before - City.GetPaint("pearl").price, "prix débité")
	H.eq(find(car, "Body").Color, City.GetPaint("pearl").color, "voiture repeinte")
	H.ok(not request(p, "style", "paint:chrome"), "chrome refusé en D7")
	H.ok(request(p, "paint", "red"), "peinture gratuite")
	H.ok(request(p, "paint", "pearl"), "retour au nacré")
	H.eq(data.coins, before - City.GetPaint("pearl").price, "déjà achetée : gratuite")
	H.ok(not request(p, "paint", "aurora"), "exclusif Robux refusé en FC Coins")
	H.eq(data.city.paint, "pearl", "peinture gardée")

	-- Néons.
	before = data.coins
	H.ok(request(p, "style", "neon:blue"), "néons bleus")
	H.eq(data.coins, before - City.GetStyle("neon", "blue").price, "prix des néons")
	local glow = find(car, "Underglow")
	H.ok(glow.Transparency == 0 and glow.Color == City.GetStyle("neon", "blue").color, "néons allumés en bleu")
	H.ok(not request(p, "style", "neon:gold"), "néons or : division trop basse")
	H.ok(not request(p, "style", "neon:laser"), "néon inconnu")
	H.ok(not request(p, "style", "bidon"), "texte abîmé")
	H.ok(request(p, "style", "neon:none"), "éteints")
	H.eq(glow.Transparency, 1, "néons éteints")
	H.ok(request(p, "style", "neon:blue"), "rallumés gratuitement")
	H.eq(data.coins, before - City.GetStyle("neon", "blue").price, "pas de deuxième débit")

	-- Plaques.
	H.ok(request(p, "style", "plate:black"), "plaques noires")
	H.eq(find(car, "PlateFront").Color, City.GetStyle("plate", "black").back, "plaque noire")

	-- Pas assez d'argent : rien n'est accordé.
	data.coins = 10
	H.ok(not request(p, "style", "horn:melody"), "pas assez de FC Coins")
	H.eq(data.city.style.owned["horn:melody"], nil, "rien accordé")

	-- Aucun objet de style ne change la vitesse (ni en ville, ni en course).
	H.eq(car:GetAttribute("MaxSpeed"), speed, "vitesse identique")
	local snap = CityService.Snapshot(p, data)
	H.eq(snap.style.neon, "blue", "instantané : néons")
	H.ok(snap.style.owned["paint:pearl"], "instantané : peintures achetées")
	data.coins = 10000000
end)

H.test("klaxon : seulement au volant de sa voiture, délai, joué chez tous", function()
	local entry = CityService.GetCarEntry(p)
	H.clearSent()
	H.fire(p, "RequestCity", "horn")
	H.eq(#H.broadcasts, 0, "pas assis : pas de klaxon")
	local humanoid = p.Character:FindFirstChild("Humanoid")
	entry.seat.Occupant = humanoid
	entry.seat:GetPropertyChangedSignal("Occupant"):Fire()
	H.ok(request(p, "style", "horn:truck"), "klaxon camion")
	H.clearSent()
	H.advance(2)
	H.fire(p, "RequestCity", "horn")
	local horns = 0
	local last
	for _, b in H.broadcasts do
		if b.name == "CarHorn" then
			horns += 1
			last = b.args
		end
	end
	H.eq(horns, 1, "un coup de klaxon diffusé")
	H.eq(last and last[2], "truck", "klaxon choisi")
	H.eq(H.lastNotify(p), nil, "pas de notification")
	H.fire(p, "RequestCity", "horn")
	horns = 0
	for _, b in H.broadcasts do
		if b.name == "CarHorn" then
			horns += 1
		end
	end
	H.eq(horns, 1, "trop rapide : ignoré")
	local q = H.join(3, "Autre")
	giveCharacter(q, Vector3.new(0, 3, 0))
	H.fire(q, "RequestCity", "horn")
	H.eq(horns, 1, "sans voiture : rien")
	entry.seat.Occupant = nil
	entry.seat:GetPropertyChangedSignal("Occupant"):Fire()
end)

H.test("villa : décorations achetées une fois, affichées / masquées, héliport au niveau 2", function()
	H.ok(not request(p, "style", "villa:lights"), "pas de villa : refusé")
	data.club.division = "D5"
	H.ok(request(p, "villa"), "villa achetée")
	local slot = S.ClubService.GetSlot(p)
	local before = data.coins
	H.ok(request(p, "style", "villa:lights"), "lumières achetées")
	H.eq(data.coins, before - City.GetDecor("lights").price, "prix débité")
	local villa = workspace:FindFirstChild("Villa_" .. slot)
	H.ok(villa and count(villa, "GardenLight") == 6, "6 lumières dans le jardin")
	H.ok(request(p, "style", "villa:statue"), "statue")
	H.ok(request(p, "style", "villa:jacuzzi"), "jacuzzi")
	villa = workspace:FindFirstChild("Villa_" .. slot)
	H.ok(find(villa, "StatueHead") and find(villa, "JacuzziWater"), "statue et jacuzzi construits")
	H.ok(not request(p, "style", "villa:helipad"), "héliport : villa niveau 2 requise")
	before = data.coins
	H.ok(request(p, "style", "villa:lights"), "masquées")
	villa = workspace:FindFirstChild("Villa_" .. slot)
	H.eq(find(villa, "GardenLight"), nil, "lumières masquées")
	H.ok(request(p, "style", "villa:lights"), "remises")
	H.eq(data.coins, before, "masquer / remettre : gratuit")
	data.club.division = "D3"
	H.ok(request(p, "villa"), "villa niveau 2")
	H.ok(request(p, "style", "villa:helipad"), "héliport")
	villa = workspace:FindFirstChild("Villa_" .. slot)
	H.ok(find(villa, "Helipad") and find(villa, "GardenLight"), "héliport construit, lumières gardées")
	H.eq(count(workspace, "Villa_" .. slot), 1, "une seule villa")
	local parts = 0
	for _, d in villa:GetDescendants() do
		if d:IsA("BasePart") then
			parts += 1
		end
	end
	H.ok(parts < 300, "villa décorée : " .. parts .. " Parts")
end)

H.test("yacht : coque choisie à la capitainerie, il faut le yacht", function()
	H.ok(not request(p, "style", "yacht:midnight"), "pas de yacht : refusé")
	H.ok(request(p, "yacht"), "yacht acheté")
	local slot = S.ClubService.GetSlot(p)
	H.eq(workspace:FindFirstChild("Yacht_" .. slot):GetAttribute("Skin"), "classic", "coque blanche")
	H.ok(request(p, "style", "yacht:midnight"), "coque nuit et or")
	local yacht = workspace:FindFirstChild("Yacht_" .. slot)
	H.eq(yacht:GetAttribute("Skin"), "midnight", "yacht reconstruit")
	H.eq(find(yacht, "Hull").Color, City.GetStyle("yacht", "midnight").hull, "coque sombre")
	H.ok(not request(p, "style", "yacht:gold"), "coque or : D2 requise")
	H.ok(request(p, "style", "yacht:club"), "couleurs du club")
	H.eq(count(workspace, "Yacht_" .. slot), 1, "un seul yacht")
end)

H.test("Robux : peinture Aurore cachée sans ID, accordée une fois par reçu", function()
	local product = Monetization.Get("car_vip_aurora")
	H.ok(product and product.productId == 0 and not Monetization.IsAvailable(product), "ID vide : caché")
	H.eq(Monetization.ForCityStyle("paint:aurora"), product, "produit de la peinture")
	product.productId = 2001
	local Decision = Enum.ProductPurchaseDecision
	local coins = data.coins
	H.eq(MonetizationService.ProcessReceipt({ PlayerId = p.UserId, ProductId = 2001, PurchaseId = "aur1" }), Decision.PurchaseGranted, "reçu accordé")
	H.ok(data.city.style.owned["paint:aurora"] and data.city.paint == "aurora", "peinture accordée et portée")
	H.eq(data.coins, coins, "aucun FC Coins débité")
	H.eq(MonetizationService.ProcessReceipt({ PlayerId = p.UserId, ProductId = 2001, PurchaseId = "aur1" }), Decision.PurchaseGranted, "reçu rejoué")
	local ok, err = MonetizationService.TryPrompt(p, "car_vip_aurora")
	H.ok(not ok and err == "error.cosmeticOwned", "déjà possédée : pas de fenêtre d'achat")
	product.productId = 0
end)

H.test("client : cartes de style au garage, à l'agence et à la capitainerie", function()
	local gui = H.startClient(MODULES, p)
	local CityUI = mock.run(MODULES.Client_CityController)
	S.PlayerDataService.MarkChanged(p)
	H.advance(1)
	CityUI.Open("tuning")
	H.flush()
	H.ok(H.findText(gui, "Néons sous la voiture"), "carte néons")
	H.ok(H.findText(gui, "Klaxons"), "carte klaxons")
	H.ok(H.findText(gui, "Plaques"), "carte plaques")
	H.ok(H.findText(gui, "✓ Bleu", "TextButton"), "néons bleus portés")
	H.ok(H.findText(gui, "Aurore", "TextButton"), "peinture exclusive possédée affichée")
	H.click(gui, "Vert ·")
	H.ok(data.city.style.neon == "green", "achat depuis la fenêtre")
	CityUI.Open("realty")
	H.flush()
	H.ok(H.findText(gui, "✓ Héliport", "TextButton"), "héliport affiché")
	CityUI.Open("marina")
	H.flush()
	H.ok(H.findText(gui, "✓ Couleurs du club", "TextButton"), "coque du club portée")
end)

H.test("klaxon côté client : son et appel de phares, bouton au volant", function()
	local Car = mock.run(MODULES.Client_CarController)
	local car = CityService.GetCar(p)
	local lights = find(car, "Headlights")
	local size = lights.Size.Y
	workspace.CurrentCamera.CFrame = CFrame.new(car.PrimaryPart.CFrame.Position + Vector3.new(0, 20, 400))
	H.eq(Car.PlayHorn(car, "melody"), false, "trop loin : pas de klaxon")
	workspace.CurrentCamera.CFrame = CFrame.new(car.PrimaryPart.CFrame.Position + Vector3.new(0, 20, 40))
	H.ok(Car.PlayHorn(car, "melody"), "klaxon joué")
	H.ok(lights.Size.Y > size, "appel de phares")
	H.advance(2)
	H.ok(math.abs(lights.Size.Y - size) < 0.001, "phares revenus")
	H.eq(Car.PlayHorn(nil, "classic"), false, "voiture absente : rien")
end)

H.shutdown()
