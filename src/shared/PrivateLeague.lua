--[[
	PrivateLeague
	Ligues privées entre amis (règles partagées serveur / client).

	- Un joueur crée une ligue : le jeu lui donne un code de 6 caractères à
	  partager. Ses amis la rejoignent avec ce code, depuis n'importe quel
	  serveur (la ligue est gardée dans un DataStore, une clé par code).
	- Jusqu'à 8 clubs. Dès qu'il y a 2 vrais clubs, un membre lance la saison :
	  les places libres sont prises par des clubs fictifs, puis chaque club
	  rencontre les 7 autres une fois (même calendrier que la Coupe d'Europe).
	- Une journée par jour : la 1re 10 minutes après le lancement, puis une
	  toutes les 24 h, soit une semaine pour toute la saison. Les matchs sont
	  simulés avec la « photo » de chaque club (titulaires, notes, tactique,
	  bonus), même si son président n'est pas connecté.
	- Le 1er de la saison gagne le trophée « Ligue privée » (stat leaguesWon),
	  exposé au musée du club.

	Primes modestes (× multiplicateur de la division du club) : victoire et nul
	à chaque journée, puis podium en fin de saison, avec un plafond par semaine
	(Daily.SeasonId) pour tout le profil. Un seul club par ligue et une seule
	ligue à la fois par joueur. Code admin (mode illimité) : pas de ligue, pas
	de prime.

	Textes : clés « league.* » de Locale.
]]

local Divisions = require(script.Parent.Divisions)
local EuroCup = require(script.Parent.EuroCup)

local PrivateLeague = {}

PrivateLeague.RECORD_STORE = "PrivateLeagues_v1"

-- Code à partager : sans 0/O ni 1/I/L, faciles à confondre.
PrivateLeague.CODE_LENGTH = 6
PrivateLeague.ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
PrivateLeague.CREATE_TRIES = 5 -- nouveaux codes essayés si le code tiré existe déjà

PrivateLeague.MAX_MEMBERS = 8
PrivateLeague.MIN_HUMANS = 2 -- vrais clubs nécessaires pour lancer une saison
PrivateLeague.SLOTS = EuroCup.GROUP_SIZE -- 8 clubs par saison (clubs fictifs en complément)
PrivateLeague.ROUNDS = PrivateLeague.SLOTS - 1 -- 7 journées

PrivateLeague.FIRST_ROUND_DELAY = 10 * 60 -- 1re journée 10 min après le lancement
PrivateLeague.ROUND_SECONDS = 24 * 3600 -- puis une journée par jour

-- Réseau : la ligue est relue au plus une fois par minute et par serveur ;
-- la photo d'un club y est mise à jour au plus toutes les 15 min.
PrivateLeague.REFRESH_SECONDS = 60
PrivateLeague.PHOTO_SECONDS = 15 * 60

PrivateLeague.MAX_NAME_LENGTH = 40
PrivateLeague.MAX_PAID_SEASONS = 6 -- saisons dont le profil garde la trace des primes versées

-- Primes de base (FC Coins, × multiplicateur de division).
PrivateLeague.REWARDS = {
	win = 60,
	draw = 20,
	place1 = 400,
	place2 = 200,
	place3 = 100,
}

-- Plafond de base par semaine (× multiplicateur) : une saison parfaite.
PrivateLeague.WEEKLY_CAP = PrivateLeague.REWARDS.win * PrivateLeague.ROUNDS + PrivateLeague.REWARDS.place1

function PrivateLeague.Multiplier(divisionId: string?): number
	local division = Divisions.Get(divisionId or "")
	return division and division.rewardMultiplier or 1
end

function PrivateLeague.Reward(kind: string, divisionId: string?): number
	local base = PrivateLeague.REWARDS[kind]
	if not base then
		return 0
	end
	return math.floor(base * PrivateLeague.Multiplier(divisionId) + 0.5)
end

function PrivateLeague.WeeklyCap(divisionId: string?): number
	return math.floor(PrivateLeague.WEEKLY_CAP * PrivateLeague.Multiplier(divisionId) + 0.5)
end

-- Code tapé par le joueur : majuscules, sans espaces ni tirets. nil s'il est invalide.
function PrivateLeague.NormalizeCode(value: any): string?
	if type(value) ~= "string" or #value > 32 then
		return nil
	end
	local code = string.upper((value:gsub("[%s%-]", "")))
	if #code ~= PrivateLeague.CODE_LENGTH then
		return nil
	end
	for i = 1, #code do
		if not string.find(PrivateLeague.ALPHABET, string.sub(code, i, i), 1, true) then
			return nil
		end
	end
	return code
end

-- Code au hasard. rng = Random (serveur).
function PrivateLeague.RandomCode(rng): string
	local chars = {}
	for i = 1, PrivateLeague.CODE_LENGTH do
		local n = rng:NextInteger(1, #PrivateLeague.ALPHABET)
		chars[i] = string.sub(PrivateLeague.ALPHABET, n, n)
	end
	return table.concat(chars)
end

-- Heure de la journée `round` d'une saison lancée à `startedAt`.
function PrivateLeague.RoundAt(startedAt: number, round: number): number
	return startedAt + PrivateLeague.FIRST_ROUND_DELAY + (round - 1) * PrivateLeague.ROUND_SECONDS
end

-- Calendrier : 4 matchs { a, b } par journée (index des places 1..8).
function PrivateLeague.Fixtures(round: number)
	return EuroCup.Fixtures(round)
end

local function isId(value): boolean
	return type(value) == "number" and value == value and value > 0 and value == math.floor(value) and value < 2 ^ 53
end

local function goals(value): number?
	local n = tonumber(value)
	if not n or n ~= n then
		return nil
	end
	return math.clamp(math.floor(n), 0, 30)
end

-- Classement d'une saison à partir des résultats. Renvoie 8 lignes
-- { p, w, d, l, gf, ga, pts } (index = place dans la saison).
function PrivateLeague.Table(results)
	local rows = {}
	for index = 1, PrivateLeague.SLOTS do
		rows[index] = { p = 0, w = 0, d = 0, l = 0, gf = 0, ga = 0, pts = 0 }
	end
	for _, round in results or {} do
		for _, m in round do
			local a, b = rows[m.a], rows[m.b]
			if a and b then
				a.p += 1
				b.p += 1
				a.gf += m.ga
				a.ga += m.gb
				b.gf += m.gb
				b.ga += m.ga
				if m.ga > m.gb then
					a.w += 1
					a.pts += 3
					b.l += 1
				elseif m.ga < m.gb then
					b.w += 1
					b.pts += 3
					a.l += 1
				else
					a.d += 1
					b.d += 1
					a.pts += 1
					b.pts += 1
				end
			end
		end
	end
	return rows
end

-- Places triées : points, différence de buts, buts marqués, puis ordre.
function PrivateLeague.Ranking(rows)
	local order = {}
	for index = 1, #rows do
		table.insert(order, index)
	end
	table.sort(order, function(a, b)
		local sa, sb = rows[a], rows[b]
		if sa.pts ~= sb.pts then
			return sa.pts > sb.pts
		end
		local da, db = sa.gf - sa.ga, sb.gf - sb.ga
		if da ~= db then
			return da > db
		end
		if sa.gf ~= sb.gf then
			return sa.gf > sb.gf
		end
		return a < b
	end)
	return order
end

local function cleanName(value): string?
	if type(value) ~= "string" or #value == 0 then
		return nil
	end
	return string.sub(value, 1, PrivateLeague.MAX_NAME_LENGTH)
end

local function cleanSlot(slot)
	if type(slot) ~= "table" then
		return nil
	end
	if slot.kind == "club" and isId(slot.u) then
		local snap = EuroCup.SanitizeSnapshot(slot.snap, true)
		if snap and snap.u == slot.u then
			return { kind = "club", u = slot.u, snap = snap }
		end
	elseif slot.kind == "ai" and Divisions.GetRival(slot.division, slot.rival) then
		return { kind = "ai", division = slot.division, rival = slot.rival }
	end
	return nil
end

local function cleanSeason(season)
	if type(season) ~= "table" or not isId(season.n) or type(season.startedAt) ~= "number" or season.startedAt ~= season.startedAt then
		return nil
	end
	if type(season.slots) ~= "table" or #season.slots ~= PrivateLeague.SLOTS then
		return nil
	end
	local slots = {}
	for index = 1, PrivateLeague.SLOTS do
		local slot = cleanSlot(season.slots[index])
		if not slot then
			return nil
		end
		slots[index] = slot
	end
	local results = {}
	if type(season.results) == "table" then
		for round = 1, PrivateLeague.ROUNDS do
			local list = season.results[round]
			if type(list) ~= "table" then
				break -- les journées sont jouées dans l'ordre
			end
			local clean = {}
			for _, m in list do
				if type(m) == "table" then
					local a, b, ga, gb = tonumber(m.a), tonumber(m.b), goals(m.ga), goals(m.gb)
					if a and b and slots[a] and slots[b] and ga and gb then
						table.insert(clean, { a = a, b = b, ga = ga, gb = gb })
					end
				end
			end
			results[round] = clean
		end
	end
	return { n = season.n, startedAt = season.startedAt, slots = slots, results = results }
end

-- Vérifie et nettoie une ligue lue dans le DataStore (jamais d'erreur).
-- nil si elle est inutilisable.
function PrivateLeague.Sanitize(record, code: string?)
	if type(record) ~= "table" then
		return nil
	end
	local recordCode = PrivateLeague.NormalizeCode(record.code)
	if not recordCode or (code and recordCode ~= code) then
		return nil
	end
	local members = {}
	local seen = {}
	if type(record.members) == "table" then
		for _, m in record.members do
			if #members >= PrivateLeague.MAX_MEMBERS then
				break
			end
			if type(m) == "table" and isId(m.u) and not seen[m.u] then
				seen[m.u] = true
				local snap = EuroCup.SanitizeSnapshot(m.snap, true)
				table.insert(members, {
					u = m.u,
					n = cleanName(m.n) or "?",
					d = if Divisions.Get(m.d) then m.d else Divisions.STARTING_DIVISION,
					snap = if snap and snap.u == m.u then snap else nil,
					at = if type(m.at) == "number" and m.at == m.at then m.at else 0,
				})
			end
		end
	end
	local owner = if isId(record.owner) and seen[record.owner] then record.owner else (members[1] and members[1].u or 0)
	return {
		code = recordCode,
		name = cleanName(record.name) or recordCode,
		owner = owner,
		createdAt = if type(record.createdAt) == "number" then record.createdAt else 0,
		members = members,
		season = cleanSeason(record.season),
		seasons = if isId(record.seasons) then record.seasons else 0,
	}
end

-- Saison terminée : toutes les journées jouées.
function PrivateLeague.IsDone(season): boolean
	return season ~= nil and #season.results >= PrivateLeague.ROUNDS
end

-- Place du joueur dans la saison (nil s'il n'y joue pas).
function PrivateLeague.SlotOf(season, userId: number): number?
	if not season then
		return nil
	end
	for index, slot in season.slots do
		if slot.kind == "club" and slot.u == userId then
			return index
		end
	end
	return nil
end

return PrivateLeague
