-- Charges du club (30/11/2026) : salaires et entretien pris sur les gains des
-- matchs de championnat, au plus 20 %, jamais sur le solde (pas de faillite),
-- gratuits en D7/D6, affichés dans le résultat du match et l'onglet Gestion.
local S = H.boot(MODULES)
local Finance = mock.run(MODULES.Finance)
local Campus = mock.run(MODULES.Campus)

local function play(p)
	H.advance(S.Config.MATCH_COOLDOWN_SECONDS + 1)
	local before = #H.received(p, "MatchResult")
	H.fire(p, "RequestMatch", "ai", "Balanced")
	local results = H.received(p, "MatchResult")
	return if #results > before then results[#results][1] else nil
end

-- Club riche de fin de partie : tout au maximum.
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
		footballer.potential = 90
		footballer.energy = 100
	end
end

H.test("calcul : gratuit en D7 et D6, croissant ensuite, profil abîmé toléré", function()
	local data = { club = { division = "D7" }, squad = { { rating = 90 } }, staff = { Coach = 4 }, buildings = { Pitch = 5 } }
	H.eq(Finance.Charges(data).total, 0, "D7 gratuite")
	data.club.division = "D6"
	H.eq(Finance.Charges(data).total, 0, "D6 gratuite")
	data.club.division = "D5"
	local d5 = Finance.Charges(data).total
	data.club.division = "D3"
	local d3 = Finance.Charges(data).total
	H.ok(d5 > 0 and d3 > d5, ("D5 %d < D3 %d"):format(d5, d3))
	H.eq(Finance.Charges(nil).total, 0, "pas de profil")
	H.eq(Finance.Charges({ club = { division = "D1" }, squad = "x", staff = { Coach = 0 / 0 }, buildings = { Pitch = math.huge } }).total, 0, "valeurs abîmées ignorées")
	-- Plafond : jamais plus de 20 % du gain, jamais négatif.
	H.eq(Finance.ChargeFor(data, 0), 0, "rien à prendre sur un gain nul")
	H.ok(Finance.ChargeFor(data, 1000) <= 200, "au plus 20 %")
	H.ok(Finance.ChargeFor(data, -50) == 0, "gain négatif ignoré")
end)

H.test("match en D7 : aucune charge, le début de partie ne change pas", function()
	local p = H.join(4501, "Débutant")
	local result = play(p)
	H.ok(result, "match joué")
	H.eq(result.rewards.charges, 0, "aucune charge")
	H.eq(result.rewards.total, result.rewards.gross, "gain complet")
	H.leave(p)
end)

H.test("match en D1 avec tout au maximum : charges prélevées, plafonnées, solde jamais en baisse", function()
	local p = H.join(4502, "Riche")
	local data = S.PlayerDataService.GetData(p)
	maxOut(data, "D1")
	for _, coins in { 0, 1, 50000 } do
		data.coins = coins
		local before = data.coins
		local result = play(p)
		H.ok(result, "match joué")
		local r = result.rewards
		H.ok(r.charges > 0, "charges prélevées")
		H.ok(r.charges <= math.floor(r.gross * Finance.MAX_SHARE), "au plus 20 % du gain")
		H.eq(r.total, r.gross - r.charges, "net = brut - charges")
		H.ok(data.coins > before, ("le solde monte toujours (%d → %d)"):format(before, data.coins))
		H.ok(r.chargesDetail.wages > 0 and r.chargesDetail.upkeep > 0 and r.chargesDetail.staff > 0 and r.chargesDetail.campus > 0, "détail complet")
	end
	H.leave(p)
end)

H.test("client : charges visibles dans l'onglet Gestion et dans le résultat du match", function()
	local p = H.join(4503, "Président")
	local data = S.PlayerDataService.GetData(p)
	maxOut(data, "D3")
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	local gui = H.startClient(MODULES, p)
	local UI = mock.run(MODULES.Client_UIController)
	UI.SetMenuOpen(true)
	UI.OpenTab("Management")
	H.flush()
	H.ok(H.findText(gui, "Finances du club"), "carte Finances")
	H.ok(H.findText(gui, "Charges par match"), "montant par match")
	H.ok(H.findText(gui, "ne peut pas faire faillite"), "règle expliquée")
	local result = play(p)
	H.ok(result and result.rewards.charges > 0, "charges sur ce match")
	-- Le résultat s'affiche après le replay : on l'ouvre directement.
	UI.ShowMatchResult(result)
	H.flush()
	H.ok(H.findText(gui, "Charges du club"), "ligne dans le résultat du match")
	H.leave(p)
end)
