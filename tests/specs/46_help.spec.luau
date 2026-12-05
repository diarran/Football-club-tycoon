-- « ❓ Aide » : FAQ et fiches de chaque système dans le panneau des
-- Nouveautés (pas de second bouton), astuces du contexte en tête (onglet
-- ouvert, ville, voiture), fiches repliées pour rester léger sur téléphone,
-- « Y aller » vers l'onglet ou le guichet, textes dans les 4 langues.
local S = H.boot(MODULES)
local Help = mock.run(MODULES.Help)
local Locale = mock.run(MODULES.Locale)

local TABS = { Home = true, Stadium = true, Creation = true, Squad = true, Management = true, Matches = true, Ranking = true, Prestige = true, Settings = true }
local COUNTERS = { dealer = true, bank = true, hotel = true, race = true, tuning = true, realty = true, marina = true }

local function giveCharacter(player, pos)
	local character = Instance.new("Model")
	character.Name = player.Name
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.CFrame = CFrame.new(pos)
	root.Position = pos -- lu par la caméra du menu (vue de gestion)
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

local function byName(root, name)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

H.test("fiches : chaque système a sa fiche, un « Y aller » valide et ses textes dans les 4 langues", function()
	local ids = {}
	for _, topic in Help.TOPICS do
		H.ok(not ids[topic.id], "fiche unique : " .. topic.id)
		ids[topic.id] = true
		local go = topic.go
		H.ok(
			(go.tab and TABS[go.tab]) or (go.city and COUNTERS[go.city]) or go.car == true or go.guide == true,
			"Y aller valide : " .. topic.id
		)
		for _, tab in topic.tabs or {} do
			H.ok(TABS[tab], "onglet connu : " .. tab)
		end
	end
	for _, id in { "stadium", "creation", "matches", "tactics", "cups", "leagues", "market", "charges", "city", "cars", "races", "bank", "districts" } do
		H.ok(ids[id], "système expliqué : " .. id)
	end
	for _, lang in Locale.SUPPORTED do
		local keys = { "help.view", "help.newsView", "help.title", "help.intro", "help.here", "help.faqTitle" }
		for _, topic in Help.TOPICS do
			table.insert(keys, "help." .. topic.id .. ".title")
			table.insert(keys, "help." .. topic.id .. ".text")
		end
		for _, id in Help.FAQ do
			table.insert(keys, "help.faq." .. id .. ".q")
			table.insert(keys, "help.faq." .. id .. ".a")
		end
		for _, key in keys do
			local text = Locale.T(lang, key, { city = "C", car = "V" })
			H.ok(text ~= key and text ~= "", lang .. " : " .. key)
			H.ok(not text:find("{", 1, true), lang .. " : paramètre remplacé dans " .. key)
		end
	end
end)

