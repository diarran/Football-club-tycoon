-- Stabilité après les PNJ (#41), le centre-ville (#42) et les quartiers (#44) :
-- villa, yacht et voiture suivent les couleurs et le nom du club ; banque fermée
-- en mode illimité (code admin) ; boutons de la ville cachés pendant le tutoriel ;
-- ville et quartiers avec un ancien profil et des valeurs abîmées.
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

local function sameColor(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) < 0.01 and math.abs(a.G - b.G) < 0.01 and math.abs(a.B - b.B) < 0.01
end

H.test("villa, yacht et voiture suivent les couleurs et le nom du club", function()
	data.club.division = "D1"
	data.coins = 50000000
	H.ok(request(p, "villa"), "villa achetée")
	H.ok(request(p, "yacht"), "yacht acheté")
	local slot = S.ClubService.GetSlot(p)
	local villa = workspace:FindFirstChild("Villa_" .. slot)
	local yacht = workspace:FindFirstChild("Yacht_" .. slot)
	H.ok(villa and yacht, "villa et yacht construits")

	-- Une amélioration du stade reconstruit le terrain, pas la villa ni le yacht.
	H.advance(1)
	H.fire(p, "RequestUpgrade", "Pitch")
	H.eq(workspace:FindFirstChild("Villa_" .. slot), villa, "villa gardée après une amélioration")
	H.eq(workspace:FindFirstChild("Yacht_" .. slot), yacht, "yacht gardé après une amélioration")

	-- Voiture sortie peinte aux couleurs du club.
	giveCharacter(p, Vector3.new(800, 3, 0))
	H.ok(request(p, "paint", "club"), "peinture couleur du club")
	H.ok(request(p, "spawnCar"), "voiture sortie")
	local car = CityService.GetCar(p)
	H.ok(car, "voiture dans le Workspace")

	-- Nouvelle couleur principale : villa et yacht refaits, voiture repeinte.
	H.advance(1)
	H.fire(p, "RequestSetIdentity", "primary", "navy")
	H.eq(data.identity.primary, "navy", "couleur choisie")
	local navy = mock.run(MODULES.ClubIdentity).Resolve(data, slot).primary
	local newVilla = workspace:FindFirstChild("Villa_" .. slot)
	H.ok(newVilla and newVilla ~= villa, "villa reconstruite avec la nouvelle couleur")
	H.ok(workspace:FindFirstChild("Yacht_" .. slot) ~= yacht, "yacht reconstruit")
	H.eq(CityService.GetCar(p), car, "la voiture n'est pas ressortie")
	H.ok(sameColor(car:FindFirstChild("Body").Color, navy), "carrosserie repeinte en bleu marine")

	-- Nouveau nom : le panneau de la villa doit suivre.
	villa = newVilla
	H.advance(1)
	H.fire(p, "RequestRename", "FC Les Requins")
	H.eq(data.club.name, "FC Les Requins", "club renommé")
	H.ok(workspace:FindFirstChild("Villa_" .. slot) ~= villa, "villa refaite avec le nouveau nom")
	local villas = 0
	for _, child in workspace:GetChildren() do
		if child.Name == "Villa_" .. slot then
			villas += 1
		end
	end
	H.eq(villas, 1, "une seule villa pour ce club")
	request(p, "despawnCar")
end)

H.test("mode illimité (code admin) : banque fermée, aucun argent créé ni effacé", function()
	data.club.division = "D3"
	data.coins = 1000
	data.city = City.Default()
	data.admin.unlimited = true
	data.admin.savedCoins = 1000
	for _, action in { "loan", "invest", "repay", "withdraw" } do
		local ok, message = request(p, action)
		H.eq(ok, false, action .. " refusé")
		H.ok(message and message:find("illimité"), action .. " : message clair")
	end
	H.eq(data.city.bank.loan, 0, "pas de prêt")
	H.eq(data.city.bank.invest, 0, "pas de placement gratuit")
	-- Un prêt pris avant n'est pas soldé gratuitement par les matchs.
	data.city.bank.loan = 5000
	H.eq(CityService.RepayFromMatch(p, data, 10000), 0, "rien prélevé en mode illimité")
	H.eq(data.city.bank.loan, 5000, "prêt intact")
	-- Retour au vrai solde : la banque rouvre.
	data.admin.unlimited = false
	data.coins = 100000
	H.ok(request(p, "repay"), "remboursement normal")
	H.eq(data.city.bank.loan, 0, "prêt soldé avec de vrais FC Coins")
	H.eq(data.coins, 95000, "5 000 FC débités")
	H.ok(request(p, "invest"), "placement normal")
end)

H.test("ancien profil sans ville et valeurs abîmées : tout fonctionne", function()
	local q = H.join(2, "Ancien")
	local d = S.PlayerDataService.GetData(q)
	d.city = nil
	local snap = CityService.Snapshot(q, d)
	H.eq(snap.villa, 0, "pas de villa")
	H.eq(snap.loan, 0, "pas de prêt")
	H.ok(snap.cars[City.DEFAULT_CAR], "citadine offerte")
	d.city = { cars = { Super = "oui", [1] = true }, car = "Super", bank = { loan = -5, invest = 0 / 0 }, villa = 99, yacht = "oui", turbo = 1e9 }
	S.ClubService.RefreshPlot(q)
	local clean = City.Sanitize(d.city)
	H.eq(clean.car, City.DEFAULT_CAR, "voiture inconnue retirée")
	H.eq(clean.bank.loan, 0, "prêt négatif remis à 0")
	H.eq(clean.bank.invest, 0, "placement NaN remis à 0")
	H.eq(clean.villa, #City.VILLA_LEVELS, "niveau de villa borné")
	H.eq(clean.yacht, false, "yacht invalide retiré")
	H.eq(clean.turbo, #City.TURBO, "turbo borné")
	H.leave(q)
end)

H.test("client : « Ma voiture » et « Ville » cachés pendant le tutoriel", function()
	data.tutorial.completed = false
	data.tutorial.step = 1
	S.PlayerDataService.MarkChanged(p)
	local gui = H.startClient(MODULES, p)
	H.advance(1)
	local carButton = H.findText(gui, "Ma voiture", "TextButton")
	H.ok(carButton, "bouton créé")
	H.eq(carButton.Visible, false, "caché pendant le tutoriel")
	local cityButton = nil
	for _, d in gui:GetDescendants() do
		if d.Name == "CityButton" then
			cityButton = d
		end
	end
	H.ok(cityButton and cityButton.Visible == false, "Ville caché aussi")
	data.tutorial.completed = true
	S.PlayerDataService.MarkChanged(p)
	H.advance(1)
	H.eq(carButton.Visible, true, "visible après le tutoriel")
	H.eq(cityButton.Visible, true, "Ville visible après le tutoriel")
end)

H.finish()
