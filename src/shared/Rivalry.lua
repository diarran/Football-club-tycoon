--[[
	Rivalry — rivalités entre clubs et matchs de derby (règles partagées).

	Un club devient un « rival » :
	  - après Rivalry.RIVAL_MEETINGS matchs du championnat contre lui (club
	    fictif ou club d'un autre joueur) ;
	  - tout de suite si c'est le club d'un autre joueur d'une division proche
	    (même division ou écart de Rivalry.CLOSE_DIVISIONS au plus).

	Un match du championnat contre un rival est un DERBY, au plus une fois
	toutes les Rivalry.DERBY_COOLDOWN secondes, TOUS RIVAUX CONFONDUS (pas de
	derby en boucle en changeant d'adversaire à chaque match : le simulateur
	d'économie compte un derby toutes les 10 minutes au plus) :
	  - billetterie +Rivalry.DERBY_TICKETS (ligne « Derby » des gains) ;
	  - ferveur des supporters : une victoire en derby donne de la réputation
	    en plus (Reputation.Gains.derbyWin) et l'humeur des supporters au
	    maximum pour le match suivant (Reputation.MOOD_MAX) ;
	  - bannière « DERBY » avant le match (onglet Matchs) et au coup d'envoi.

	Le bilan (victoires, nuls, défaites) face à chaque club est gardé dans le
	profil du joueur (data.rivalries) et affiché sur l'accueil (« Rivalités »)
	et sur le tableau du palmarès du musée (grand rival). Le match ne modifie
	jamais les données de l'autre club.

	Profil : data.rivalries = {
		clubs = { [clé] = { name, w, d, l, at, derbyAt, human, div } },
		derbies, derbyWins,
	}
	Clés : « ai:<division>:<n> » (club fictif n de cette division) ou
	« player:<UserId> » (club d'un autre joueur).
]]

local Divisions = require(script.Parent.Divisions)

local Rivalry = {}

Rivalry.RIVAL_MEETINGS = 3 -- matchs contre un club pour qu'il devienne un rival
Rivalry.CLOSE_DIVISIONS = 1 -- club d'un joueur : rival tout de suite à 1 division d'écart au plus
Rivalry.DERBY_TICKETS = 0.30 -- billetterie +30 % pendant un derby
Rivalry.DERBY_COOLDOWN = 10 * 60 -- secondes entre deux derbys (tous rivaux confondus)
Rivalry.MAX_CLUBS = 30 -- bilans gardés (les plus anciens partent)
Rivalry.MAX_NAME = 24
Rivalry.LIST_SIZE = 3 -- rivaux affichés sur l'accueil

local function count(value): number
	if type(value) ~= "number" or value ~= value or value < 0 or value == math.huge then
		return 0
	end
	return math.floor(value)
end

function Rivalry.Default()
	return { clubs = {}, derbies = 0, derbyWins = 0 }
end

local function validKey(key): boolean
	if type(key) ~= "string" or #key > 40 then
		return false
	end
	return key:match("^player:%d+$") ~= nil or key:match("^ai:D%d:%d+$") ~= nil
end

local function cleanName(name): string
	local text = if type(name) == "string" then name else "?"
	if #text > Rivalry.MAX_NAME then
		text = text:sub(1, Rivalry.MAX_NAME)
	end
	return text
end

-- Profil abîmé ou ancien : remet tout en forme (valeurs entières, clés valides).
function Rivalry.Sanitize(value)
	local clean = Rivalry.Default()
	if type(value) ~= "table" then
		return clean
	end
	clean.derbies = count(value.derbies)
	clean.derbyWins = math.min(count(value.derbyWins), clean.derbies)
	local kept = 0
	if type(value.clubs) == "table" then
		for key, entry in value.clubs do
			if validKey(key) and type(entry) == "table" and kept < Rivalry.MAX_CLUBS * 2 then
				clean.clubs[key] = {
					name = cleanName(entry.name),
					w = count(entry.w),
					d = count(entry.d),
					l = count(entry.l),
					at = count(entry.at),
					derbyAt = count(entry.derbyAt),
					human = entry.human == true,
					div = if type(entry.div) == "string" and Divisions.Get(entry.div) then entry.div else nil,
				}
				kept += 1
			end
		end
	end
	Rivalry.Trim(clean)
	return clean
end

local function ensure(data)
	if type(data.rivalries) ~= "table" or type(data.rivalries.clubs) ~= "table" then
		data.rivalries = Rivalry.Sanitize(data.rivalries)
	end
	return data.rivalries
end

-- Garde les Rivalry.MAX_CLUBS bilans les plus récents.
function Rivalry.Trim(state)
	local keys = {}
	for key in state.clubs do
		table.insert(keys, key)
	end
	if #keys <= Rivalry.MAX_CLUBS then
		return
	end
	table.sort(keys, function(a, b)
		local ea, eb = state.clubs[a], state.clubs[b]
		if ea.at ~= eb.at then
			return ea.at > eb.at
		end
		return a < b
	end)
	for i = Rivalry.MAX_CLUBS + 1, #keys do
		state.clubs[keys[i]] = nil
	end
end

-- Clé d'un adversaire du championnat (« ai », « ai:3 » ou « player:123 »).
function Rivalry.Key(opponentId, divisionId): string?
	if type(opponentId) ~= "string" then
		return nil
	end
	if opponentId:match("^player:%d+$") then
		return opponentId
	end
	local index = Divisions.ParseRivalId(opponentId)
	if index and type(divisionId) == "string" and Divisions.Get(divisionId) then
		return ("ai:%s:%d"):format(divisionId, index)
	end
	return nil
end

function Rivalry.Meetings(entry): number
	if type(entry) ~= "table" then
		return 0
	end
	return count(entry.w) + count(entry.d) + count(entry.l)
end

local function tierOf(divisionId): number?
	local division = if type(divisionId) == "string" then Divisions.Get(divisionId) else nil
	return division and division.tier or nil
end

-- Divisions proches (clubs de deux joueurs) : écart de Rivalry.CLOSE_DIVISIONS au plus.
function Rivalry.CloseDivisions(myDivision, theirDivision): boolean
	local a, b = tierOf(myDivision), tierOf(theirDivision)
	return a ~= nil and b ~= nil and math.abs(a - b) <= Rivalry.CLOSE_DIVISIONS
end

-- Heure du dernier derby joué, contre n'importe quel rival (0 = jamais).
function Rivalry.LastDerbyAt(state): number
	local last = 0
	if type(state) == "table" and type(state.clubs) == "table" then
		for _, entry in state.clubs do
			if type(entry) == "table" and type(entry.derbyAt) == "number" and entry.derbyAt > last then
				last = entry.derbyAt
			end
		end
	end
	return last
end

--[[
	État d'un adversaire : { rival, derby, waitLeft, entry }.
	options = { human = bool, myDivision, theirDivision, now }
]]
function Rivalry.Check(data, key: string?, options)
	options = options or {}
	local state = if type(data) == "table" then ensure(data) else Rivalry.Default()
	local entry = if key then state.clubs[key] else nil
	local human = options.human == true or (key ~= nil and key:sub(1, 7) == "player:")
	local rival = Rivalry.Meetings(entry) >= Rivalry.RIVAL_MEETINGS
		or (human and Rivalry.CloseDivisions(options.myDivision, options.theirDivision))
	local waitLeft = 0
	if rival then
		local last = Rivalry.LastDerbyAt(state)
		if last > 0 then
			waitLeft = math.max(0, Rivalry.DERBY_COOLDOWN - ((options.now or os.time()) - last))
		end
	end
	return { rival = rival, derby = rival and key ~= nil and waitLeft <= 0, waitLeft = waitLeft, entry = entry }
end

-- Bonus de billetterie d'un derby.
function Rivalry.TicketBonus(tickets: number?): number
	return math.floor(math.max(0, tickets or 0) * Rivalry.DERBY_TICKETS + 0.5)
end

--[[
	Ajoute un match au bilan face à ce club. Renvoie l'entrée mise à jour.
	options = { human, division (celle de l'adversaire), derby, now }
]]
function Rivalry.Record(data, key: string?, name, outcome: string, options)
	if not key or not validKey(key) or type(data) ~= "table" then
		return nil
	end
	options = options or {}
	local state = ensure(data)
	local entry = state.clubs[key]
	if not entry then
		entry = { name = "?", w = 0, d = 0, l = 0, at = 0, derbyAt = 0, human = false }
		state.clubs[key] = entry
	end
	entry.name = cleanName(name)
	entry.human = options.human == true
	entry.div = if type(options.division) == "string" and Divisions.Get(options.division) then options.division else entry.div
	entry.at = options.now or os.time()
	if outcome == "Win" then
		entry.w += 1
	elseif outcome == "Draw" then
		entry.d += 1
	else
		entry.l += 1
	end
	if options.derby then
		entry.derbyAt = entry.at
		state.derbies += 1
		if outcome == "Win" then
			state.derbyWins += 1
		end
	end
	Rivalry.Trim(state)
	return entry
end

-- Rivaux triés (le plus affronté d'abord, puis le plus récent) : { { key, entry } }.
function Rivalry.Rivals(data, myDivision): { any }
	local list = {}
	local state = if type(data) == "table" and type(data.rivalries) == "table" then data.rivalries else nil
	if not state or type(state.clubs) ~= "table" then
		return list
	end
	for key, entry in state.clubs do
		if type(entry) == "table" then
			local check = Rivalry.Check(data, key, { myDivision = myDivision, theirDivision = entry.div })
			if check.rival and Rivalry.Meetings(entry) > 0 then
				table.insert(list, { key = key, entry = entry })
			end
		end
	end
	table.sort(list, function(a, b)
		local ma, mb = Rivalry.Meetings(a.entry), Rivalry.Meetings(b.entry)
		if ma ~= mb then
			return ma > mb
		end
		if a.entry.at ~= b.entry.at then
			return a.entry.at > b.entry.at
		end
		return a.key < b.key
	end)
	return list
end

-- Grand rival du club (tableau du musée), ou nil.
function Rivalry.Main(data, myDivision)
	local first = Rivalry.Rivals(data, myDivision)[1]
	return first and first.entry or nil
end

return Rivalry