H.test("astuces du contexte : en tête et marquées, les autres gardent l'ordre", function()
	local ordered = Help.Ordered({ tab = "Matches" })
	H.eq(#ordered, #Help.TOPICS, "toutes les fiches")
	H.eq(ordered[1].topic.id, "matches", "matchs d'abord")
	H.eq(ordered[2].topic.id, "tactics", "puis tactiques")
	H.eq(ordered[3].topic.id, "cups", "puis coupes")
	H.eq(ordered[3].here, true, "marquées « Ici »")
	H.eq(ordered[4].topic.id, "rivals", "puis derbys")
	H.eq(ordered[5].here, false, "les autres non")
	H.eq(ordered[5].topic.id, "start", "les autres dans l'ordre")
	local driving = Help.Ordered({ driving = true, inCity = true })
	H.eq(driving[1].topic.id, "city", "en ville")
	H.ok(Help.InContext(Help.Get("cars"), { driving = true }), "voiture au volant")
	H.eq(Help.InContext(Help.Get("cars"), { inCity = true }), false, "pas la voiture à pied")
	H.eq(Help.Ordered(nil)[1].topic.id, "start", "sans contexte : ordre normal")
	H.eq(Help.Ordered("boom")[1].here, false, "contexte invalide ignoré")
end)

H.test("interface : Aide dans le panneau des Nouveautés, fiches du contexte ouvertes, Y aller, FAQ, langue", function()
	local p = H.join(2)
	local data = S.PlayerDataService.GetData(p)
	data.missions.list = {}
	data.tutorial.completed = true
	data.club.stats.played = 0 -- aucune découverte ouverte : rien de neuf
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	giveCharacter(p, Vector3.new(0, 3, 0))
	local gui = H.startClient(MODULES, p)
	local DC = mock.run(MODULES.Client_DiscoveryController)
	local UI = mock.run(MODULES.Client_UIController)
	H.advance(2)
	H.flush()
	local hudButton = H.findText(gui, "✨ Nouveautés", "TextButton")
	H.ok(hudButton and hudButton.Visible, "un seul bouton : celui des Nouveautés")
	H.eq(H.findText(gui, "❓ Aide", "TextButton"), nil, "pas de second bouton Aide sur l'écran")

	-- Menu ouvert sur l'onglet Matchs, puis le bouton : l'Aide s'ouvre (rien de neuf).
	UI.SetMenuOpen(true)
	UI.OpenTab("Matches")
	H.flush()
	H.eq(UI.CurrentTab(), "Matches", "onglet affiché")
	hudButton.Activated:Fire()
	H.flush()
	H.ok(DC.IsPanelOpen(), "panneau ouvert")
	H.eq(DC.View(), "help", "rien de neuf : l'Aide d'abord")
	H.ok(H.findText(gui, "❓ Aide du club"), "titre de l'Aide")
	local matches = byName(gui, "HelpTopic_matches")
	H.ok(matches and matches.Text:find("📍 Ici", 1, true), "fiche des matchs marquée « Ici »")
	H.ok(H.findText(gui, "Joue des matchs de championnat"), "fiche du contexte ouverte")
	H.ok(H.findText(gui, "la contre-attaque bat l'offensive"), "tactiques ouvertes aussi")
	H.eq(H.findText(gui, "Améliore le stade, la boutique"), nil, "les autres fiches repliées")
	H.eq(H.findText(gui, "ton club est sauvegardé"), nil, "réponses de la FAQ repliées")
	H.ok(H.findText(gui, "Ma partie est-elle sauvegardée ?"), "question de la FAQ visible")

	-- Ouvrir une fiche, une question, puis « Y aller ».
	byName(gui, "HelpTopic_stadium").Activated:Fire()
	H.flush()
	H.ok(H.findText(gui, "Améliore le stade, la boutique"), "fiche du stade ouverte au toucher")
	byName(gui, "HelpTopic_faq_save").Activated:Fire()
	H.flush()
	H.ok(H.findText(gui, "ton club est sauvegardé"), "réponse ouverte au toucher")
	byName(gui, "HelpTopic_matches").Activated:Fire()
	H.flush()
	H.eq(H.findText(gui, "Joue des matchs de championnat"), nil, "fiche du contexte refermée au toucher")
	byName(gui, "HelpGo_stadium").Activated:Fire()
	H.flush()
	H.eq(DC.IsPanelOpen(), false, "panneau fermé par Y aller")
	H.eq(UI.CurrentTab(), "Stadium", "onglet du stade ouvert")

	-- « Y aller » vers un onglet encore verrouillé (0 match joué) : pas ouvert,
	-- le joueur apprend quand il s'ouvre (même message que la barre d'onglets).
	DC.OpenPanel("help")
	H.flush()
	byName(gui, "HelpTopic_creation").Activated:Fire()
	H.flush()
	byName(gui, "HelpGo_creation").Activated:Fire()
	H.flush()
	H.eq(UI.CurrentTab(), "Stadium", "onglet Création verrouillé : pas ouvert")
	H.ok(H.findText(gui, "s'ouvre après 6 matchs joués"), "message du verrou affiché")

	-- Rouvert depuis le stade : c'est la fiche du stade qui est en tête.
	DC.OpenPanel()
	H.flush()
	H.eq(DC.View(), "help", "l'Aide reste choisie")
	local stadium = byName(gui, "HelpTopic_stadium")
	H.ok(stadium and stadium.Text:find("📍 Ici", 1, true), "fiche du stade marquée « Ici »")

	-- Onglet Nouveautés du même panneau.
	byName(gui, "ViewNews").Activated:Fire()
	H.flush()
	H.eq(DC.View(), "news", "vue des Nouveautés")
	H.ok(H.findText(gui, "Se débloque après 3 matchs joués"), "découvertes et conditions")
	DC.ShowView("help")
	H.ok(byName(gui, "HelpTopic_bank"), "retour à l'Aide")

	-- « Y aller » d'une fiche de la ville : en ville, repère sur le guichet.
	byName(gui, "HelpTopic_bank").Activated:Fire()
	H.flush()
	H.ok(H.findText(gui, "un quart de chaque prime de match"), "fiche de la banque")
	byName(gui, "HelpGo_bank").Activated:Fire()
	H.flush()
	H.eq(DC.Tracked(), "bank", "repère sur la banque")
	local counter = nil
	for _, d in workspace:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("CityCounter") == "bank" then
			counter = d
		end
	end
	H.ok(counter, "guichet de la banque")
	p.Character.HumanoidRootPart.CFrame = CFrame.new(counter.CFrame.Position + Vector3.new(100, 0, 0))
	DC.UpdateMarker()
	H.ok(H.findText(gui, "📍 La banque · 100 m"), "repère avec le nom de la fiche")
	H.advance(2)
	H.flush()
	H.eq(DC.Tracked(), "bank", "repère gardé après un rafraîchissement")
	p.Character.HumanoidRootPart.CFrame = CFrame.new(counter.CFrame.Position + Vector3.new(4, 0, 0))
	DC.UpdateMarker()
	H.eq(DC.Tracked(), nil, "repère retiré une fois arrivé")

	-- Langue : l'Aide suit.
	UI.SetMenuOpen(false)
	DC.OpenPanel("help")
	UI.SetLanguage("pt")
	H.flush()
	H.ok(H.findText(gui, "❓ Ajuda do clube"), "titre en portugais")
	H.ok(H.findText(gui, "Perguntas frequentes"), "FAQ en portugais")
	H.eq(H.findText(gui, "Questions fréquentes"), nil, "plus de français")
	UI.SetLanguage("fr")
	H.flush()

	-- Une nouveauté à voir : le panneau s'ouvre sur elle, même si l'Aide était choisie.
	DC.ClosePanel()
	data.club.stats.played = 3 -- le centre-ville se débloque
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	DC.OpenPanel()
	H.flush()
	H.eq(DC.View(), "news", "nouveauté à voir d'abord")
	H.ok(byName(gui, "Discovery_city"), "découverte affichée")
	H.leave(p)
end)

H.finish()
