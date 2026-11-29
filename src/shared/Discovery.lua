--[[
	Discovery
	« Nouveautés » : guide progressif qui fait découvrir au bon moment ce qui
	s'est ajouté après le début de partie (centre-ville, voiture, matchs
	amicaux, marché des transferts, courses, garage tuning, musée, villa,
	marina). Une découverte à la fois, jamais pendant le tutoriel.

	Chaque découverte :
	  - se débloque selon la progression (matchs joués, division, découverte
	    précédente faite) ;
	  - est réussie quand le profil montre que le joueur l'a essayée
	    (course courue, annonce sur le marché…) ou quand le serveur l'a notée
	    (marks : aller en ville, sortir sa voiture) ;
	  - donne une petite prime unique, vérifiée par le serveur (DiscoveryService).

	Profil : data.discovery = { seen = { [id] = true }, marks = { [id] = true },
	claimed = { [id] = true }, quiet = bool }. seen = la carte « Nouveauté »
	a déjà été montrée (jamais deux fois) ; quiet = le joueur a coupé les
	cartes (le bouton « Nouveautés » reste là).

	Textes : clés « discovery.<id>.title » et « discovery.<id>.text ».
]]

local Divisions = require(script.Parent.Divisions)

local Discovery = {}

-- Pas deux cartes « Nouveauté » à moins de 3 minutes d'écart (pas de spam,
-- même pour un ancien club qui débloque tout d'un coup).
Discovery.CARD_GAP_SECONDS = 180

local function count(value): number
	return if type(value) == "number" and value == value and value > 0 and value < math.huge then value else 0
end

local function tableCount(t): number
	local n = 0
	if type(t) == "table" then
		for _ in t do
			n += 1
		end
	end
	return n
end

local function marked(id: string)
	return function(_, marks)
		return marks[id] == true
	end
end

-- Liste ordonnée. unlock : played (matchs joués), division (minimum), after
-- (découverte à réussir avant). go : ce que fait le bouton « Y aller » —
-- { city = compteur } : aller en ville et montrer le guichet sur la carte ;
-- { car = true } : sortir sa voiture ; { tab = onglet } : ouvrir le menu.
Discovery.LIST = {
	{
		id = "city",
		icon = "🏙️",
		reward = 200,
		unlock = { played = 3 },
		go = { city = "dealer" },
		done = marked("city"),
	},
	{
		id = "drive",
		icon = "🚗",
		reward = 200,
		unlock = { after = "city" },
		go = { car = true },
		done = marked("drive"),
	},
	{
		id = "friendly",
		icon = "🤝",
		reward = 250,
		unlock = { played = 5 },
		go = { tab = "Matches" },
		done = function(data)
			return count(type(data.friends) == "table" and data.friends.friendliesPlayed) > 0
		end,
	},
	{
		id = "race",
		icon = "🏁",
		reward = 300,
		unlock = { played = 6, after = "drive" },
		go = { city = "race" },
		done = function(data)
			return count(type(data.race) == "table" and data.race.races) > 0
		end,
	},
	{
		id = "league",
		icon = "🏆",
		reward = 200,
		unlock = { played = 10 },
		go = { tab = "Ranking" },
		done = function(data)
			local league = data.league
			return type(league) == "table"
				and ((type(league.code) == "string" and league.code ~= "") or tableCount(league.paid) > 0)
		end,
	},
	{
		id = "market",
		icon = "🔁",
		reward = 300,
		unlock = { played = 8 },
		go = { tab = "Squad" },
		done = function(data)
			local market = data.market
			if type(market) ~= "table" then
				return false
			end
			return count(market.sold) + count(market.bought) > 0 or tableCount(market.listings) > 0
		end,
	},
	{
		id = "tuning",
		icon = "🔧",
		reward = 250,
		unlock = { division = "D6", after = "drive" },
		go = { city = "tuning" },
		done = function(data)
			local city = data.city
			if type(city) ~= "table" then
				return false
			end
			return count(city.turbo) > 0
				or count(city.fuelUntil) > 0
				or tableCount(city.rimsOwned) > 1
				or tableCount(type(city.style) == "table" and city.style.owned) > 0
		end,
	},
	{
		id = "museum",
		icon = "🏆",
		reward = 400,
		unlock = { division = "D6", played = 6 },
		go = { tab = "Creation" },
		done = function(data)
			local campus = data.campus
			return type(campus) == "table" and type(campus.placed) == "table" and campus.placed.Museum ~= nil
		end,
	},
	{
		id = "villa",
		icon = "🏡",
		reward = 500,
		unlock = { division = "D5" },
		go = { city = "realty" },
		done = function(data)
			return count(type(data.city) == "table" and data.city.villa) > 0
		end,
	},
	{
		id = "marina",
		icon = "⛵",
		reward = 600,
		unlock = { division = "D3" },
		go = { city = "marina" },
		done = function(data)
			return type(data.city) == "table" and data.city.yacht == true
		end,
	},
}

