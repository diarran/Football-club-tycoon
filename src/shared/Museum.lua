--[[
	Museum — histoire du club exposée dans le Musée (mode Création, Campus.lua).

	- Vitrines : les vrais trophées du club (Trophies.Earned), rangés du plus
	  prestigieux au moins prestigieux, chacun avec une forme 3D à lui :
	    "euro"   coupe d'Europe (grandes anses, argent),
	    "league" titre de champion de D1 (coupe à couvercle),
	    "cup"    coupe nationale (haute coupe à anses),
	    "star"   saisons et tournois gagnés (globe sur colonne),
	    "shield" montées de division (bouclier),
	    "medal"  records du bilan (médaille sur plaque).
	  Le musée a 4, 8 puis 12 vitrines (niveau 1 à 3).
	- Tableau du palmarès : titres, coupes, saisons, bilan, plus large victoire
	  et meilleurs buteurs de l'histoire du club.
	- Les supporters qui visitent le musée dépensent un peu plus quand les
	  vitrines sont pleines (Museum.VisitBonus, utilisé par Npc.MuseumSpend).

	Données du profil (data.museum), remplies après chaque match de
	championnat et de coupe (Museum.RecordMatch) :
	  { scorers = { { n = nom, g = buts }, … }, bestWin = { gf, ga } }
	Le reste vient de ce que le profil connaît déjà (club.stats, trophies).
	Textes : clés « museum.* » de Locale ; noms des trophées « trophy.* ».
]]

local Trophies = require(script.Parent.Trophies)
local Divisions = require(script.Parent.Divisions)
local Rivalry = require(script.Parent.Rivalry)

local Museum = {}

Museum.CASES_PER_LEVEL = 4 -- vitrines par niveau du musée (4, 8, 12)
Museum.MAX_SCORERS = 30 -- buteurs gardés dans le profil (les moins prolifiques partent)
Museum.BOARD_SCORERS = 3 -- buteurs affichés sur le tableau
Museum.MAX_NAME = 24 -- longueur maximale d'un nom gardé
-- Bonus de visite : +1 FC Coin par tranche de 2 trophées exposés (au plus 6).
Museum.VISIT_BONUS_STEP = 2
Museum.VISIT_BONUS_MAX = 6

-- Prestige (plus petit = exposé en premier) et forme 3D de chaque trophée.
local MILESTONE_RANK: { [string]: { rank: number, shape: string } } = {
	euro_5 = { rank = 1, shape = "euro" },
	euro_1 = { rank = 2, shape = "euro" },
	cups_5 = { rank = 4, shape = "cup" },
	cups_1 = { rank = 5, shape = "cup" },
	seasons_5 = { rank = 6, shape = "star" },
	seasons_1 = { rank = 7, shape = "star" },
	tournaments_10 = { rank = 8, shape = "star" },
	tournaments_1 = { rank = 9, shape = "star" },
	league_5 = { rank = 9.2, shape = "cup" },
	league_1 = { rank = 9.4, shape = "cup" },
	euroFinal_1 = { rank = 11, shape = "medal" },
	wins_1000 = { rank = 12, shape = "medal" },
	goals_5000 = { rank = 13, shape = "medal" },
	giantKills_10 = { rank = 14, shape = "medal" },
	challenges_10 = { rank = 15, shape = "medal" },
}

local function describe(trophy): (number, string)
	if trophy.kind == "title" then
		return 3, "league"
	elseif trophy.kind == "promotion" then
		-- La montée en D1 juste après les grands titres, les autres plus loin.
		return if trophy.tier == "gold" then 10 else 20, "shield"
	end
	local known = MILESTONE_RANK[trophy.id]
	if known then
		return known.rank, known.shape
	end
	return 16, "medal"
end

local function count(value: any): number
	local n = tonumber(value)
	if not n or n ~= n or n == math.huge then
		return 0
	end
	return math.max(0, math.floor(n))
end

