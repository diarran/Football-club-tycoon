-- Équilibre de l'économie (30/11/2026) : règles que l'équilibrage doit garder
-- vraies quand on change un prix ou une prime. Le rythme lui-même (temps pour
-- chaque division, argent qui dort) est mesuré par tools/economy-sim.js en CI.
local S = H.boot(MODULES)
local City = mock.run(MODULES.City)
local Campus = mock.run(MODULES.Campus)
local CityService = mock.run(MODULES.CityService)
local Race = mock.run(MODULES.Race)
local Friends = mock.run(MODULES.Friends)
local Npc = mock.run(MODULES.Npc)
local Divisions, Daily, Config = S.Divisions, S.Daily, S.Config

local function index(id)
	return Divisions.Get(id).index
end

-- 1. Primes : elles montent avec la division, sans s'emballer en haut.
H.test("primes croissantes, retour quotidien pas plus rapide que les matchs", function()
	local previous = nil
	for _, division in Divisions.List do
		local scale = Daily.Scale(division.id)
		if previous then
			H.ok(scale >= Daily.Scale(previous.id), "cadeaux et missions croissants en " .. division.id)
		end
		-- Les récompenses « sans jouer » (cadeau, missions, saison, paliers) ne
		-- grimpent pas plus de 2 fois plus vite que la prime de match.
		H.ok(scale <= 2 * division.rewardMultiplier + 1e-9, ("échelle du retour quotidien raisonnable en %s (%g pour ×%g)"):format(division.id, scale, division.rewardMultiplier))
		previous = division
	end
	H.ok(Divisions.Get("D1").rewardMultiplier <= 3, "prime de match de D1 bornée")
end)

-- 2. Adversaires : la marche D7 → D6 → D5 reste franchissable (pas de mur en D6).
H.test("pas de mur en D6, la D5 reste un cap", function()
	local d7, d6, d5 = Divisions.Get("D7"), Divisions.Get("D6"), Divisions.Get("D5")
	H.ok(d6.opponentRating - d7.opponentRating <= 10, "écart D7 → D6 limité")
	H.ok(d5.opponentRating - d6.opponentRating >= 6, "la D5 reste un vrai cap")
end)

-- 3. Voitures et villa : plus chères à mesure qu'elles se débloquent plus haut,
-- et la grosse dépense de luxe arrive avant la D1 (sinon l'argent dort en D2).
H.test("voitures et villa : prix croissants, grosse dépense en D2", function()
	local lastCar = nil
	for _, car in City.CARS do
		if lastCar then
			H.ok(car.price > lastCar.price, "voiture " .. car.id .. " plus chère que la précédente")
			H.ok(index(car.division) >= index(lastCar.division), "voiture " .. car.id .. " pas plus tôt que la précédente")
		end
		lastCar = car
	end
	local d2Luxury = 0
	for _, car in City.CARS do
		if car.division == "D2" then
			d2Luxury += car.price
		end
	end
	H.ok(d2Luxury >= 500000, "une grosse dépense de luxe se débloque en D2")
	for level = 2, #City.VILLA_LEVELS do
		H.ok(City.VILLA_LEVELS[level].price > City.VILLA_LEVELS[level - 1].price, "villa niveau " .. level .. " plus chère")
	end
end)

-- 4. Mode Création : chaque niveau coûte plus que le précédent, et les revenus
-- par match restent plafonnés (Campus.Effect applique les plafonds).
H.test("mode Création : niveaux croissants, revenus plafonnés", function()
	for _, def in Campus.List() do
		for level = 2, #def.levels do
			H.ok(def.levels[level].cost > def.levels[level - 1].cost, ("%s niveau %d plus cher"):format(def.id, level))
		end
	end
	local full = { parcels = {}, placed = {} }
	for i, def in Campus.List() do
		full.parcels[tostring(i)] = true
		full.placed[def.id] = { parcel = i, level = #def.levels, rot = 0 }
	end
	H.ok(Campus.Effect(full, "matchIncome") <= 2000, "revenu fixe du mode Création plafonné")
	H.ok(Campus.Effect(full, "sponsorBonus") <= 0.6, "bonus de sponsoring du mode Création plafonné")
end)

-- 5. Banque : emprunter pour placer ne rapporte rien sur un cycle (les frais du
-- prêt couvrent au moins les intérêts de la somme empruntée).
H.test("banque : emprunter pour placer ne crée pas d'argent", function()
	for _, division in Divisions.List do
		local loan = City.LoanMax(division.id)
		local fee = City.LoanDue(loan) - loan
		local interest = math.min(loan, City.InvestMax(division.id)) * City.INVEST_RATE
		H.ok(fee >= interest, ("prêt + placement sans gain en %s (frais %d, intérêts %d)"):format(division.id, fee, interest))
	end
	-- Et en vrai, avec le service : prêt, placement, 4 h, retrait, remboursement.
	local p = H.join(4401, "Banquier")
	local data = S.PlayerDataService.GetData(p)
	data.club.division = "D1"
	data.coins = 0
	H.ok(CityService.TryLoan(p), "prêt accordé")
	local placed = 0
	while CityService.TryInvest(p) do
		placed += 1
	end
	H.ok(placed >= 1, "placement fait avec l'argent du prêt")
	H.advance(City.INVEST_SECONDS + 60)
	H.ok(CityService.TryWithdraw(p), "retrait")
	while data.city.bank.loan > 0 and data.coins > 0 do
		if not CityService.TryRepay(p) then
			break
		end
	end
	local debt = data.city.bank.loan
	H.ok(data.coins - debt <= 0, ("le prêt placé ne crée pas d'argent (solde %d, dette %d)"):format(data.coins, debt))
	H.leave(p)
end)

-- 6. Sources quotidiennes bornées : même en y passant la journée, elles restent
-- petites devant les matchs (un joueur actif en D1 gagne ~300 000 FC par heure).
H.test("sources quotidiennes bornées (courses, amicaux, parrainage, supporters)", function()
	H.ok(Race.DAILY_REWARDS <= 10, "courses payées au plus 10 fois par jour")
	local raceDay = Race.Reward(1, "D1") * Race.DAILY_REWARDS
	local friendlyDay = Friends.FRIENDLY_BONUS_PER_DAY * (Friends.FRIENDLY_BONUS + Friends.FRIENDLY_WIN_BONUS)
	local referral = Friends.MAX_INVITER_REWARDS * Friends.INVITER_REWARD + Friends.INVITEE_WELCOME
	H.ok(raceDay <= 40000, "courses : au plus 40 000 FC par jour en D1 (" .. raceDay .. ")")
	H.ok(friendlyDay <= 1000, "amicaux : au plus 1 000 FC par jour (" .. friendlyDay .. ")")
	H.ok(referral <= 10000, "parrainage : au plus 10 000 FC par compte (" .. referral .. ")")
	-- Supporters : un passage toutes les 45 s, Boutique et Musée au maximum.
	local perHour = 3600 / Npc.VISIT_INTERVAL * (Npc.ShopSpend(5) + Npc.MuseumSpend(3, 1000))
	H.ok(perHour <= 5000, ("supporters : au plus 5 000 FC par heure (%d)"):format(perHour))
	H.ok(Daily.OFFLINE_MAX_SECONDS <= 12 * 3600, "revenus hors ligne plafonnés")
	H.ok(Config.MAX_COINS >= 1e9, "plafond du solde loin des montants du jeu")
end)