local byId = {}
for index, entry in Discovery.LIST do
	entry.index = index
	byId[entry.id] = entry
end

function Discovery.Get(id: any)
	return if type(id) == "string" then byId[id] else nil
end

function Discovery.TotalRewards(): number
	local total = 0
	for _, entry in Discovery.LIST do
		total += entry.reward
	end
	return total
end

function Discovery.Default()
	return { seen = {}, marks = {}, claimed = {}, quiet = false }
end

local function cleanSet(source)
	local clean = {}
	if type(source) == "table" then
		for id, value in source do
			if value == true and byId[id] then
				clean[id] = true
			end
		end
	end
	return clean
end

-- Répare / complète data.discovery (anciens profils, valeurs abîmées).
function Discovery.Sanitize(state)
	if type(state) ~= "table" then
		return Discovery.Default()
	end
	return {
		seen = cleanSet(state.seen),
		marks = cleanSet(state.marks),
		claimed = cleanSet(state.claimed),
		quiet = state.quiet == true,
	}
end

local function divisionIndex(id): number
	local division = Divisions.Get(id)
	return if division then division.index else 1
end

-- state : data.discovery déjà réparé (évite de le refaire 20 fois par instantané).
local function isDone(data, id: string, state): boolean
	local entry = byId[id]
	if not entry or type(data) ~= "table" then
		return false
	end
	state = state or Discovery.Sanitize(data.discovery)
	if state.claimed[id] then
		return true
	end
	local ok, result = pcall(entry.done, data, state.marks)
	return ok and result == true
end

function Discovery.IsDone(data, id: string): boolean
	return isDone(data, id, nil)
end

-- Débloquée ? Renvoie aussi la règle manquante : "tutorial", "played",
-- "division" ou "after" (pour l'explication du panneau).
local function isUnlocked(data, id: string, state): (boolean, string?)
	local entry = byId[id]
	if not entry or type(data) ~= "table" then
		return false, nil
	end
	local tutorial = data.tutorial
	if type(tutorial) == "table" and not tutorial.completed then
		return false, "tutorial"
	end
	local club = type(data.club) == "table" and data.club or {}
	local rule = entry.unlock
	if rule.division and divisionIndex(club.division) < divisionIndex(rule.division) then
		return false, "division"
	end
	local played = count(type(club.stats) == "table" and club.stats.played)
	-- Un club monté de division n'attend pas le nombre de matchs.
	if rule.played and played < rule.played and club.division == Divisions.STARTING_DIVISION then
		return false, "played"
	end
	if rule.after and not isDone(data, rule.after, state) then
		return false, "after"
	end
	return true, nil
end

function Discovery.IsUnlocked(data, id: string): (boolean, string?)
	return isUnlocked(data, id, nil)
end

-- État de chaque découverte pour l'instantané client :
-- { id, state = "locked" | "open" | "ready" | "claimed", reward, seen, lock }.
-- ready = réussie, prime à récupérer.
function Discovery.Snapshot(data)
	local state = Discovery.Sanitize(data.discovery)
	local list = {}
	for _, entry in Discovery.LIST do
		local unlocked, lock = isUnlocked(data, entry.id, state)
		local status
		if state.claimed[entry.id] then
			status = "claimed"
		elseif isDone(data, entry.id, state) then
			-- Réussie avant d'être débloquée (ancien club) : prime dès le déblocage.
			status = if unlocked then "ready" else "locked"
		elseif unlocked then
			status = "open"
		else
			status = "locked"
		end
		table.insert(list, {
			id = entry.id,
			state = status,
			reward = entry.reward,
			seen = state.seen[entry.id] == true,
			lock = if status == "locked" then lock else nil,
		})
	end
	return { list = list, quiet = state.quiet }
end

-- Prochaine carte « Nouveauté » à montrer (débloquée, ni vue ni réussie), ou nil.
function Discovery.NextCard(snapshot)
	if type(snapshot) ~= "table" or snapshot.quiet or type(snapshot.list) ~= "table" then
		return nil
	end
	for _, item in snapshot.list do
		if item.state == "open" and not item.seen then
			return item
		end
	end
	return nil
end

-- Nombre de pastilles du bouton « Nouveautés » : nouvelles non vues + primes à récupérer.
function Discovery.BadgeCount(snapshot): number
	local n = 0
	if type(snapshot) == "table" and type(snapshot.list) == "table" then
		for _, item in snapshot.list do
			if item.state == "ready" or (item.state == "open" and not item.seen) then
				n += 1
			end
		end
	end
	return n
end

return Discovery