-- Trophées dans l'ordre des vitrines (plus prestigieux d'abord). Chaque entrée :
-- { id, kind, tier, key, params, shape }. `trophies` = Trophies.Earned(...).
function Museum.Exhibits(trophies: { any }?): { any }
	local list = {}
	for index, trophy in trophies or {} do
		if type(trophy) == "table" then
			local rank, shape = describe(trophy)
			local entry = table.clone(trophy)
			entry.shape = shape
			entry.rank = rank
			entry.order = index
			table.insert(list, entry)
		end
	end
	table.sort(list, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		-- Titres de D1 : le plus récent d'abord ; sinon l'ordre de Trophies.Earned.
		if a.kind == "title" and b.kind == "title" then
			return a.order > b.order
		end
		return a.order < b.order
	end)
	return list
end

-- Nombre de vitrines du musée à ce niveau (0 sans musée).
function Museum.Cases(level: number?): number
	return math.clamp(count(level), 0, 3) * Museum.CASES_PER_LEVEL
end

-- Trophées réellement exposés (au plus une vitrine chacun).
function Museum.Displayed(level: number?, trophyCount: number?): number
	return math.min(Museum.Cases(level), count(trophyCount))
end

-- FC Coins en plus par visite de supporter, selon les vitrines remplies.
function Museum.VisitBonus(level: number?, trophyCount: number?): number
	local shown = Museum.Displayed(level, trophyCount)
	return math.min(Museum.VISIT_BONUS_MAX, math.floor(shown / Museum.VISIT_BONUS_STEP))
end

-- Nombre de trophées d'un profil (même calcul que la salle des trophées).
function Museum.TrophyCount(data): number
	if type(data) ~= "table" or type(data.club) ~= "table" then
		return 0
	end
	local titles = if type(data.trophies) == "table" then count(data.trophies.titles) else 0
	return #Trophies.Earned(data.club.division, data.club.stats, titles)
end

--------------------------------------------------------------------------------
-- Données du profil
--------------------------------------------------------------------------------

function Museum.Default()
	return { scorers = {}, bestWin = { gf = 0, ga = 0 } }
end

-- Répare data.museum (profil ancien ou abîmé). Renvoie la table propre.
function Museum.Sanitize(museum: any)
	local clean = Museum.Default()
	if type(museum) ~= "table" then
		return clean
	end
	if type(museum.scorers) == "table" then
		for _, entry in museum.scorers do
			if type(entry) == "table" and type(entry.n) == "string" and entry.n ~= "" and count(entry.g) > 0 then
				table.insert(clean.scorers, { n = string.sub(entry.n, 1, Museum.MAX_NAME), g = count(entry.g) })
			end
			if #clean.scorers >= Museum.MAX_SCORERS then
				break
			end
		end
	end
	if type(museum.bestWin) == "table" then
		local gf, ga = count(museum.bestWin.gf), count(museum.bestWin.ga)
		if gf > ga then
			clean.bestWin = { gf = gf, ga = ga }
		end
	end
	return clean
end

local function better(gf: number, ga: number, best): boolean
	local margin, bestMargin = gf - ga, best.gf - best.ga
	if margin ~= bestMargin then
		return margin > bestMargin
	end
	return gf > best.gf
end

