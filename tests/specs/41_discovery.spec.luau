-- « Nouveautés » : découvertes débloquées au fil de la progression (jamais
-- pendant le tutoriel), réussies grâce au profil ou à une action notée par le
-- serveur, prime unique vérifiée par le serveur, cartes sans spam et
-- coupables, repère sur la carte, anciens profils, textes dans les 4 langues.
local S = H.boot(MODULES)
local Discovery = mock.run(MODULES.Discovery)
local CityService = mock.run(MODULES.CityService)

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

local function snapshot(player)
	return S.PlayerDataService.BuildSnapshot(player).discovery
end

local function stateOf(player, id)
	for _, item in snapshot(player).list do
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

H.test("rien pendant le tutoriel, puis le centre-ville après 3 matchs", function()
	local p = H.join(1)
	local data = S.PlayerDataService.GetData(p)
	H.eq(stateOf(p, "city").state, "locked", "bloqué pendant le tutoriel")
	H.eq(stateOf(p, "city").lock, "tutorial", "raison : tutoriel")
	data.club.stats.played = 10
	H.eq(stateOf(p, "city").state, "locked", "toujours bloqué tant que le tutoriel n'est pas fini")
	finishTutorial(p, data, 2)
	H.eq(stateOf(p, "city").state, "locked", "2 matchs : pas encore")
	H.eq(stateOf(p, "city").lock, "played", "raison : matchs joués")
	data.club.stats.played = 3
	H.eq(stateOf(p, "city").state, "open", "3 matchs : débloqué")
	H.eq(stateOf(p, "drive").lock, "after", "la voiture vient après le centre-ville")
	H.eq(stateOf(p, "villa").lock, "division", "la villa attend la D5")
	H.eq(Discovery.NextCard(snapshot(p)).id, "city", "première carte : le centre-ville")
	H.leave(p)
end)

H.test("aller en ville et sortir sa voiture sont notés, prime une seule fois", function()
	local p = H.join(2)
	local data = S.PlayerDataService.GetData(p)
	finishTutorial(p, data, 3)
	giveCharacter(p, Vector3.new(800, 3, 0))
	local coins = data.coins
	H.fire(p, "RequestDiscovery", "claim", "city")
	H.eq(data.coins, coins, "rien tant que ce n'est pas fait")
	-- Action refusée : rien de noté.
	CityService.Handle(p, "unknown")
	H.eq(stateOf(p, "city").state, "open", "action inconnue ignorée")
	H.flush()
	local ok = CityService.Handle(p, "goto", "city")
	H.ok(ok, "aller en ville")
	H.eq(stateOf(p, "city").state, "ready", "découverte réussie")
	H.eq(stateOf(p, "drive").state, "open", "la voiture se débloque")
	H.fire(p, "RequestDiscovery", "claim", "city")
	H.eq(data.coins, coins + 200, "prime du centre-ville")
	H.fire(p, "RequestDiscovery", "claim", "city")
	H.eq(data.coins, coins + 200, "pas deux fois")
	H.eq(stateOf(p, "city").state, "claimed", "fait")
	H.advance(5)
	ok = CityService.Handle(p, "spawnCar")
	H.ok(ok, "voiture sortie")
	H.eq(stateOf(p, "drive").state, "ready", "voiture : réussie")
	H.leave(p)
end)

