-- Passe de stabilité (30/11/2026) des interviews d'après-match (#67) et de
-- leurs liens avec la conférence de presse, la réputation, l'énergie et la
-- billetterie : moral appliqué après la récupération d'énergie, bonus de
-- billetterie plafonnés ensemble, question retrouvée après une déconnexion,
-- textes plus justes (championnat, question expirée).
local S = H.boot(MODULES)
local Reputation = mock.run(MODULES.Reputation)
local ReputationService = S.ReputationService or mock.run(MODULES.ReputationService)
local MatchService, Config, Locale = S.MatchService, S.Config, S.Locale
local PlayerConfig = mock.run(MODULES.PlayerConfig)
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

local p = H.join(1, "Testeur")
local data = S.PlayerDataService.GetData(p)
data.tutorial.completed = true

local function heal()
	data.club.division = "D7"
	data.club.divisionPoints = 0
	for _, footballer in data.squad do
		footballer.injuredUntil = 0
		footballer.suspended = 0
		footballer.energy = 100
	end
end

local function play(mine: number, theirs: number)
	heal()
	forceScore(mine, theirs)
	H.advance(Config.MATCH_COOLDOWN_SECONDS + 1)
	H.fire(p, "RequestMatch", "ai", "Balanced")
	forceScore()
	local results = H.received(p, "MatchResult")
	return results[#results][1]
end

local function reset()
	data.reputation.score = 20
	data.reputation.pending = { id = 0, topic = "", at = 0 }
	data.reputation.buzz = { kind = "", matches = 0 }
	data.reputation.sincePress = 0
	data.reputation.streak = 0
	data.reputation.provocative = false
	data.reputation.mood = 0
end

local function findNamed(root, name: string)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

H.test("réponse critique : le « -5 » n'est pas effacé par la récupération en attente", function()
	reset()
	play(0, 1)
	for _, footballer in data.squad do
		footballer.energy = PlayerConfig.MAX_ENERGY
	end
	H.advance(10 * 60) -- le joueur répond 10 minutes plus tard (la question tient 15 min)
	H.fire(p, "RequestPressAnswer", "critical")
	H.eq(data.reputation.pending.id, 0, "réponse acceptée")
	for _, footballer in data.squad do
		H.eq(footballer.energy, PlayerConfig.MAX_ENERGY - 5, "joueurs vexés : énergie -5 même après une pause")
	end
	H.eq(data.lastEnergyUpdate, os.time(), "récupération comptée avant l'effet")
end)

H.test("réponse humble : la récupération en attente et le +5 s'additionnent", function()
	reset()
	play(1, 0)
	for _, footballer in data.squad do
		footballer.energy = 40
	end
	H.advance(60)
	local expected = {}
	local copy = { squad = {}, buildings = data.buildings, staff = data.staff, campus = data.campus, lastEnergyUpdate = data.lastEnergyUpdate }
	for i, footballer in data.squad do
		copy.squad[i] = { energy = footballer.energy }
	end
	S.SquadService.RefreshEnergy(copy)
	for i, footballer in copy.squad do
		expected[i] = math.min(PlayerConfig.MAX_ENERGY, footballer.energy + 5)
	end
	H.fire(p, "RequestPressAnswer", "humble")
	for i, footballer in data.squad do
		H.eq(footballer.energy, expected[i], "énergie : récupération + moral")
	end
end)

H.test("billetterie : buzz des fans et humeur des supporters plafonnés ensemble", function()
	reset()
	local incomes = { tickets = 1000, sponsor = 200, contracts = 100 }
	data.reputation.mood = 5
	H.eq(ReputationService.MatchBonus(data, incomes), 50, "humeur seule : +5 %")
	data.reputation.buzz = { kind = "fans", matches = 3 }
	data.reputation.mood = 10
	H.eq(ReputationService.MatchBonus(data, incomes), 150, "fans + humeur : +15 % au plus, pas +20 %")
	data.reputation.mood = 0
	H.eq(ReputationService.MatchBonus(data, incomes), 100, "fans seuls : +10 %")
	data.reputation.buzz = { kind = "sponsors", matches = 3 }
	data.reputation.mood = 10
	H.eq(ReputationService.MatchBonus(data, incomes), 100 + 45, "sponsors + humeur : chacun son bonus")
	data.reputation.buzz = { kind = "fans", matches = 0 }
	H.eq(ReputationService.MatchBonus(data, incomes), 100, "buzz terminé : humeur seule")
	H.eq(ReputationService.MatchBonus(data, { tickets = -50 }), 0, "jamais de bonus négatif")
	H.ok(Reputation.TICKETS_BONUS_MAX >= Reputation.FANS_BUZZ, "le plafond garde le buzz des fans entier")
	H.ok(Reputation.TICKETS_BONUS_MAX >= Reputation.MOOD_MAX / 100, "le plafond garde l'humeur entière")
	-- Dans un vrai match du championnat.
	reset()
	data.reputation.buzz = { kind = "fans", matches = 3 }
	data.reputation.mood = 10
	local result = play(1, 1)
	H.eq(result.rewards.press, math.floor(result.rewards.tickets * Reputation.TICKETS_BONUS_MAX + 0.5), "match : bonus plafonné")
	H.eq(data.reputation.mood, 0, "humeur consommée")
	H.eq(data.reputation.buzz.matches, 2, "buzz décompté")
end)

H.test("déconnexion pendant l'interview : la question est sauvée et répondable au retour", function()
	local q = H.join(2, "Parti")
	local other = S.PlayerDataService.GetData(q)
	other.tutorial.completed = true
	local info = ReputationService.OnEuroMatch(q, other, "Win")
	H.ok(info.interview, "interview ouverte")
	local id = other.reputation.pending.id
	H.leave(q)
	H.advance(60)
	q = H.join(2, "Parti")
	other = S.PlayerDataService.GetData(q)
	H.ok(other, "profil rechargé")
	H.eq(other.reputation.pending.id, id, "même question après le retour")
	H.eq(other.reputation.pending.outcome, "Win", "résultat gardé")
	local pending = S.PlayerDataService.BuildSnapshot(q).reputation.pending
	H.ok(pending and pending.expiresIn > 0 and pending.expiresIn < Reputation.PRESS_EXPIRES, "temps restant envoyé")
	local before = other.reputation.score
	H.fire(q, "RequestPressAnswer", "confident")
	H.eq(other.reputation.score, before + 2, "réponse prise en compte")
	H.eq(other.reputation.mood, 5, "supporters motivés")
	-- Retour trop tard : la question a disparu, sans effet.
	ReputationService.OnEuroMatch(q, other, "Loss")
	H.leave(q)
	H.advance(Reputation.PRESS_EXPIRES + 1)
	q = H.join(2, "Parti")
	other = S.PlayerDataService.GetData(q)
	H.eq(other.reputation.pending.id, 0, "question expirée pendant l'absence")
	H.fire(q, "RequestPressAnswer", "critical")
	local message, kind = H.lastNotify(q)
	H.eq(kind, "error", "réponse refusée")
	H.ok(message:find("expiré", 1, true), "message clair : la question a expiré")
	H.eq(other.reputation.mood, 5, "humeur inchangée")
	H.leave(q)
end)

H.test("textes : billetterie « du championnat » et question expirée, dans les 4 langues", function()
	H.ok(Locale.T("fr", "interview.fx.supporters"):find("championnat", 1, true), "fr : effet")
	H.ok(Locale.T("fr", "interview.done.confident"):find("championnat", 1, true), "fr : confiant")
	H.ok(Locale.T("fr", "interview.done.critical"):find("championnat", 1, true), "fr : critique")
	H.ok(Locale.T("en", "interview.fx.supporters"):find("league", 1, true), "en")
	H.ok(Locale.T("es", "interview.fx.supporters"):find("liga", 1, true), "es")
	H.ok(Locale.T("pt", "interview.fx.supporters"):find("campeonato", 1, true), "pt")
	for _, lang in { "fr", "en", "es", "pt" } do
		H.ok(not Locale.T(lang, "press.error.none"):lower():find("confer", 1, true), lang .. " : pas seulement la conférence")
	end
end)

H.test("interface : au retour en jeu, la question en attente revient toute seule", function()
	reset()
	data.onboarding.done = true
	data.reputation.pending = { id = 777, topic = "interview", outcome = "Draw", at = os.time() }
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	H.clearSent()
	local gui = H.startClient(MODULES, p)
	H.frames(3)
	local welcome = findNamed(gui, "Welcome")
	if welcome and welcome.Visible then
		H.click(gui, "Super !")
	end
	local popup = findNamed(gui, "PressConference")
	H.ok(popup and popup.Visible, "fenêtre de l'interview affichée au retour")
	H.ok(H.findText(gui, "Match nul aujourd'hui"), "question selon le résultat")
	H.click(gui, "Ne pas répondre")
	H.eq(data.reputation.pending.id, 0, "interview passée")
	-- Un nouvel instantané ne la rouvre pas (seulement à l'arrivée).
	data.reputation.pending = { id = 778, topic = "interview", outcome = "Win", at = os.time() }
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	H.ok(not popup.Visible, "pas de fenêtre pendant la partie (elle arrive après le résultat)")
end)