-- Un match du club : `events` = buts du match ({ side, scorer }), `side` = côté
-- du club ("home" ou "away"). Met à jour buteurs et plus large victoire.
-- Renvoie true si le tableau du palmarès a changé.
function Museum.RecordMatch(data, events: { any }?, side: string, goalsFor: number, goalsAgainst: number): boolean
	if type(data) ~= "table" then
		return false
	end
	data.museum = Museum.Sanitize(data.museum)
	local museum = data.museum
	local changed = false
	for _, event in events or {} do
		if type(event) == "table" and event.side == side and type(event.scorer) == "string" and event.scorer ~= "" and event.scorer ~= "?" then
			local name = string.sub(event.scorer, 1, Museum.MAX_NAME)
			local found
			for _, entry in museum.scorers do
				if entry.n == name then
					found = entry
					break
				end
			end
			if found then
				found.g += 1
			else
				if #museum.scorers >= Museum.MAX_SCORERS then
					-- Plein : on retire le buteur le moins prolifique (le plus ancien à égalité).
					local lowest = 1
					for i, entry in museum.scorers do
						if entry.g < museum.scorers[lowest].g then
							lowest = i
						end
					end
					table.remove(museum.scorers, lowest)
				end
				table.insert(museum.scorers, { n = name, g = 1 })
			end
			changed = true
		end
	end
	local gf, ga = count(goalsFor), count(goalsAgainst)
	if gf > ga and better(gf, ga, museum.bestWin) then
		museum.bestWin = { gf = gf, ga = ga }
		changed = true
	end
	return changed
end

-- Meilleurs buteurs, du plus prolifique au moins prolifique.
function Museum.TopScorers(data, limit: number?): { { n: string, g: number } }
	local museum = Museum.Sanitize(type(data) == "table" and data.museum or nil)
	local list = museum.scorers
	table.sort(list, function(a, b)
		if a.g ~= b.g then
			return a.g > b.g
		end
		return a.n < b.n
	end)
	local top = {}
	for i = 1, math.min(#list, limit or Museum.BOARD_SCORERS) do
		table.insert(top, list[i])
	end
	return top
end

-- Lignes du tableau du palmarès : { { key, params } } (textes traduits par Locale).
function Museum.BoardLines(data): { { key: string, params: { [string]: any }? } }
	local lines = {}
	if type(data) ~= "table" or type(data.club) ~= "table" then
		return lines
	end
	local stats = if type(data.club.stats) == "table" then data.club.stats else {}
	local titles = if type(data.trophies) == "table" then count(data.trophies.titles) else 0
	local division = Divisions.Get(data.club.division)
	local function add(key: string, params: { [string]: any }?)
		table.insert(lines, { key = key, params = params })
	end
	add("museum.board.trophies", { n = Museum.TrophyCount(data) })
	add("museum.board.titles", { n = titles })
	add("museum.board.cups", { n = count(stats.cupsWon) })
	add("museum.board.euro", { n = count(stats.euroWon) })
	add("museum.board.seasons", { n = count(stats.seasonsWon) })
	add("museum.board.tournaments", { n = count(stats.tournamentsWon) })
	add("museum.board.division", { tier = if division then division.tier else 7 })
	add("museum.board.record", { played = count(stats.played), wins = count(stats.wins), goals = count(stats.goalsFor) })
	local museum = Museum.Sanitize(data.museum)
	if museum.bestWin.gf > 0 then
		add("museum.board.bestWin", { gf = museum.bestWin.gf, ga = museum.bestWin.ga })
	else
		add("museum.board.bestWinNone")
	end
	-- Grand rival (Rivalry.lua) : le club le plus affronté parmi les rivaux.
	local rival = Rivalry.Main(data, data.club.division)
	if rival then
		add("museum.board.rival", { name = rival.name, w = rival.w, d = rival.d, l = rival.l })
	else
		add("museum.board.rivalNone")
	end
	add("museum.board.scorersTitle")
	local top = Museum.TopScorers(data)
	if #top == 0 then
		add("museum.board.scorersNone")
	end
	for rank, entry in top do
		add("museum.board.scorer", { rank = rank, name = entry.n, goals = entry.g })
	end
	return lines
end

-- Empreinte des lignes : le tableau n'est reconstruit que si elle change.
function Museum.Signature(lines): string
	local parts = {}
	for _, line in lines do
		local params = {}
		for name, value in line.params or {} do
			table.insert(params, name .. "=" .. tostring(value))
		end
		table.sort(params)
		table.insert(parts, line.key .. "(" .. table.concat(params, ",") .. ")")
	end
	return table.concat(parts, ";")
end

return Museum
