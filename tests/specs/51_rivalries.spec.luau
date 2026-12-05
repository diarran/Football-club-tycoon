-- Derbys et rivalités : un club devient un rival après 3 matchs contre lui
-- (ou tout de suite pour le club d'un joueur d'une division proche). Un match
-- contre un rival est un derby (au plus toutes les 10 min, tous rivaux confondus) :
-- billetterie +30 %, réputation et ferveur des supporters après une victoire,
-- bannière avant le match et au coup d'envoi, bilan sur l'accueil et au musée.
local S = H.boot(MODULES)
local Rivalry = mock.run(MODULES.Rivalry)
local Museum = mock.run(MODULES.Museum)
local Reputation = mock.run(MODULES.Reputation)
local Locale = mock.run(MODULES.Locale)
local MatchService, Config = S.MatchService, S.Config
local realSimulate = MatchService.Simulate

local function forceScore(mine: number?, theirs: number?)
	if mine == nil then
		MatchService.Simulate = realSimulate
		return
	end
	MatchService.Simulate = function(home, away, weather)
		local score = realSimulate(home, away, weather)
		score.homeGoals, score.awayGoals = mine, theirs
		score.events = {}
		return score
	end
end

local a = H.join(1, "Alice")
local b = H.join(2, "Bruno")
local dataA = S.PlayerDataService.GetData(a)
local dataB = S.PlayerDataService.GetData(b)
dataA.tutorial.completed = true

local function heal(data)
	data.club.divisionPoints = 0
	for _, footballer in data.squad do
		footballer.injuredUntil = 0
		footballer.suspended = 0
		footballer.energy = 100
	end
end

