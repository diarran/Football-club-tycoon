--[[
	Fans
	Nombre de fans du club et ventes de maillots par joueur.

	Fans :
	- Chaque club a une « base de fans visée » (Target) : elle dépend de la
	  division (un club de D1 attire bien plus de monde qu'un club de D7), de la
	  réputation (0 à 100) et des stars de l'effectif.
	- Après chaque match du championnat, le nombre de fans se rapproche de
	  cette cible (DRIFT) et bouge selon le résultat : une victoire en attire,
	  une défaite en fait partir un peu, un gros score et une montée en
	  attirent beaucoup. Il ne descend jamais sous MIN_FANS.

	Stars :
	- Un joueur est une star s'il a au moins StarThreshold(division) de note :
	  un peu au-dessus du niveau moyen de la division (plafonné à 85). Plus il
	  dépasse ce seuil, plus il attire de fans (StarPull) et fait vendre de
	  maillots.

	Maillots :
	- La Boutique vend des maillots à chaque match du championnat. Son niveau
	  fixe le chiffre de base (Buildings.Shop.shopIncome) ; la demande (Demand)
	  le module : beaucoup de fans pour la division et des stars font vendre
	  plus (jusqu'à DEMAND_MAX), un petit club sans star un peu moins
	  (DEMAND_MIN). La demande vaut environ 1 pour un club « normal » :
	  l'économie reste équilibrée (test 44_economy_balance, simulateur).
	- Les maillots vendus sont répartis entre les joueurs selon leur
	  popularité (Popularity) : une star en vend beaucoup plus qu'un remplaçant.
	  Chaque joueur garde son total (footballer.jerseys) ; un joueur transféré
	  repart de zéro dans son nouveau club.

	Partagé client/serveur. Profil : data.fans (FanService).
	Textes : clés « fans.* » de Locale.
]]

local Fans = {}

Fans.MIN_FANS = 50
Fans.DRIFT = 0.2 -- part de l'écart avec la cible rattrapée à chaque match
Fans.JERSEY_PRICE = 5 -- FC Coins par maillot (sert à compter les maillots)
Fans.DEMAND_MIN = 0.8
Fans.DEMAND_MAX = 1.5
Fans.STAR_DEMAND = 0.06 -- demande en plus par star
Fans.STAR_DEMAND_MAX = 0.3
Fans.STAR_PULL_MAX = 0.8 -- les stars font au plus +80 % de fans visés
Fans.TOP_SHOWN = 5 -- maillots les plus vendus envoyés au client

-- Base de fans par division (réputation moyenne, sans star).
Fans.DivisionBase = {
	D7 = 400,
	D6 = 1500,
	D5 = 5000,
	D4 = 15000,
	D3 = 50000,
	D2 = 150000,
	D1 = 500000,
}

-- Seuil de note d'une star, par division (niveau moyen des clubs fictifs + 3).
Fans.StarRating = {
	D7 = 48,
	D6 = 57,
	D5 = 65,
	D4 = 76,
	D3 = 83,
	D2 = 85,
	D1 = 85,
}

-- Variation après un match, en part de la cible.
Fans.Result = {
	Win = 0.04,
	Draw = 0.01,
	Loss = -0.02,
	bigWin = 0.02, -- en plus, victoire avec 3 buts d'écart ou plus
	streak = 0.01, -- en plus, par victoire d'affilée au-delà de la 2e (au plus 3)
	promotion = 0.15, -- en plus, montée (sur la cible de la nouvelle division)
}

local function num(v, default: number): number
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return default
	end
	return v
end

function Fans.Base(division: string?): number
	return Fans.DivisionBase[division or ""] or Fans.DivisionBase.D7
end

function Fans.StarThreshold(division: string?): number
	return Fans.StarRating[division or ""] or Fans.StarRating.D7
end

function Fans.IsStar(footballer, division: string?): boolean
	return type(footballer) == "table" and num(footballer.rating, 0) >= Fans.StarThreshold(division)
end

-- Fans en plus apportés par une star (part de la base) : 15 % au seuil,
-- +2 % par point au-dessus, 35 % au plus par joueur.
function Fans.StarPull(rating: number, division: string?): number
	local over = num(rating, 0) - Fans.StarThreshold(division)
	if over < 0 then
		return 0
	end
	return math.min(0.35, 0.15 + over * 0.02)
end

function Fans.Stars(squad, division: string?): number
	local count = 0
	for _, footballer in (if type(squad) == "table" then squad else {}) do
		if Fans.IsStar(footballer, division) then
			count += 1
		end
	end
	return count
end

-- Cible de fans du club : division × réputation × stars.
function Fans.Target(division: string?, reputation: number?, squad): number
	local rep = math.clamp(num(reputation, 0), 0, 100)
	local pull = 0
	for _, footballer in (if type(squad) == "table" then squad else {}) do
		if type(footballer) == "table" then
			pull += Fans.StarPull(num(footballer.rating, 0), division)
		end
	end
	pull = math.min(pull, Fans.STAR_PULL_MAX)
	return math.max(Fans.MIN_FANS, math.floor(Fans.Base(division) * (0.5 + rep / 100) * (1 + pull) + 0.5))
end

-- Nouveau nombre de fans après un match du championnat.
-- match = { outcome, goalsFor, goalsAgainst, streak, promoted }
function Fans.AfterMatch(count: number, target: number, match): number
	count = math.max(Fans.MIN_FANS, num(count, Fans.MIN_FANS))
	target = math.max(Fans.MIN_FANS, num(target, Fans.MIN_FANS))
	local share = Fans.Result[match.outcome] or 0
	if match.outcome == "Win" then
		if num(match.goalsFor, 0) - num(match.goalsAgainst, 0) >= 3 then
			share += Fans.Result.bigWin
		end
		share += Fans.Result.streak * math.clamp(num(match.streak, 0) - 2, 0, 3)
	end
	if match.promoted then
		share += Fans.Result.promotion
	end
	local nextCount = count + (target - count) * Fans.DRIFT + target * share
	return math.max(Fans.MIN_FANS, math.floor(nextCount + 0.5))
end

-- Demande de maillots (multiplie le chiffre de la Boutique).
function Fans.Demand(count: number, division: string?, stars: number?): number
	local ratio = math.clamp(num(count, 0) / Fans.Base(division), 0, 2)
	local starBoost = math.min(Fans.STAR_DEMAND_MAX, Fans.STAR_DEMAND * math.max(0, num(stars, 0)))
	return math.clamp(0.8 + 0.2 * ratio + starBoost, Fans.DEMAND_MIN, Fans.DEMAND_MAX)
end

-- Popularité d'un joueur : poids de ses ventes de maillots. Une star en vend
-- beaucoup plus, un titulaire un peu plus qu'un remplaçant.
function Fans.Popularity(footballer, division: string?, starter: boolean?): number
	if type(footballer) ~= "table" then
		return 0
	end
	local rating = math.clamp(num(footballer.rating, 1), 1, 99)
	local weight = math.max(1, rating - 30) ^ 2
	if Fans.IsStar(footballer, division) then
		weight *= 2
	end
	if starter then
		weight *= 1.5
	end
	return weight
end

-- Répartit `total` maillots entre les joueurs (plus forts restes : la somme
-- est exacte). Renvoie { [index] = maillots }.
function Fans.Split(total: number, weights: { number }): { number }
	local shares = {}
	local sum = 0
	for _, w in weights do
		sum += math.max(0, w)
	end
	total = math.max(0, math.floor(num(total, 0)))
	if sum <= 0 or total <= 0 then
		for i in weights do
			shares[i] = 0
		end
		return shares
	end
	local given = 0
	local rests = {}
	for i, w in weights do
		local exact = total * math.max(0, w) / sum
		shares[i] = math.floor(exact)
		given += shares[i]
		table.insert(rests, { i = i, r = exact - shares[i] })
	end
	table.sort(rests, function(a, b)
		if a.r == b.r then
			return a.i < b.i
		end
		return a.r > b.r
	end)
	local k = 1
	while given < total and k <= #rests do
		shares[rests[k].i] += 1
		given += 1
		k += 1
	end
	return shares
end

return Fans
