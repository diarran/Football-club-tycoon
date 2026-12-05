--[[
	FanService
	Nombre de fans du club et ventes de maillots par joueur (règles : shared/Fans.lua).

	Profil : data.fans = {
		count,  -- fans du club (-1 = pas encore calculé : nouveau club ou ancienne sauvegarde)
		trend,  -- variation au dernier match du championnat
		sold,   -- maillots vendus depuis toujours
	}
	Chaque footballeur garde footballer.jerseys (maillots à son nom vendus au club).

	Le serveur décide seul : le client reçoit l'instantané « fans »
	{ count, trend, target, stars, demand, sold, jerseys = { { id, name, sold, star } } }.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Fans = require(Shared.Fans)

local PlayerDataService = require(script.Parent.PlayerDataService)

local FanService = {}

local function num(v, default: number): number
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return default
	end
	return v
end

local function divisionOf(data): string
	return type(data.club) == "table" and data.club.division or "D7"
end

local function reputationOf(data): number
	return type(data.reputation) == "table" and num(data.reputation.score, 0) or 0
end

function FanService.Target(data): number
	return Fans.Target(divisionOf(data), reputationOf(data), data.squad)
end

-- Prépare data.fans (ancien profil, valeurs abîmées) et renvoie l'état.
function FanService.Ensure(data)
	local state = data.fans
	if type(state) ~= "table" then
		state = {}
		data.fans = state
	end
	local count = num(state.count, -1)
	if count < 0 then
		count = FanService.Target(data) -- premier calcul : le club part de sa cible
	end
	state.count = math.max(Fans.MIN_FANS, math.floor(count))
	state.trend = math.floor(num(state.trend, 0))
	state.sold = math.max(0, math.floor(num(state.sold, 0)))
	return state
end

-- Recette de la Boutique pour ce match : chiffre du niveau × demande de maillots.
function FanService.ShopIncome(data, base: number): number
	local state = FanService.Ensure(data)
	local division = divisionOf(data)
	local demand = Fans.Demand(state.count, division, Fans.Stars(data.squad, division))
	return math.max(0, math.floor(num(base, 0) * demand + 0.5))
end

--[[
	Après un match du championnat (MatchService), une fois la réputation mise à jour.
	match = { outcome, goalsFor, goalsAgainst, promoted, shop (FC Coins de la Boutique), starters }
	Renvoie { count, trend, jerseys (vendus ce match), top = { name, sold } | nil }.
]]
function FanService.OnLeagueMatch(data, match)
	local state = FanService.Ensure(data)
	local before = state.count
	local streak = type(data.reputation) == "table" and num(data.reputation.streak, 0) or 0
	state.count = Fans.AfterMatch(before, FanService.Target(data), {
		outcome = match.outcome,
		goalsFor = match.goalsFor,
		goalsAgainst = match.goalsAgainst,
		streak = streak,
		promoted = match.promoted,
	})
	state.trend = state.count - before

	-- Maillots vendus ce match, répartis selon la popularité de chaque joueur.
	local total = math.floor(num(match.shop, 0) / Fans.JERSEY_PRICE)
	local starterIds = {}
	for _, footballer in (if type(match.starters) == "table" then match.starters else {}) do
		if type(footballer) == "table" and footballer.id ~= nil then
			starterIds[footballer.id] = true
		end
	end
	local division = divisionOf(data)
	local players, weights = {}, {}
	for _, footballer in (if type(data.squad) == "table" then data.squad else {}) do
		if type(footballer) == "table" then
			table.insert(players, footballer)
			table.insert(weights, Fans.Popularity(footballer, division, starterIds[footballer.id] == true))
		end
	end
	local shares = Fans.Split(total, weights)
	local top, topSold = nil, 0
	for i, footballer in players do
		local sold = shares[i] or 0
		footballer.jerseys = math.max(0, math.floor(num(footballer.jerseys, 0))) + sold
		if sold > topSold then
			top, topSold = footballer, sold
		end
	end
	state.sold += total
	return {
		count = state.count,
		trend = state.trend,
		jerseys = total,
		top = if top then { name = tostring(top.name), sold = topSold } else nil,
	}
end

-- Instantané client : fans et maillots les plus vendus (tableau de bord du club).
function FanService.Snapshot(_player: Player, data)
	local state = FanService.Ensure(data)
	local division = divisionOf(data)
	local list = {}
	for _, footballer in (if type(data.squad) == "table" then data.squad else {}) do
		if type(footballer) == "table" then
			local sold = math.max(0, math.floor(num(footballer.jerseys, 0)))
			if sold > 0 then
				table.insert(list, {
					id = footballer.id,
					name = tostring(footballer.name),
					sold = sold,
					star = Fans.IsStar(footballer, division),
				})
			end
		end
	end
	table.sort(list, function(a, b)
		if a.sold == b.sold then
			return tostring(a.name) < tostring(b.name)
		end
		return a.sold > b.sold
	end)
	while #list > Fans.TOP_SHOWN do
		table.remove(list)
	end
	local stars = Fans.Stars(data.squad, division)
	return {
		count = state.count,
		trend = state.trend,
		target = FanService.Target(data),
		stars = stars,
		starRating = Fans.StarThreshold(division),
		demand = Fans.Demand(state.count, division, stars),
		sold = state.sold,
		jerseys = list,
	}
end

function FanService.OnPlayerReady(_player: Player, profile)
	FanService.Ensure(profile.data)
end

function FanService.Init()
	PlayerDataService.AddSnapshotField("fans", FanService.Snapshot)
end

return FanService