H.test("découvertes lues dans le profil (amical, marché, course, tuning, musée, villa, yacht)", function()
	local p = H.join(3)
	local data = S.PlayerDataService.GetData(p)
	finishTutorial(p, data, 8)
	data.discovery.claimed.city = true
	data.discovery.marks.drive = true
	H.eq(stateOf(p, "friendly").state, "open", "amical ouvert")
	data.friends.friendliesPlayed = 1
	H.eq(stateOf(p, "friendly").state, "ready", "amical joué")
	data.market.listings = { { id = "x" } }
	H.eq(stateOf(p, "market").state, "ready", "annonce sur le marché")
	data.race = { races = 1 }
	H.eq(stateOf(p, "race").state, "ready", "course courue")
	H.eq(stateOf(p, "tuning").state, "locked", "tuning : D6")
	data.club.division = "D6"
	H.eq(stateOf(p, "tuning").state, "open", "tuning ouvert en D6")
	data.city = mock.run(MODULES.City).Default()
	data.city.fuelUntil = os.time() + 60
	H.eq(stateOf(p, "tuning").state, "ready", "plein fait")
	data.campus = { parcels = { ["1"] = true }, placed = { Museum = { parcel = 1, level = 1, rot = 0 } } }
	H.eq(stateOf(p, "museum").state, "ready", "musée construit")
	-- Réussie avant d'être débloquée (ancien club) : prime seulement au déblocage.
	data.city.villa = 1
	H.eq(stateOf(p, "villa").state, "locked", "villa encore bloquée en D6")
	local coins = data.coins
	H.fire(p, "RequestDiscovery", "claim", "villa")
	H.eq(data.coins, coins, "pas de prime d'une découverte bloquée")
	data.club.division = "D5"
	H.eq(stateOf(p, "villa").state, "ready", "villa en D5")
	H.leave(p)
end)

