-- Musée du club : vrais trophées en 3D (forme selon le trophée, du plus
-- prestigieux au moins prestigieux), plaques avec leur nom, tableau du palmarès
-- (titres, coupes, bilan, plus large victoire, meilleurs buteurs) mis à jour
-- après chaque match sans reconstruire le terrain, bonus des visiteurs,
-- anciens profils et textes dans les 4 langues.
local S = H.boot(MODULES)
local store = H.getStore(S.Config.DATASTORE_NAME)
local Campus = mock.run(MODULES.Campus)
local Museum = mock.run(MODULES.Museum)
local Npc = mock.run(MODULES.Npc)
local Trophies = mock.run(MODULES.Trophies)
local Locale = mock.run(MODULES.Locale)
local WorldBuilder = mock.run(MODULES.WorldBuilder)
local SupporterService = mock.run(MODULES.SupporterService)

local function campusRequest(p, ...)
	H.advance(Campus.MOVE_COOLDOWN + 1)
	H.fire(p, "RequestCampus", ...)
	local message, kind = H.lastNotify(p)
	return kind == "success", message
end

local function play(p)
	H.advance(S.Config.MATCH_COOLDOWN_SECONDS + 1)
	local before = #H.received(p, "MatchResult")
	H.fire(p, "RequestMatch", "ai", "Balanced")
	local results = H.received(p, "MatchResult")
	return if #results > before then results[#results][1] else nil
end

local function find(root, name)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

local function findAll(root, name)
	local list = {}
	for _, d in root:GetDescendants() do
		if d.Name == name then
			table.insert(list, d)
		end
	end
	return list
end

-- Texte des lignes du tableau (clé + texte), dans l'ordre.
local function boardTexts(panel)
	local gui = panel:FindFirstChild("Palmares")
	local list = {}
	if not gui then
		return list
	end
	local i = 1
	while gui:FindFirstChild("Line" .. i) do
		local label = gui:FindFirstChild("Line" .. i)
		table.insert(list, { key = label:GetAttribute("TextKey"), text = label.Text })
		i += 1
	end
	return list
end

local function hasLine(lines, key)
	for _, line in lines do
		if line.key == key then
			return line
		end
	end
	return nil
end

