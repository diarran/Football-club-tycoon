-- Passe de stabilité (30/11/2026) après l'équilibrage (#61), les charges du
-- club (#64) et l'Aide en jeu (#63) : solde jamais négatif, charges + prêt,
-- revenus hors ligne sans charges, chiffres de l'Aide alignés sur le jeu dans
-- les 4 langues, même nom pour le mode Création partout.
local S = H.boot(MODULES)
local Finance = mock.run(MODULES.Finance)
local Campus = mock.run(MODULES.Campus)
local Daily = mock.run(MODULES.Daily)
local City = mock.run(MODULES.City)
local Locale = mock.run(MODULES.Locale)
local Training = mock.run(MODULES.Training)
local PrivateLeague = mock.run(MODULES.PrivateLeague)
local store = H.getStore(S.Config.DATASTORE_NAME)

local function maxOut(data, division)
	data.club.division = division
	for _, def in S.Buildings.List() do
		data.buildings[def.id] = #def.levels
	end
	for _, def in S.Staff.List() do
		data.staff[def.id] = #def.levels
	end
	data.campus = { parcels = {}, placed = {} }
	for i, def in Campus.List() do
		data.campus.parcels[tostring(i)] = true
		data.campus.placed[def.id] = { parcel = i, level = #def.levels, rot = 0 }
	end
	for _, footballer in data.squad do
		footballer.rating = 90
		footballer.energy = 100
	end
end

local function play(p)
	H.advance(S.Config.MATCH_COOLDOWN_SECONDS + 1)
	local before = #H.received(p, "MatchResult")
	H.fire(p, "RequestMatch", "ai", "Balanced")
	local results = H.received(p, "MatchResult")
	return if #results > before then results[#results][1] else nil
end

H.test("solde abîmé dans la sauvegarde : jamais négatif, entier, plafonné", function()
	for index, bad in { -500, 12.7, S.Config.MAX_COINS * 10 } do
		local userId = 4700 + index
		local p = H.join(userId)
		local data = H.deepCopy(S.PlayerDataService.GetData(p))
		H.leave(p)
		H.advance(5)
		data.coins = bad
		store.data["player_" .. userId] = { data = data, lock = nil }
		local back = H.join(userId)
		H.flush()
		local coins = S.PlayerDataService.GetData(back).coins
		H.ok(coins >= 0 and coins <= S.Config.MAX_COINS and coins == math.floor(coins), ("%s → %s"):format(tostring(bad), tostring(coins)))
		H.leave(back)
	end
end)

H.test("charges + prêt de la banque en D1 : le solde monte toujours", function()
	local p = H.join(4710, "Endetté")
	local data = S.PlayerDataService.GetData(p)
	maxOut(data, "D1")
	data.city = City.Sanitize(data.city)
	data.city.bank.loan = 10000000
	for _, coins in { 0, 1, 50000 } do
		data.coins = coins
		local before = data.coins
		local result = play(p)
		H.ok(result, "match joué")
		local r = result.rewards
		H.ok(r.charges > 0, "charges prélevées")
		H.ok(r.loanRepaid > 0 and r.loanRepaid <= math.floor(r.total * City.LOAN_REPAY_SHARE), "remboursement sur le net")
		H.ok(data.coins > before, ("solde %d → %d"):format(before, data.coins))
		H.ok(data.coins >= 0, "jamais négatif")
	end
	H.leave(p)
end)

H.test("revenus hors ligne en D1 : aucune charge prélevée", function()
	local p = H.join(4720)
	local data = S.PlayerDataService.GetData(p)
	maxOut(data, "D1")
	local buildings = table.clone(data.buildings)
	H.ok(Finance.Charges(data).total > 0, "le club a des charges en match")
	H.leave(p)
	local hours = math.min(2, (Daily.SecondsToNextDay(os.time()) - 120) / 3600)
	H.advance(hours * 3600)
	local back = H.join(4720)
	H.advance(1)
	local welcome = S.PlayerDataService.Get(back).welcome
	H.ok(welcome and welcome.offline, "revenus hors ligne versés")
	H.eq(welcome.offline.coins, Daily.OfflineIncome(buildings, welcome.offline.away), "montant entier, sans charges")
	H.leave(back)
end)

H.test("Aide : chiffres alignés sur le jeu et mode Création nommé comme l'onglet, 4 langues", function()
	local share = tostring(math.floor(Finance.MAX_SHARE * 100 + 0.5))
	H.eq(Finance.Factor("D6"), 0, "charges gratuites en D6")
	H.ok(Finance.Factor("D5") > 0, "charges dès la D5")
	local facts = {
		["help.charges.text"] = { share, "5" },
		["help.bank.text"] = { tostring(math.floor(City.INVEST_RATE * 100 + 0.5)), tostring(City.INVEST_SECONDS // 3600) },
		["help.start.text"] = { tostring(Daily.OFFLINE_MAX_SECONDS // 3600) },
		["help.leagues.text"] = { tostring(PrivateLeague.MAX_MEMBERS) },
		["help.squad.text"] = { tostring(Training.STARTERS) },
		["help.creation.text"] = { tostring(Campus.MAX_LEVEL) },
		["finance.free"] = { "5" },
	}
	for _, lang in Locale.SUPPORTED do
		for key, numbers in facts do
			local text = Locale.T(lang, key, { city = "C", car = "V" })
			for _, n in numbers do
				H.ok(text:find(n, 1, true), ("%s : %s cite %s"):format(lang, key, n))
			end
		end
		-- Même nom que l'écran du mode Création (« Build mode », « Modo Construcción »…).
		local mode = Locale.T(lang, "creation.title"):lower()
		H.ok(Locale.T(lang, "help.creation.title"):lower():find(mode, 1, true), lang .. " : titre de la fiche = " .. mode)
		for _, key in { "help.charges.text", "finance.detail" } do
			H.ok(Locale.T(lang, key, {}):lower():find(mode, 1, true), lang .. " : " .. key .. " dit « " .. mode .. " »")
		end
	end
end)