H.test("cartes vues et coupées gardées, valeurs de triche ignorées, anciens profils", function()
	local p = H.join(4)
	local data = S.PlayerDataService.GetData(p)
	finishTutorial(p, data, 3)
	H.fire(p, "RequestDiscovery", "seen", "villa")
	H.eq(data.discovery.seen.villa, nil, "carte bloquée : pas notée vue")
	H.fire(p, "RequestDiscovery", "seen", "city")
	H.eq(data.discovery.seen.city, true, "carte vue")
	H.eq(Discovery.NextCard(snapshot(p)), nil, "plus de carte")
	H.fire(p, "RequestDiscovery", "quiet", "oui")
	H.eq(data.discovery.quiet, false, "valeur invalide ignorée")
	H.fire(p, "RequestDiscovery", "quiet", true)
	H.eq(snapshot(p).quiet, true, "cartes coupées")
	H.fire(p, "RequestDiscovery", "claim", { "city" })
	H.fire(p, "RequestDiscovery", "boom", 1 / 0)
	H.flush()
	-- Profil abîmé ou ancien : réparé.
	data.discovery = { seen = "x", marks = { city = 5, nope = true }, claimed = { drive = true } }
	local snap = snapshot(p)
	H.eq(#snap.list, #Discovery.LIST, "toute la liste")
	H.eq(stateOf(p, "drive").state, "claimed", "prime déjà versée gardée")
	H.eq(stateOf(p, "city").state, "open", "marque invalide ignorée")
	data.discovery = nil
	H.eq(stateOf(p, "city").state, "open", "sans champ : profil neuf")
	H.ok(Discovery.TotalRewards() <= 3500, "primes modestes")
	H.leave(p)
end)

H.test("textes dans les 4 langues", function()
	local Locale = mock.run(MODULES.Locale)
	for _, lang in Locale.SUPPORTED do
		for _, entry in Discovery.LIST do
			for _, suffix in { ".title", ".text" } do
				local key = "discovery." .. entry.id .. suffix
				local text = Locale.T(lang, key, { button = "B", tab = "T" })
				H.ok(text ~= key and text ~= "", lang .. " : " .. key)
				H.ok(not text:find("{", 1, true), lang .. " : paramètre remplacé dans " .. key)
			end
		end
	end
end)

H.test("interface : bouton caché pendant le tutoriel, carte, Y aller, repère, Récupérer, panneau", function()
	local p = H.join(5)
	local data = S.PlayerDataService.GetData(p)
	data.missions.list = {}
	giveCharacter(p, Vector3.new(0, 3, 0))
	local gui = H.startClient(MODULES, p)
	local DC = mock.run(MODULES.Client_DiscoveryController)
	H.flush()
	local hudButton = H.findText(gui, "✨ Nouveautés", "TextButton")
	H.ok(hudButton, "bouton Nouveautés")
	H.eq(hudButton.Visible, false, "caché pendant le tutoriel")
	H.eq(H.findText(gui, "Nouveauté :"), nil, "aucune carte pendant le tutoriel")
	finishTutorial(p, data, 3)
	H.advance(2)
	H.flush()
	H.eq(hudButton.Visible, true, "bouton visible après le tutoriel")
	local card = H.findText(gui, "Nouveauté : Le centre-ville")
	H.ok(card and card.Parent.Visible, "carte du centre-ville")
	H.ok(H.findText(gui, "« Ville »"), "vrai nom du bouton dans le texte")
	H.eq(data.discovery.seen.city, true, "carte notée vue par le serveur")
	H.click(gui, "Y aller")
	H.eq(DC.Tracked(), "city", "repère posé sur le concessionnaire")
	H.eq(stateOf(p, "city").state, "ready", "le bouton a emmené en ville")
	local counter = nil
	for _, d in workspace:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("CityCounter") == "dealer" then
			counter = d
		end
	end
	H.ok(counter, "guichet du concessionnaire dans le monde")
	p.Character.HumanoidRootPart.CFrame = CFrame.new(counter.CFrame.Position + Vector3.new(200, 0, 0))
	DC.UpdateMarker()
	H.eq(DC.Tracked(), "city", "repère gardé tant qu'on n'est pas arrivé")
	H.ok(H.findText(gui, "📍 Le centre-ville · 200 m"), "repère avec la distance")
	H.advance(2)
	H.flush()
	local claim = H.findText(gui, "Récupérer +200 FC", "TextButton")
	H.ok(claim and claim.Parent.Parent.Visible, "carte Récupérer")
	p.Character.HumanoidRootPart.CFrame = CFrame.new(counter.CFrame.Position + Vector3.new(5, 0, 0))
	DC.UpdateMarker()
	H.eq(DC.Tracked(), nil, "repère retiré une fois arrivé")
	local coins = data.coins
	claim.Activated:Fire()
	H.flush()
	H.eq(data.coins, coins + 200, "prime reçue par le bouton")
	-- Pas de nouvelle carte avant 3 minutes, même si la voiture est débloquée.
	H.eq(stateOf(p, "drive").state, "open", "voiture débloquée")
	H.eq(H.findText(gui, "Nouveauté : Ta voiture"), nil, "pas de carte tout de suite")
	-- Le panneau montre tout : cadenas et condition.
	hudButton.Activated:Fire()
	H.flush()
	H.ok(DC.IsPanelOpen(), "panneau ouvert")
	H.ok(H.findText(gui, "✓ Fait"), "centre-ville fait")
	H.ok(H.findText(gui, "Se débloque en division 5"), "condition de la villa")
	local tips = nil
	for _, d in gui:GetDescendants() do
		if d.Name == "DiscoveryTips" then
			tips = d
		end
	end
	H.eq(tips and tips.Text, "Activé", "cartes de conseil activées")
	tips.Activated:Fire()
	H.flush()
	H.eq(data.discovery.quiet, true, "cartes coupées depuis le panneau")
	H.click(gui, "Fermer")
	H.eq(DC.IsPanelOpen(), false, "panneau fermé")
	H.advance(Discovery.CARD_GAP_SECONDS + 5)
	H.flush()
	H.eq(H.findText(gui, "Nouveauté : Ta voiture"), nil, "cartes coupées : rien")
	H.fire(p, "RequestDiscovery", "quiet", false)
	H.advance(2)
	H.flush()
	local carCard = H.findText(gui, "Nouveauté : Ta voiture")
	H.ok(carCard and carCard.Parent.Visible, "carte de la voiture une fois remises")
	-- Langue changée : la carte suit.
	local UI = mock.run(MODULES.Client_UIController)
	UI.SetLanguage("es")
	H.flush()
	H.ok(H.findText(gui, "Novedad: Tu coche"), "carte traduite")
	H.leave(p)
end)

H.finish()