H.test("vitrines : les plus beaux trophées d'abord, une forme 3D par sorte de trophée", function()
	local earned = Trophies.Earned("D1", { wins = 60, cupsWon = 1, euroWon = 1, seasonsWon = 1, tournamentsWon = 1 }, 2)
	local exhibits = Museum.Exhibits(earned)
	H.eq(#exhibits, #earned, "tous les trophées sont listés")
	H.eq(exhibits[1].id, "euro_1", "coupe d'Europe en premier")
	H.eq(exhibits[1].shape, "euro", "forme coupe d'Europe")
	H.eq(exhibits[2].id, "title_2", "dernier titre de D1 ensuite")
	H.eq(exhibits[2].shape, "league", "forme titre de champion")
	H.eq(exhibits[3].id, "title_1", "premier titre")
	H.eq(exhibits[4].id, "cups_1", "coupe nationale")
	H.eq(exhibits[4].shape, "cup", "forme coupe nationale")
	H.eq(exhibits[5].shape, "star", "saison gagnée")
	H.eq(exhibits[7].id, "promotion_D1", "montée en D1 avant les autres montées")
	H.eq(exhibits[7].shape, "shield", "forme bouclier")
	H.eq(exhibits[#exhibits].shape, "shield", "petites montées au fond")
	H.eq(Museum.Cases(0), 0, "pas de musée")
	H.eq(Museum.Cases(1), 4, "4 vitrines")
	H.eq(Museum.Cases(3), 12, "12 vitrines")
	H.eq(Museum.Cases(9), 12, "niveau borné")
	H.eq(#Museum.Exhibits(nil), 0, "aucun trophée")
	H.eq(#Museum.Exhibits({ "abîmé", 3 }), 0, "entrées abîmées ignorées")
end)

H.test("buteurs et plus large victoire : comptés pour le club seulement, profil gardé petit", function()
	local data = { club = { division = "D7", stats = {} }, trophies = { titles = 0 } }
	local events = {
		{ side = "home", scorer = "Diallo" },
		{ side = "away", scorer = "Rival" },
		{ side = "home", scorer = "Diallo" },
		{ side = "home", scorer = "Martin" },
		{ side = "home", scorer = "?" },
	}
	H.ok(Museum.RecordMatch(data, events, "home", 4, 1), "tableau changé")
	local top = Museum.TopScorers(data)
	H.eq(#top, 2, "2 buteurs du club (pas l'adversaire, pas « ? »)")
	H.eq(top[1].n, "Diallo", "meilleur buteur")
	H.eq(top[1].g, 2, "2 buts")
	H.eq(data.museum.bestWin.gf, 4, "plus large victoire")
	H.eq(data.museum.bestWin.ga, 1, "plus large victoire (encaissés)")
	Museum.RecordMatch(data, {}, "home", 2, 0)
	H.eq(data.museum.bestWin.gf, 4, "4-1 reste devant 2-0 (même écart, plus de buts)")
	Museum.RecordMatch(data, {}, "home", 5, 0)
	H.eq(data.museum.bestWin.gf, 5, "5-0 bat 4-1")
	H.eq(Museum.RecordMatch(data, {}, "home", 0, 3), false, "défaite sans buteur : rien ne change")
	-- Côté extérieur (équipe B) : seuls ses buts comptent.
	Museum.RecordMatch(data, { { side = "away", scorer = "Martin" }, { side = "home", scorer = "Diallo" } }, "away", 1, 1)
	H.eq(Museum.TopScorers(data, 5)[2].g, 2, "but à l'extérieur compté")
	-- Au plus MAX_SCORERS buteurs : le moins prolifique laisse sa place.
	for i = 1, Museum.MAX_SCORERS + 5 do
		Museum.RecordMatch(data, { { side = "home", scorer = "Jeune " .. i } }, "home", 1, 0)
	end
	H.eq(#data.museum.scorers, Museum.MAX_SCORERS, "liste plafonnée")
	H.eq(Museum.TopScorers(data)[1].n, "Diallo", "les grands buteurs restent")
	-- Profil abîmé.
	local clean = Museum.Sanitize({ scorers = { { n = "", g = 3 }, { n = "Ok", g = -2 }, "x", { n = "Bon", g = 7.6 } }, bestWin = { gf = 1, ga = 4 } })
	H.eq(#clean.scorers, 1, "entrées invalides retirées")
	H.eq(clean.scorers[1].g, 7, "nombre entier")
	H.eq(clean.bestWin.gf, 0, "« victoire » perdue retirée")
	H.eq(#Museum.Sanitize(nil).scorers, 0, "profil sans musée")
end)

H.test("bonus des visiteurs : un peu plus quand les vitrines sont pleines, plafonné", function()
	H.eq(Npc.MuseumSpend(0, 30), 0, "pas de musée, pas d'argent")
	H.eq(Npc.MuseumSpend(1), 10, "musée vide : prix d'avant")
	H.eq(Npc.MuseumSpend(1, 0), 10, "aucun trophée")
	H.eq(Npc.MuseumSpend(1, 30), 12, "4 vitrines pleines : +2")
	H.eq(Npc.MuseumSpend(2, 30), 18, "8 vitrines pleines : +4")
	H.eq(Npc.MuseumSpend(3, 30), 24, "12 vitrines pleines : +6")
	H.eq(Npc.MuseumSpend(3, 3), 19, "3 trophées : +1")
	local perHour = 3600 / Npc.VISIT_INTERVAL * Museum.VISIT_BONUS_MAX
	H.ok(perHour <= 500, "au plus " .. perHour .. " FC Coins de plus par heure")
end)

H.test("musée en jeu : trophées, plaques, tableau du palmarès mis à jour après un match", function()
	local p = H.join(1, "Conservateur")
	local data = S.PlayerDataService.GetData(p)
	data.missions.list = {}
	data.onboarding.done = true
	data.club.division = "D3"
	data.club.stats.cupsWon = 1
	data.coins = 10000000
	campusRequest(p, "unlock", 1)
	H.ok(campusRequest(p, "build", "Museum", 1, 0), "musée construit")
	local plot = WorldBuilder.getPlot(S.ClubService.GetSlot(p))
	local museum = find(plot.Campus, "Museum")
	H.ok(museum, "musée dans le décor")
	local count = Museum.TrophyCount(data)
	H.eq(count, 5, "4 montées + 1 coupe nationale")
	H.eq(museum:GetAttribute("Exhibits"), 4, "4 vitrines remplies sur 4")
	-- Coupe nationale (forme « cup ») exposée en premier, avec sa plaque.
	H.ok(find(museum, "TrophyBody"), "coupe nationale en 3D")
	local plaques = findAll(museum, "VitrinePlaque")
	H.eq(#plaques, 4, "une plaque par vitrine")
	local first = plaques[1]:FindFirstChild("LabelFront"):FindFirstChild("Text").Text
	H.eq(first, Locale.T(Locale.DEFAULT, "trophy.cupsWon", { value = 1 }), "nom du trophée sur la plaque")
	-- Tableau du palmarès.
	local panel = find(museum, "PalmaresBoard")
	H.ok(panel, "tableau du palmarès")
	local lines = boardTexts(panel)
	H.eq(lines[1].key, "museum.board.title", "titre")
	H.eq(hasLine(lines, "museum.board.cups").text, Locale.T(Locale.DEFAULT, "museum.board.cups", { n = 1 }), "coupes nationales")
	H.ok(hasLine(lines, "museum.board.scorersNone"), "aucun buteur au début")
	H.ok(WorldBuilder.countParts(museum) <= 130, "budget du musée niveau 1 : " .. WorldBuilder.countParts(museum))
	-- Matchs de championnat : les buteurs arrivent sur le tableau, sans reconstruire le terrain.
	local goals = 0
	for _ = 1, 12 do
		-- Effectif de D7 en D3 : renforcé et reposé pour être sûr de marquer.
		for _, footballer in data.squad do
			footballer.rating = 95
			footballer.energy = 100
		end
		local result = play(p)
		if result then
			goals += result.homeGoals or 0
		end
		if goals > 0 then
			break
		end
	end
	H.ok(goals > 0, "au moins un but marqué")
	H.eq(WorldBuilder.getPlot(S.ClubService.GetSlot(p)), plot, "même terrain (pas de reconstruction)")
	local total = 0
	for _, entry in data.museum.scorers do
		total += entry.g
	end
	H.eq(total, goals, "chaque but du club compté une fois")
	lines = boardTexts(find(plot.Campus, "PalmaresBoard"))
	H.ok(hasLine(lines, "museum.board.scorer"), "meilleur buteur affiché")
	H.eq(hasLine(lines, "museum.board.scorersNone"), nil, "plus de « aucun but »")
	-- Rien ne change : le tableau n'est pas refait.
	H.eq(S.ClubService.RefreshMuseumBoard(p), false, "tableau inchangé")
	-- Musée amélioré au niveau 3 : 12 vitrines et le plus beau trophée en géant.
	H.ok(campusRequest(p, "upgrade", "Museum"), "niveau 2")
	H.ok(campusRequest(p, "upgrade", "Museum"), "niveau 3")
	plot = WorldBuilder.getPlot(S.ClubService.GetSlot(p))
	museum = find(plot.Campus, "Museum")
	H.eq(museum:GetAttribute("Level"), 3, "niveau 3D")
	H.eq(#findAll(museum, "VitrinePlaque"), 12, "12 vitrines")
	H.eq(museum:GetAttribute("Exhibits"), 5, "5 trophées exposés")
	H.ok(WorldBuilder.countParts(museum) <= 260, "budget du musée niveau 3 : " .. WorldBuilder.countParts(museum))
	-- Les supporters dépensent un peu plus.
	local visits = SupporterService.VisitsFor(data)
	H.eq(visits[2].coins, Npc.MuseumSpend(3) + 2, "5 trophées exposés : +2 par visite")
	H.leave(p)
end)

H.test("coupe nationale : buts et victoire comptent pour le musée", function()
	local p = H.join(2)
	local data = S.PlayerDataService.GetData(p)
	data.missions.list = {}
	local function scored()
		local total = 0
		for _, entry in data.museum.scorers do
			total += entry.g
		end
		return total
	end
	local played, goals = 0, 0
	for _ = 1, 8 do
		H.advance(3600)
		local before, count = scored(), #data.cup.history
		H.fire(p, "RequestCupMatch", "Balanced")
		if #data.cup.history > count then
			local last = data.cup.history[#data.cup.history]
			played += 1
			goals += last.myGoals
			H.eq(scored() - before, last.myGoals, "buts de ce match de coupe comptés une fois")
		end
		if goals > 0 then
			break
		end
	end
	H.ok(played >= 1, "au moins un match de coupe joué")
	H.leave(p)
end)

H.test("ancien profil sans musée : réparé au chargement, sauvegardé ensuite", function()
	local p = H.join(3)
	local data = S.PlayerDataService.GetData(p)
	H.leave(p)
	H.advance(5)
	data.museum = nil
	store.data["player_3"] = { data = data, lock = nil }
	p = H.join(3)
	local loaded = S.PlayerDataService.GetData(p)
	H.ok(type(loaded.museum) == "table" and type(loaded.museum.scorers) == "table", "musée ajouté")
	H.eq(loaded.museum.bestWin.gf, 0, "pas encore de victoire")
	H.leave(p)
	H.advance(5)
	data.museum = { scorers = "abîmé", bestWin = { gf = "x", ga = -1 } }
	store.data["player_3"] = { data = data, lock = nil }
	p = H.join(3)
	loaded = S.PlayerDataService.GetData(p)
	H.eq(#loaded.museum.scorers, 0, "liste abîmée réparée")
	H.eq(loaded.museum.bestWin.gf, 0, "nombre abîmé réparé")
	H.checkSerializable(loaded.museum, "data.museum", false)
	H.leave(p)
end)

H.test("textes du musée dans les 4 langues, avec les mêmes variables", function()
	local data = { club = { division = "D1", stats = { played = 10, wins = 7, goalsFor = 20, cupsWon = 2 } }, trophies = { titles = 1 } }
	Museum.RecordMatch(data, { { side = "home", scorer = "Diallo" } }, "home", 3, 0)
	local lines = Museum.BoardLines(data)
	H.ok(#lines >= 11, "lignes du tableau")
	for _, lang in Locale.SUPPORTED do
		for _, line in lines do
			local text = Locale.Strings[lang][line.key]
			H.ok(type(text) == "string" and text ~= "", lang .. " : " .. line.key)
			H.eq(string.find(Locale.T(lang, line.key, line.params), "{", 1, true), nil, lang .. " : variables remplies pour " .. line.key)
		end
		H.ok(Locale.Strings[lang]["museum.caseEmpty"], lang .. " : vitrine vide")
		H.ok(Locale.Strings[lang]["museum.board.title"], lang .. " : titre")
	end
	H.eq(Locale.T("fr", "museum.board.scorer", { rank = 1, name = "Diallo", goals = 1 }), "1. Diallo · 1", "ligne de buteur")
end)

H.finish()
