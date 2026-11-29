-- Ligues privées entre amis : code à partager, membres de plusieurs serveurs
-- (DataStore), saison de 7 journées (une par jour) simulée avec la photo de
-- chaque club, classement, primes plafonnées versées une seule fois, trophée
-- au musée, départ / retrait, code admin, pannes, anciens profils, client.
local S = H.boot(MODULES)
local Service = mock.run(MODULES.PrivateLeagueService)
local League = mock.run(MODULES.PrivateLeague)
local Trophies, Daily = S.Trophies, S.Daily
local MatchService = S.MatchService

local a = H.join(1, "Alice")
local b = H.join(2, "Bruno")
local da = S.PlayerDataService.GetData(a)
local db = S.PlayerDataService.GetData(b)
local store = H.getStore(League.RECORD_STORE)

local realSimulate = MatchService.Simulate
local function forceScore(home: number?, away: number?)
	if home == nil then
		MatchService.Simulate = realSimulate
		return
	end
	MatchService.Simulate = function(h, w, weather)
		local score = realSimulate(h, w, weather)
		score.homeGoals, score.awayGoals = home, away
		return score
	end
end

local function snap(player, data)
	return S.PlayerDataService.BuildSnapshot(player).league
end

-- Membre venu d'un autre serveur : écrit directement dans la ligue.
local function foreignMember(code: string, userId: number, name: string)
	local squad = {}
	for i, position in { "GK", "DEF", "MID", "MID", "ATT" } do
		table.insert(squad, { n = "Joueur " .. i, p = position, r = 55 })
	end
	local record = store.data[code]
	table.insert(record.members, {
		u = userId,
		n = name,
		d = "D6",
		snap = { u = userId, n = name, d = "D6", s = squad, t = "Counter", b = 0 },
		at = os.time(),
	})
end

local code

