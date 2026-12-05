-- Fans du club et ventes de maillots : nombre de fans selon la division, la
-- réputation, les résultats et les stars ; Boutique qui vend plus avec des
-- fans et des stars ; maillots répartis par joueur (une star en vend plus) ;
-- anciens profils ; instantané du tableau de bord ; ligne du résultat.
local S = H.boot(MODULES)
local Fans = mock.run(MODULES.Fans)
local Buildings = mock.run(MODULES.Buildings)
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

local p = H.join(1, "Testeur")
local data = S.PlayerDataService.GetData(p)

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
	local before = #H.received(p, "MatchResult")
	H.fire(p, "RequestMatch", "ai", "Balanced")
	forceScore()
	local results = H.received(p, "MatchResult")
	H.ok(#results > before, "match joué")
	return results[#results][1]
end

H.test("cible de fans : division, réputation et stars", function()
	H.ok(Fans.Target("D1", 50, {}) > Fans.Target("D7", 50, {}) * 100, "un club de D1 attire bien plus qu'un club de D7")
	H.ok(Fans.Target("D5", 90, {}) > Fans.Target("D5", 20, {}), "la réputation attire des fans")
	local star = { rating = 70 }
	local normal = { rating = 50 }
	H.ok(Fans.IsStar(star, "D5") and not Fans.IsStar(normal, "D5"), "star selon la division")
	H.ok(Fans.Target("D5", 50, { star }) > Fans.Target("D5", 50, { normal }), "une star attire des fans")
	local many = {}
	for i = 1, 20 do
		many[i] = { rating = 99 }
	end
	H.ok(Fans.Target("D5", 50, many) <= math.floor(Fans.Base("D5") * 1.0 * (1 + Fans.STAR_PULL_MAX) + 0.5), "effet des stars plafonné")
	H.ok(Fans.Target("D7", 0 / 0, nil) >= Fans.MIN_FANS, "valeurs abîmées : jamais sous le minimum")
end)

H.test("après un match : victoire, défaite, gros score, montée", function()
	local win = Fans.AfterMatch(1000, 1000, { outcome = "Win", goalsFor = 1, goalsAgainst = 0 })
	local loss = Fans.AfterMatch(1000, 1000, { outcome = "Loss", goalsFor = 0, goalsAgainst = 1 })
	local big = Fans.AfterMatch(1000, 1000, { outcome = "Win", goalsFor = 4, goalsAgainst = 0 })
	local promo = Fans.AfterMatch(1000, 1000, { outcome = "Win", goalsFor = 1, goalsAgainst = 0, promoted = true })
	H.ok(win > 1000 and loss < 1000, "une victoire attire, une défaite fait partir")
	H.ok(big > win and promo > big, "gros score et montée attirent plus")
	H.eq(Fans.AfterMatch(10, 10, { outcome = "Loss" }), Fans.MIN_FANS, "jamais sous le minimum")
	H.ok(Fans.AfterMatch(100, 5000, { outcome = "Draw" }) > 1000, "le club rattrape sa cible")
end)

H.test("demande de maillots bornée et répartition exacte", function()
	H.eq(Fans.Demand(0, "D7", 0), Fans.DEMAND_MIN, "petit club : demande minimale")
	H.eq(Fans.Demand(1e9, "D7", 20), Fans.DEMAND_MAX, "demande plafonnée")
	H.ok(Fans.Demand(Fans.Base("D5"), "D5", 0) >= 0.95 and Fans.Demand(Fans.Base("D5"), "D5", 0) <= 1.05, "club normal : demande proche de 1")
	H.ok(Fans.Demand(5000, "D5", 2) > Fans.Demand(5000, "D5", 0), "les stars font vendre")
	local shares = Fans.Split(101, { 10, 5, 1, 0 })
	H.eq(shares[1] + shares[2] + shares[3] + shares[4], 101, "somme exacte")
	H.ok(shares[1] > shares[2] and shares[2] > shares[3] and shares[4] == 0, "répartition selon le poids")
	H.ok(Fans.Popularity({ rating = 80 }, "D7", false) > Fans.Popularity({ rating = 50 }, "D7", true), "une star vend plus qu'un titulaire moyen")
end)

H.test("match du championnat : fans, Boutique et maillots par joueur", function()
	local state = data.fans
	H.ok(state.count >= Fans.MIN_FANS, "fans calculés à l'arrivée")
	-- Une star dans l'effectif : elle doit vendre le plus de maillots.
	data.squad[1].rating = 75
	local before = state.count
	local result = play(3, 0)
	H.eq(type(result.fans), "table", "fans dans le résultat")
	H.ok(result.fans.count > before, "les fans augmentent après une victoire")
	H.eq(result.fans.trend, result.fans.count - before, "variation exacte")
	local base = Buildings.GetEffects("Shop", data.buildings.Shop or 1).shopIncome
	H.ok(result.rewards.shop > 0 and result.rewards.shop <= math.floor(base * Fans.DEMAND_MAX + 0.5), "Boutique bornée")
	H.eq(result.fans.jerseys, math.floor(result.rewards.shop / Fans.JERSEY_PRICE), "maillots = recette / prix")
	local total = 0
	for _, footballer in data.squad do
		total += footballer.jerseys or 0
	end
	H.eq(total, data.fans.sold, "chaque maillot est attribué à un joueur")
	H.eq(result.fans.top.name, data.squad[1].name, "la star vend le plus")

	local snap = S.PlayerDataService.BuildSnapshot(p).fans
	H.eq(snap.count, data.fans.count, "instantané : fans")
	H.eq(snap.trend, data.fans.trend, "instantané : variation")
	H.eq(snap.jerseys[1].name, data.squad[1].name, "instantané : maillot le plus vendu en tête")
	H.ok(snap.jerseys[1].star, "instantané : star signalée")
	H.ok(#snap.jerseys <= Fans.TOP_SHOWN, "au plus 5 maillots envoyés")
	for i = 2, #snap.jerseys do
		H.ok(snap.jerseys[i - 1].sold >= snap.jerseys[i].sold, "trié du plus vendu au moins vendu")
	end

	local after = data.fans.count
	local lost = play(0, 2)
	H.ok(lost.fans.count <= after or lost.fans.count < Fans.Target("D7", data.reputation.score, data.squad), "défaite : pas d'emballement")
end)

H.test("ancien profil et valeurs abîmées", function()
	local FanService = mock.run(MODULES.FanService)
	data.fans = nil
	data.squad[2].jerseys = 0 / 0
	local state = FanService.Ensure(data)
	H.ok(state.count >= Fans.MIN_FANS and state.sold == 0, "profil sans fans réparé")
	data.fans = { count = "abc", trend = 0 / 0, sold = -5 }
	state = FanService.Ensure(data)
	H.ok(state.count >= Fans.MIN_FANS and state.trend == 0 and state.sold == 0, "valeurs abîmées réparées")
	local snap = FanService.Snapshot(p, data)
	for _, entry in snap.jerseys do
		H.ok(entry.sold == entry.sold and entry.sold > 0, "pas de NaN dans la liste")
	end
end)

H.test("textes dans les 4 langues", function()
	for _, lang in { "fr", "en", "es", "pt" } do
		local texts = mock.run(MODULES["Lang/" .. lang] or MODULES[lang])
		H.ok(type(texts["result.fans"]) == "string" and texts["result.fans"]:find("{count}", 1, true), lang .. " : fans")
		H.ok(type(texts["result.jerseys"]) == "string" and texts["result.jerseys"]:find("{name}", 1, true), lang .. " : maillots")
	end
end)

H.finish()