local function play(p, data, opponent: string, mine: number, theirs: number)
	heal(data)
	forceScore(mine, theirs)
	H.advance(Config.MATCH_COOLDOWN_SECONDS + 1)
	local before = #H.received(p, "MatchResult")
	H.fire(p, "RequestMatch", opponent, "Balanced")
	forceScore()
	local results = H.received(p, "MatchResult")
	H.ok(#results > before, "match joué contre " .. opponent)
	return results[#results][1]
end

H.test("règles : clés, rival après 3 matchs, divisions proches, délai entre deux derbys", function()
	H.eq(Rivalry.Key("ai", "D7"), "ai:D7:" .. S.Divisions.DEFAULT_RIVAL, "« ai » = club fictif par défaut")
	H.eq(Rivalry.Key("ai:2", "D5"), "ai:D5:2", "club fictif n° 2 de D5")
	H.eq(Rivalry.Key("player:42", "D5"), "player:42", "club d'un joueur")
	H.eq(Rivalry.Key("n'importe quoi", "D5"), nil, "adversaire inconnu")
	H.eq(Rivalry.Key(12, "D5"), nil, "pas une chaîne")
	local data = { rivalries = Rivalry.Default() }
	H.ok(not Rivalry.Check(data, "ai:D7:1", { now = 100 }).rival, "club fictif jamais rencontré : pas rival")
	for i = 1, Rivalry.RIVAL_MEETINGS do
		H.ok(Rivalry.Record(data, "ai:D7:1", "Racing Valrose", if i == 1 then "Win" else "Loss", { now = 100 + i }), "match noté")
	end
	local check = Rivalry.Check(data, "ai:D7:1", { now = 200 })
	H.ok(check.rival and check.derby, "après 3 matchs : rival, derby possible")
	Rivalry.Record(data, "ai:D7:1", "Racing Valrose", "Win", { derby = true, now = 300 })
	check = Rivalry.Check(data, "ai:D7:1", { now = 301 })
	H.ok(check.rival and not check.derby and check.waitLeft > 0, "pas deux derbys de suite contre le même rival")
	H.ok(Rivalry.Check(data, "ai:D7:1", { now = 300 + Rivalry.DERBY_COOLDOWN }).derby, "derby de nouveau après le délai")
	H.eq(data.rivalries.derbies, 1, "derbys comptés")
	H.eq(data.rivalries.derbyWins, 1, "derbys gagnés comptés")
	H.ok(Rivalry.Check(data, "player:9", { myDivision = "D5", theirDivision = "D4" }).rival, "joueur à 1 division : rival tout de suite")
	H.ok(not Rivalry.Check(data, "player:9", { myDivision = "D7", theirDivision = "D4" }).rival, "joueur loin : pas rival")
	H.eq(Rivalry.TicketBonus(1000), 300, "billetterie +30 %")
	local main = Rivalry.Main(data, "D7")
	H.eq(main and main.name, "Racing Valrose", "grand rival")
	H.eq(main and main.w, 2, "bilan du grand rival")
end)

H.test("championnat : derby contre un club fictif après 3 matchs, gains et bilan", function()
	dataA.club.division = "D7"
	local first = play(a, dataA, "ai", 1, 0)
	H.ok(first.rivalry and not first.rivalry.derby, "premier match : bilan mais pas derby")
	H.eq(first.rewards.derby, 0, "pas de bonus derby")
	play(a, dataA, "ai", 0, 0)
	local third = play(a, dataA, "ai", 0, 1)
	H.ok(third.rivalry.rival, "3e match : le club devient un rival")
	H.eq(third.rivalry.w .. "/" .. third.rivalry.d .. "/" .. third.rivalry.l, "1/1/1", "bilan 1 V 1 N 1 D")
	dataA.reputation.score = 20
	dataA.reputation.sincePress = 0
	local derby = play(a, dataA, "ai", 2, 1)
	H.ok(derby.rivalry.derby, "4e match : derby")
	H.ok(derby.replay == nil or derby.replay.derby == true, "bannière au coup d'envoi")
	H.eq(derby.rewards.derby, Rivalry.TicketBonus(derby.rewards.tickets), "billetterie +30 %")
	H.ok(derby.rewards.derby > 0, "bonus derby versé")
	H.eq(derby.reputation.delta, Reputation.Gains.Win + Reputation.Gains.derbyWin, "réputation : victoire + derby")
	H.eq(dataA.reputation.mood, Reputation.MOOD_MAX, "supporters enflammés pour le match suivant")
	local again = play(a, dataA, "ai", 1, 0)
	H.ok(not again.rivalry.derby, "pas de nouveau derby tout de suite")
	H.eq(again.rewards.derby, 0, "pas de bonus derby")
	H.eq(dataA.rivalries.derbies, 1, "un derby joué")
end)

H.test("club d'un autre joueur d'une division proche : derby dès le premier match, seul l'hôte est modifié", function()
	dataA.club.division = "D7"
	dataB.club.division = "D6"
	local bBefore = dataB.rivalries and dataB.rivalries.clubs and next(dataB.rivalries.clubs)
	H.advance(Rivalry.DERBY_COOLDOWN + 1) -- un derby vient d'être joué (délai commun à tous les rivaux)
	local result = play(a, dataA, "player:2", 3, 0)
	H.ok(result.rivalry.derby, "derby dès le premier match")
	H.ok(result.rewards.derby > 0, "bonus derby")
	H.eq(dataA.rivalries.clubs["player:2"].w, 1, "victoire notée")
	H.eq(dataB.rivalries and dataB.rivalries.clubs and next(dataB.rivalries.clubs), bBefore, "profil de l'adversaire jamais touché")
	dataB.club.division = "D3"
	H.advance(Rivalry.DERBY_COOLDOWN + 1)
	local far = play(a, dataA, "player:2", 1, 1)
	H.ok(not far.rivalry.derby, "division lointaine, 2 matchs seulement : pas de derby")
	dataB.club.division = "D7"
end)

H.test("instantané, musée et anciens profils", function()
	S.PlayerDataService.MarkChanged(a)
	H.flush()
	local snap = MatchService.RivalrySnapshot(a, dataA)
	H.ok(#snap.top >= 1, "rivaux listés")
	H.eq(snap.derbies, dataA.rivalries.derbies, "derbys dans l'instantané")
	H.ok(snap.clubs["player:2"] ~= nil, "bilan par club")
	local found = false
	for _, line in Museum.BoardLines(dataA) do
		if line.key == "museum.board.rival" then
			found = true
		end
	end
	H.ok(found, "grand rival sur le tableau du musée")
	H.ok(#Museum.BoardLines(dataA) <= 15, "le tableau tient sur le panneau")
	local lines = Museum.BoardLines({ club = { division = "D7", stats = {} }, trophies = { titles = {} } })
	local none = false
	for _, line in lines do
		none = none or line.key == "museum.board.rivalNone"
	end
	H.ok(none, "pas encore de grand rival")
	-- Valeurs abîmées ou ancien profil.
	local clean = Rivalry.Sanitize({
		derbies = -3,
		derbyWins = 0 / 0,
		clubs = { ["ai:D7:1"] = { name = string.rep("x", 80), w = "3", d = 2.7, l = math.huge }, ["pirate"] = { w = 1 } },
	})
	H.eq(clean.derbies, 0, "derbys réparés")
	H.eq(clean.derbyWins, 0, "NaN réparé")
	H.eq(clean.clubs.pirate, nil, "clé inconnue retirée")
	H.eq(#clean.clubs["ai:D7:1"].name, Rivalry.MAX_NAME, "nom raccourci")
	H.eq(clean.clubs["ai:D7:1"].d, 2, "entier")
	H.eq(clean.clubs["ai:D7:1"].l, 0, "infini réparé")
	H.eq(Rivalry.Sanitize(nil).derbies, 0, "ancien profil")
	local many = Rivalry.Default()
	for i = 1, Rivalry.MAX_CLUBS + 10 do
		Rivalry.Record({ rivalries = many }, "player:" .. i, "Club " .. i, "Win", { now = i })
	end
	local kept = 0
	for _ in many.clubs do
		kept += 1
	end
	H.eq(kept, Rivalry.MAX_CLUBS, "les plus anciens bilans partent")
	H.ok(many.clubs["player:" .. (Rivalry.MAX_CLUBS + 10)] ~= nil, "le plus récent est gardé")
end)

H.test("textes : rivalités et derbys dans les 4 langues", function()
	local keys = {
		"rivalry.title", "rivalry.none", "rivalry.line", "rivalry.derbies", "rivalry.help", "rivalry.banner",
		"rivalry.nextDerby", "rivalry.record", "rivalry.resultRecord", "rivalry.derbyWon", "rivalry.derbyPlayed",
		"result.derbyBonus", "replay.derby", "museum.board.rival", "museum.board.rivalNone",
	}
	for _, lang in { "fr", "en", "es", "pt" } do
		local dict = Locale.Strings[lang]
		for _, key in keys do
			H.ok(type(dict[key]) == "string" and dict[key] ~= "", lang .. " : " .. key)
		end
	end
end)

H.test("interface : bannière DERBY avant le match, carte Rivalités, ligne du résultat", function()
	dataA.onboarding.done = true
	dataA.club.division = "D7"
	dataB.club.division = "D7"
	H.advance(Rivalry.DERBY_COOLDOWN + 1)
	S.PlayerDataService.MarkChanged(a)
	H.flush()
	H.clearSent()
	local gui = H.startClient(MODULES, a)
	local UI = mock.run(MODULES.Client_UIController)
	local welcome = H.findText(gui, "Super !", "TextButton")
	if welcome then
		welcome.Activated:Fire()
		H.flush()
	end
	UI.SetMenuOpen(true)
	UI.OpenTab("Home")
	H.ok(H.findText(gui, "Rivalités"), "carte Rivalités sur l'accueil")
	H.ok(H.findText(gui, "Derbys joués :"), "derbys joués")
	H.ok(H.findText(gui, "V · ") ~= nil, "bilan d'un rival")
	UI.OpenTab("Matches")
	H.ok(H.findText(gui, "🔥 DERBY · billetterie +30 %"), "bannière derby avant le match")
	H.ok(H.findText(gui, "Bilan : "), "bilan sous le nom de l'adversaire")
	UI.SetMenuOpen(false)
	play(a, dataA, "player:2", 2, 0)
	H.frames(5)
	local skip = H.findText(gui, "Passer", "TextButton")
	if skip then
		skip.Activated:Fire()
		H.flush()
	end
	H.ok(H.findText(gui, "🔥 Derby gagné !"), "derby gagné dans le résultat")
	H.ok(H.findText(gui, "Derby (billetterie) : +"), "gain du derby dans le résultat")
end)