H.test("règles : code lisible, primes modestes, calendrier complet", function()
	H.eq(League.NormalizeCode(" ab-c2 3d "), "ABC23D", "minuscules, espaces et tiret acceptés")
	H.eq(League.NormalizeCode("ABCDE"), nil, "trop court")
	H.eq(League.NormalizeCode("ABCDE0"), nil, "0 interdit (confusion avec O)")
	H.eq(League.NormalizeCode(42), nil, "pas une chaîne")
	H.eq(League.ROUNDS, 7, "7 journées")
	H.eq(#League.Fixtures(1), 4, "4 matchs par journée")
	H.ok(League.WeeklyCap("D1") <= 3000, "plafond D1 modeste : " .. League.WeeklyCap("D1"))
	H.ok(League.WeeklyCap("D1") < mock.run(MODULES.EuroCup).MaxReward("D1") / 3, "bien moins que la Coupe d'Europe")
end)

H.test("création : code de 6 caractères, ligue enregistrée, carte à jour", function()
	H.fire(a, "RequestLeague", "create")
	code = da.league.code
	H.eq(#code, 6, "code donné")
	H.ok(H.lastNotify(a):find(code, 1, true), "code annoncé")
	local record = store.data[code]
	H.ok(record ~= nil, "ligue dans le DataStore")
	H.eq(record.owner, 1, "créateur")
	H.eq(#record.members, 1, "un membre")
	H.ok(record.members[1].snap ~= nil, "photo du club enregistrée (D7 acceptée)")
	local league = snap(a)
	H.eq(league.code, code, "code dans la carte")
	H.ok(league.isOwner, "créateur")
	H.eq(league.status, "waiting", "en attente")
	H.ok(not league.canStart, "pas seul")
	H.fire(a, "RequestLeague", "create")
	H.ok(H.lastNotify(a):find("déjà dans une ligue"), "une seule ligue à la fois")
end)

H.test("rejoindre : code tapé en minuscules, code inconnu, déjà membre", function()
	H.fire(b, "RequestLeague", "join", "zzzzzz")
	H.ok(H.lastNotify(b):find("Aucune ligue"), "code inconnu")
	H.fire(b, "RequestLeague", "join", "12")
	H.ok(H.lastNotify(b):find("6 caractères"), "code mal formé")
	H.eq(db.league.code, "", "pas inscrit")
	H.fire(b, "RequestLeague", "join", string.lower(code))
	H.eq(db.league.code, code, "inscrit")
	H.eq(#store.data[code].members, 2, "2 membres")
	H.ok(snap(a).canStart, "lançable à 2")
	H.fire(b, "RequestLeague", "join", code)
	H.ok(H.lastNotify(b):find("déjà dans cette ligue"), "pas deux fois")
	H.eq(#store.data[code].members, 2, "toujours 2")
end)

H.test("ligue complète : 8 clubs au plus", function()
	for i = 1, 6 do
		foreignMember(code, 100 + i, "Club ami " .. i)
	end
	local c = H.join(3, "Chloé")
	H.fire(c, "RequestLeague", "join", code)
	H.ok(H.lastNotify(c):find("complète"), "refusé")
	H.eq(S.PlayerDataService.GetData(c).league.code, "", "pas inscrit")
	H.leave(c)
	-- On garde 2 clubs d'autres serveurs pour la suite.
	local record = store.data[code]
	while #record.members > 4 do
		table.remove(record.members)
	end
end)

H.test("membres d'autres serveurs visibles après la relecture", function()
	H.advance(League.REFRESH_SECONDS + 20)
	local league = snap(a)
	H.eq(#league.members, 4, "4 clubs dont 2 d'autres serveurs")
	local names = {}
	for _, m in league.members do
		names[m.name] = true
	end
	H.ok(names["Club ami 1"] and names["Club ami 2"], "clubs lointains")
end)

H.test("lancement : 8 places complétées par des clubs fictifs, 1re journée 10 min après", function()
	forceScore(2, 1)
	local coinsA = da.coins
	H.fire(a, "RequestLeague", "start")
	local season = store.data[code].season
	H.ok(season ~= nil, "saison lancée")
	H.eq(#season.slots, 8, "8 places")
	local humans = 0
	for _, slot in season.slots do
		if slot.kind == "club" then
			humans += 1
		end
	end
	H.eq(humans, 4, "4 vrais clubs, 4 fictifs")
	H.eq(snap(b).status, "running", "en cours pour l'autre membre aussi")
	H.fire(b, "RequestLeague", "start")
	H.ok(H.lastNotify(b):find("en cours"), "pas deux saisons à la fois")
	H.advance(5 * 60)
	H.eq(#store.data[code].season.results, 0, "pas encore de journée")
	H.advance(6 * 60)
	local results = store.data[code].season.results
	H.eq(#results, 1, "journée 1 jouée une fois")
	H.eq(#results[1], 4, "4 matchs")
	local league = snap(a)
	H.eq(league.played, 1, "carte : 1 journée")
	H.eq(#league.standings, 8, "classement de 8")
	H.ok(league.lastResults and league.lastResults[1].mine, "mon match en tête des résultats")
	local mine = league.lastResults[1]
	local won = (mine.home == da.club.name and mine.hg > mine.ag) or (mine.away == da.club.name and mine.ag > mine.hg)
	H.eq(da.coins - coinsA, if won then League.Reward("win", da.club.division) else 0, "prime de la journée (victoire seulement)")
	H.eq(da.league.paid[1].n, 1, "journée 1 notée payée")
	local paid = da.coins
	H.advance(League.REFRESH_SECONDS * 3)
	H.eq(da.coins, paid, "pas payé deux fois")
	H.eq(#store.data[code].season.results, 1, "toujours 1 journée")
end)

H.test("journée déjà jouée par un autre serveur : résultats lus, pas rejoués", function()
	local season = store.data[code].season
	local list = {}
	for _, pair in League.Fixtures(2) do
		table.insert(list, { a = pair[1], b = pair[2], ga = 0, gb = 0 })
	end
	season.results[2] = list
	H.advance(League.ROUND_SECONDS)
	local results = store.data[code].season.results
	H.eq(results[2][1].ga, 0, "résultat de l'autre serveur gardé")
	H.eq(results[2][1].gb, 0, "nul gardé")
end)

H.test("absence de plusieurs jours : journées rattrapées, saison finie, trophée et podium", function()
	forceScore(3, 0)
	local before = da.club.stats.leaguesWon
	H.leave(a)
	H.advance(League.ROUND_SECONDS * 6)
	a = H.join(1, "Alice")
	da = S.PlayerDataService.GetData(a)
	H.advance(30)
	local season = store.data[code].season
	H.eq(#season.results, 7, "7 journées jouées")
	local league = snap(a)
	H.eq(league.status, "done", "saison terminée")
	H.ok(league.myPlace ~= nil, "ma place")
	local champion = league.standings[1]
	H.ok(champion.pts >= league.standings[2].pts, "classement trié")
	local winners = da.club.stats.leaguesWon + S.PlayerDataService.GetData(b).club.stats.leaguesWon
	H.ok(winners <= before + 1 + 1, "un seul titre par saison")
	H.ok(da.league.weekCoins <= League.WeeklyCap(da.club.division), "plafond de la semaine respecté")
	-- Le titre donne bien le trophée du musée.
	local stats = table.clone(da.club.stats)
	stats.leaguesWon = 1
	local found = false
	for _, t in Trophies.Earned("D7", stats, 0) do
		if t.id == "league_1" then
			found = true
		end
	end
	H.ok(found, "trophée Ligue privée")
	H.ok(snap(a).canStart, "nouvelle saison possible")
	forceScore()
end)

H.test("plafond par semaine : jamais plus que la limite", function()
	H.fire(a, "RequestLeague", "start")
	da.league.week = Daily.SeasonId(os.time())
	da.league.weekCoins = League.WeeklyCap(da.club.division) - 5
	local coins = da.coins
	forceScore(4, 0)
	H.advance(League.FIRST_ROUND_DELAY + 60)
	H.eq(#store.data[code].season.results, 1, "1re journée jouée")
	H.ok(da.coins - coins <= 5, "au plus 5 FC de plus : " .. (da.coins - coins))
	H.ok(da.league.weekCoins <= League.WeeklyCap(da.club.division), "compteur de la semaine")
	forceScore()
end)

H.test("retrait par le créateur et départ : profils libérés, créateur remplacé", function()
	H.fire(b, "RequestLeague", "kick", 1)
	H.ok(H.lastNotify(b):find("Seul le créateur"), "seul le créateur retire")
	H.fire(a, "RequestLeague", "kick", 2)
	H.eq(db.league.code, "", "Bruno libéré tout de suite")
	H.ok(H.lastNotify(b):find("ne fais plus partie"), "Bruno prévenu")
	-- Retrait fait depuis un autre serveur : vu à la relecture.
	H.fire(b, "RequestLeague", "join", code)
	local record = store.data[code]
	for i, m in record.members do
		if m.u == 2 then
			table.remove(record.members, i)
		end
	end
	H.advance(League.REFRESH_SECONDS + 20)
	H.eq(db.league.code, "", "retrait vu depuis un autre serveur")
	H.fire(a, "RequestLeague", "leave")
	H.eq(da.league.code, "", "Alice est partie")
	H.ok(store.data[code].owner ~= 1, "nouveau créateur")
end)

H.test("code admin : ligues fermées en mode illimité", function()
	da.admin.unlimited = true
	H.fire(a, "RequestLeague", "create")
	H.ok(H.lastNotify(a):find("illimité"), "refusé")
	H.eq(da.league.code, "", "pas de ligue")
	H.ok(snap(a).locked, "carte verrouillée")
	da.admin.unlimited = false
end)

H.test("panne du DataStore : message clair, rien de cassé", function()
	store.failNext = 20
	H.fire(a, "RequestLeague", "create")
	H.ok(H.lastNotify(a):find("injoignable"), "message")
	H.eq(da.league.code, "", "pas de ligue à moitié créée")
	store.failNext = 0
	H.fire(a, "RequestLeague", "create")
	H.eq(#da.league.code, 6, "fonctionne de nouveau")
	H.fire(a, "RequestLeague", "nimportequoi", { 1 })
	H.fire(a, "RequestLeague", "kick", "abc")
	H.fire(a, "RequestLeague", "join", { bad = true })
	H.eq(#H.errors, 0, "valeurs invalides ignorées")
end)

H.test("ancien profil ou valeurs abîmées : réparés", function()
	da.league = { code = 5, paid = "x", weekCoins = 0 / 0 }
	da.club.stats.leaguesWon = nil
	local league = snap(a)
	H.eq(league.code, "", "code réparé")
	H.eq(da.club.stats.leaguesWon, 0, "compteur réparé")
	H.eq(type(da.league.paid), "table", "primes réparées")
	-- Ligue abîmée dans le DataStore : ignorée sans erreur.
	store.data.ABCDEF = { code = "ABCDEF", members = "oops", season = { n = 1, slots = 3 } }
	H.fire(a, "RequestLeague", "join", "ABCDEF")
	H.eq(da.league.code, "ABCDEF", "liste illisible remplacée par une liste propre")
	H.eq(store.data.ABCDEF.season, nil, "saison illisible oubliée")
	H.fire(a, "RequestLeague", "leave")
	H.eq(#H.errors, 0, "aucune erreur")
end)

H.test("client : carte de l'onglet Classement, créer et rejoindre", function()
	local c = H.join(4, "Dora")
	local gui = H.startClient(MODULES, c)
	local UI = mock.run(MODULES.Client_UIController)
	UI.SetMenuOpen(true)
	UI.OpenTab("Ranking")
	H.flush()
	H.ok(H.findText(gui, "Ligue privée entre amis"), "carte affichée")
	H.click(gui, "Créer une ligue")
	local dc = S.PlayerDataService.GetData(c)
	H.eq(#dc.league.code, 6, "ligue créée depuis le bouton")
	H.flush()
	H.ok(H.findText(gui, dc.league.code), "code affiché")
	H.ok(H.findText(gui, "Quitter la ligue"), "bouton Quitter")
	H.click(gui, "Quitter la ligue")
	H.eq(dc.league.code, "", "parti")
end)
