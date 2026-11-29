--[[
	PrivateLeagueService
	Ligues privées entre amis, sur tous les serveurs du jeu (règles et
	montants : shared/PrivateLeague.lua).

	Source de vérité : un DataStore, une clé par code de ligue :
	  { code, name, owner, createdAt, seasons,
	    members = { { u, n, d, snap, at } } -- 8 au plus, snap = photo du club
	    season = { n, startedAt, slots = 8 × ({ kind = "club", u, snap } | { kind = "ai", division, rival }),
	               results = { [journée] = { { a, b, ga, gb } × 4 } } } }
	Toutes les écritures passent par UpdateAsync : rejoindre, quitter, lancer
	une saison et jouer une journée ne s'écrasent jamais entre deux serveurs.
	Une journée est jouée une seule fois, par le premier serveur qui la voit
	arriver ; les autres serveurs lisent ses résultats.

	Réseau : un serveur relit chaque ligue de ses joueurs au plus une fois par
	minute (lecture partagée), et n'écrit que si une journée est due ou si la
	photo d'un de ses joueurs a plus de 15 min. Très loin des limites Roblox.

	Profil (data.league) : { code ("" = aucune ligue), paid = { { k = "<code>:<saison>", n } },
	week, weekCoins }. n = journées déjà payées (ROUNDS + 1 = podium payé) :
	chaque prime n'est versée qu'une fois, même après une reconnexion ou un
	départ suivi d'un retour dans la même ligue.

	Profils temporaires (Studio sans accès aux API) : ligues en mémoire,
	limitées au serveur.
]]

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Daily = require(Shared.Daily)
local Divisions = require(Shared.Divisions)
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local PrivateLeague = require(Shared.PrivateLeague)

local PlayerDataService = require(script.Parent.PlayerDataService)
local EconomyService = require(script.Parent.EconomyService)
local MatchService = require(script.Parent.MatchService)
local ClubService = require(script.Parent.ClubService)
local EuroService = require(script.Parent.EuroService)

local PrivateLeagueService = {}

local rng = Random.new()
local busy = {} -- [Player] = true pendant une demande qui attend le réseau
local cache = {} -- [code] = { at, record (nil = ligue introuvable), found }
local syncing = {} -- [code] = true pendant une lecture
local lastPhoto = {} -- [UserId] = os.time() de la dernière photo écrite par ce serveur

-- Stockage ------------------------------------------------------------------

local function deepCopy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value do
		copy[k] = deepCopy(v)
	end
	return copy
end

-- Ligues des profils temporaires : en mémoire, comme un DataStore.
local memoryRecords = {}
local memoryStore = {
	GetAsync = function(_, key)
		return deepCopy(memoryRecords[key])
	end,
	UpdateAsync = function(_, key, transform)
		local result = transform(deepCopy(memoryRecords[key]))
		if result ~= nil then
			memoryRecords[key] = deepCopy(result)
		end
		return deepCopy(result)
	end,
}

local dataStore = nil
local function storeFor(player: Player?)
	local profile = player and PlayerDataService.Get(player)
	if not profile or profile.temporary then
		return memoryStore
	end
	if dataStore == nil then
		local ok, store = pcall(function()
			return DataStoreService:GetDataStore(PrivateLeague.RECORD_STORE)
		end)
		dataStore = if ok then store else false
	end
	return dataStore or memoryStore
end

local function hasBudget(): boolean
	local ok, budget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.GetAsync)
	end)
	return not ok or budget >= 10
end

-- Profil ----------------------------------------------------------------------

local function T(player: Player, key: string, params)
	return Locale.TP(player, key, params)
end

local function notify(player: Player, message: string, kind: string)
	if player.Parent then
		Net.FireClient("Notify", player, message, kind)
	end
end

local function leagueOf(data)
	local l = data.league
	if type(l) ~= "table" then
		l = {}
		data.league = l
	end
	l.code = PrivateLeague.NormalizeCode(l.code) or ""
	local paid = {}
	if type(l.paid) == "table" then
		for _, entry in l.paid do
			local n = type(entry) == "table" and tonumber(entry.n)
			if n and n == n and type(entry.k) == "string" then
				table.insert(paid, { k = entry.k, n = math.clamp(math.floor(n), 0, PrivateLeague.ROUNDS + 1) })
			end
		end
	end
	while #paid > PrivateLeague.MAX_PAID_SEASONS do
		table.remove(paid, 1)
	end
	l.paid = paid
	local week = Daily.SeasonId(os.time())
	if l.week ~= week then
		l.week = week
		l.weekCoins = 0
	end
	local coins = tonumber(l.weekCoins)
	l.weekCoins = if coins and coins == coins then math.max(0, math.floor(coins)) else 0
	local stats = data.club.stats
	local won = tonumber(stats.leaguesWon)
	stats.leaguesWon = if won and won == won then math.max(0, math.floor(won)) else 0
	return l
end

local function unlimited(data): boolean
	return type(data.admin) == "table" and data.admin.unlimited == true
end

local function paidEntry(league, key: string)
	for _, entry in league.paid do
		if entry.k == key then
			return entry
		end
	end
	local entry = { k = key, n = 0 }
	table.insert(league.paid, entry)
	while #league.paid > PrivateLeague.MAX_PAID_SEASONS do
		table.remove(league.paid, 1)
	end
	return entry
end

-- Photo et fiche d'un membre (nil en mode illimité : club gonflé par le code admin).
local function memberEntry(player: Player, data)
	local snap = if unlimited(data) then nil else EuroService.BuildSnapshot(player, data, true)
	return {
		u = player.UserId,
		n = string.sub(data.club.name or player.Name, 1, PrivateLeague.MAX_NAME_LENGTH),
		d = data.club.division,
		snap = snap,
		at = os.time(),
	}
end

local function findMember(record, userId: number): (number?, any)
	for index, m in record.members do
		if m.u == userId then
			return index, m
		end
	end
	return nil, nil
end

-- Joueurs de ce serveur qui sont dans la ligue `code`.
local function localMembers(code: string)
	local list = {}
	for _, player in PlayerDataService.GetLoadedPlayers() do
		local data = PlayerDataService.GetData(player)
		if data and leagueOf(data).code == code then
			table.insert(list, player)
		end
	end
	return list
end

-- Journées ------------------------------------------------------------------------

local function roundDue(record, now: number): boolean
	local season = record and record.season
	if not season or PrivateLeague.IsDone(season) then
		return false
	end
	return now >= PrivateLeague.RoundAt(season.startedAt, #season.results + 1)
end

local function slotTeam(record, slot)
	if slot.kind == "club" then
		local _, member = findMember(record, slot.u)
		local snap = (member and member.snap) or slot.snap
		slot.snap = snap
		return EuroService.SnapshotTeam(snap)
	end
	return MatchService.RivalTeam(slot.division, slot.rival)
end

-- Joue toutes les journées arrivées à échéance. Renvoie true si une journée a été jouée.
local function playDueRounds(record, now: number): boolean
	local played = false
	while roundDue(record, now) do
		local season = record.season
		local round = #season.results + 1
		local list = {}
		for _, pair in PrivateLeague.Fixtures(round) do
			local a, b = pair[1], pair[2]
			local score = MatchService.Simulate(slotTeam(record, season.slots[a]), slotTeam(record, season.slots[b]))
			table.insert(list, { a = a, b = b, ga = score.homeGoals, gb = score.awayGoals })
		end
		season.results[round] = list
		played = true
	end
	return played
end

-- Met à jour la fiche des joueurs de ce serveur (photo au plus toutes les 15 min).
local function refreshLocalPhotos(record, now: number, force: boolean?): boolean
	local changed = false
	for _, player in localMembers(record.code) do
		local index, member = findMember(record, player.UserId)
		local data = PlayerDataService.GetData(player)
		if index and data then
			local due = force or now - (lastPhoto[player.UserId] or -math.huge) >= PrivateLeague.PHOTO_SECONDS
			if due or member.n ~= data.club.name or member.d ~= data.club.division then
				record.members[index] = memberEntry(player, data)
				lastPhoto[player.UserId] = now
				changed = true
			end
		end
	end
	return changed
end

local function needsWrite(record, now: number): boolean
	if roundDue(record, now) then
		return true
	end
	for _, player in localMembers(record.code) do
		local data = PlayerDataService.GetData(player)
		local _, member = findMember(record, player.UserId)
		if member and data then
			if now - (lastPhoto[player.UserId] or -math.huge) >= PrivateLeague.PHOTO_SECONDS then
				return true
			elseif member.n ~= data.club.name or member.d ~= data.club.division then
				return true
			end
		end
	end
	return false
end

-- Modifie la ligue dans un seul UpdateAsync. mutate(record) renvoie true pour
-- écrire, false pour ne rien changer ; une table renvoyée en 2e valeur remplace
-- la ligue (création). Renvoie ok, ligue lue (ou écrite).
local function update(player: Player?, code: string, mutate)
	local latest = nil
	local ok, err = pcall(function()
		storeFor(player):UpdateAsync(code, function(current)
			latest = PrivateLeague.Sanitize(current, code)
			local write, replacement = mutate(latest)
			if replacement ~= nil then
				latest = replacement
			end
			if not write then
				return nil
			end
			return latest
		end)
	end)
	if not ok then
		warn("[Ligue] écriture impossible : " .. tostring(err))
		return false, nil
	end
	cache[code] = { at = os.time(), record = latest, found = latest ~= nil }
	return true, latest
end

-- Primes -------------------------------------------------------------------------

local function matchOf(round, slot: number)
	for _, m in round do
		if m.a == slot then
			return m.ga, m.gb, m.b
		elseif m.b == slot then
			return m.gb, m.ga, m.a
		end
	end
	return nil, nil, nil
end

-- Verse les primes des journées jouées depuis la dernière visite (une fois chacune).
local function applyResults(player: Player, data, record)
	local league = leagueOf(data)
	if league.code ~= record.code then
		return
	end
	local season = record.season
	local slot = season and PrivateLeague.SlotOf(season, player.UserId)
	if not slot then
		return
	end
	local entry = paidEntry(league, record.code .. ":" .. season.n)
	local division = data.club.division
	local coins = 0
	local lastLine = nil
	local played = 0
	for round = entry.n + 1, math.min(#season.results, PrivateLeague.ROUNDS) do
		local mine, theirs = matchOf(season.results[round], slot)
		if mine then
			played += 1
			if mine > theirs then
				coins += PrivateLeague.Reward("win", division)
			elseif mine == theirs then
				coins += PrivateLeague.Reward("draw", division)
			end
			lastLine = { mine = mine, theirs = theirs }
		end
		entry.n = round
	end
	local place = nil
	if PrivateLeague.IsDone(season) and entry.n == PrivateLeague.ROUNDS then
		entry.n = PrivateLeague.ROUNDS + 1
		for position, index in PrivateLeague.Ranking(PrivateLeague.Table(season.results)) do
			if index == slot then
				place = position
			end
		end
		if place and place <= 3 then
			coins += PrivateLeague.Reward("place" .. place, division)
		end
		if place == 1 then
			data.club.stats.leaguesWon += 1
			pcall(ClubService.RefreshMuseumBoard, player)
		end
	end
	if played == 0 and not place then
		return
	end
	-- Plafond de la semaine, rien en mode illimité.
	local allowed = math.max(0, PrivateLeague.WeeklyCap(division) - league.weekCoins)
	if unlimited(data) then
		allowed = 0
	end
	coins = math.min(coins, allowed)
	if coins > 0 then
		league.weekCoins += coins
		EconomyService.Add(player, coins, ("league:%s:%d:%d"):format(record.code, season.n, entry.n))
	end
	PlayerDataService.MarkChanged(player)
	if place then
		notify(
			player,
			T(player, if place == 1 then "league.notify.champion" else "league.notify.final", { place = place, coins = coins }),
			if place == 1 then "success" else "info"
		)
	elseif lastLine then
		notify(player, T(player, "league.notify.round", { mine = lastLine.mine, theirs = lastLine.theirs, coins = coins }), "info")
	end
end

-- Après une lecture : profils des joueurs de ce serveur mis à jour.
local function afterRead(code: string, record)
	for _, player in localMembers(code) do
		local data = PlayerDataService.GetData(player)
		if data then
			if record == nil or not findMember(record, player.UserId) then
				-- Ligue supprimée ou joueur retiré par le créateur (depuis un autre serveur).
				data.league.code = ""
				notify(player, T(player, "league.notify.removed"), "info")
			else
				applyResults(player, data, record)
			end
			PlayerDataService.MarkChanged(player)
		end
	end
end

-- Lecture (et écriture si une journée est due ou une photo trop vieille).
function PrivateLeagueService.Sync(code: string, player: Player?)
	if syncing[code] then
		return false
	end
	syncing[code] = true
	local now = os.time()
	local holder = player or localMembers(code)[1]
	local ok, value = pcall(function()
		return storeFor(holder):GetAsync(code)
	end)
	local record = nil
	if ok then
		record = PrivateLeague.Sanitize(value, code)
		cache[code] = { at = now, record = record, found = record ~= nil }
		if record and needsWrite(record, now) then
			local wrote, latest = update(holder, code, function(current)
				if not current then
					return false
				end
				local photos = refreshLocalPhotos(current, now)
				local played = playDueRounds(current, now)
				return photos or played
			end)
			if wrote then
				record = latest
			end
		end
	else
		warn("[Ligue] lecture impossible : " .. tostring(value))
	end
	syncing[code] = nil
	if ok then
		afterRead(code, record)
	end
	return ok
end

-- Actions ----------------------------------------------------------------------

local function guard(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data then
		return nil, T(player, "error.profileNotLoaded")
	end
	leagueOf(data)
	if unlimited(data) then
		return nil, T(player, "league.error.unlimited")
	end
	if busy[player] then
		return nil, nil
	end
	return data, nil
end

local function changed(code: string)
	for _, other in localMembers(code) do
		PlayerDataService.MarkChanged(other)
	end
end


function PrivateLeagueService.Create(player: Player)
	local data, err = guard(player)
	if not data then
		return false, err
	end
	if data.league.code ~= "" then
		return false, T(player, "league.error.alreadyMember")
	end
	if #data.squad == 0 then
		return false, T(player, "error.emptySquad")
	end
	busy[player] = true
	local created = nil
	for _ = 1, PrivateLeague.CREATE_TRIES do
		local code = PrivateLeague.RandomCode(rng)
		local fresh = false
		local ok = update(player, code, function(current)
			fresh = current == nil
			if not fresh then
				return false -- code déjà pris : on en tire un autre
			end
			return true,
				{
					code = code,
					name = string.sub(data.club.name or player.Name, 1, PrivateLeague.MAX_NAME_LENGTH),
					owner = player.UserId,
					createdAt = os.time(),
					members = { memberEntry(player, data) },
					season = nil,
					seasons = 0,
				}
		end)
		if not ok then
			break
		elseif fresh then
			created = code
			break
		end
	end
	busy[player] = nil
	if not created or not player.Parent or PlayerDataService.GetData(player) ~= data then
		return false, if created then nil else T(player, "league.error.network")
	end
	data.league.code = created
	lastPhoto[player.UserId] = os.time()
	PlayerDataService.MarkChanged(player)
	return true, created
end

function PrivateLeagueService.Join(player: Player, rawCode)
	local data, err = guard(player)
	if not data then
		return false, err
	end
	local code = PrivateLeague.NormalizeCode(rawCode)
	if not code then
		return false, T(player, "league.error.badCode", { length = PrivateLeague.CODE_LENGTH })
	end
	if data.league.code == code then
		return false, T(player, "league.error.alreadyHere")
	elseif data.league.code ~= "" then
		return false, T(player, "league.error.alreadyMember")
	end
	if #data.squad == 0 then
		return false, T(player, "error.emptySquad")
	end
	busy[player] = true
	local problem = nil
	local ok, record = update(player, code, function(current)
		problem = nil
		if not current then
			problem = "notFound"
			return false
		end
		if findMember(current, player.UserId) then
			return false -- déjà inscrit (demande répétée) : rien à écrire
		end
		if #current.members >= PrivateLeague.MAX_MEMBERS then
			problem = "full"
			return false
		end
		table.insert(current.members, memberEntry(player, data))
		return true
	end)
	busy[player] = nil
	if not ok then
		return false, T(player, "league.error.network")
	elseif problem == "notFound" then
		return false, T(player, "league.error.notFound", { code = code })
	elseif problem == "full" then
		return false, T(player, "league.error.full", { max = PrivateLeague.MAX_MEMBERS })
	end
	if not player.Parent or PlayerDataService.GetData(player) ~= data then
		return false, nil
	end
	data.league.code = code
	lastPhoto[player.UserId] = os.time()
	changed(code)
	return true, record and record.name
end

function PrivateLeagueService.Leave(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local code = leagueOf(data).code
	if code == "" then
		return false, T(player, "league.error.notMember")
	end
	if busy[player] then
		return false, nil
	end
	busy[player] = true
	local ok = update(player, code, function(current)
		if not current then
			return false
		end
		local index = findMember(current, player.UserId)
		if not index then
			return false
		end
		table.remove(current.members, index)
		if current.owner == player.UserId then
			current.owner = if current.members[1] then current.members[1].u else 0
		end
		return true
	end)
	busy[player] = nil
	if not ok then
		return false, T(player, "league.error.network")
	end
	data.league.code = ""
	PlayerDataService.MarkChanged(player)
	changed(code)
	return true, nil
end

-- Clubs fictifs pour compléter la saison : division médiane des vrais clubs.
local function aiFill(humans, count: number)
	local indexes = {}
	for _, m in humans do
		local division = Divisions.Get(m.d)
		table.insert(indexes, if division then division.index else 1)
	end
	table.sort(indexes)
	local division = Divisions.List[indexes[math.max(1, math.ceil(#indexes / 2))] or 1] or Divisions.List[1]
	local neighbour = Divisions.List[division.index + 1] or Divisions.List[division.index - 1]
	local fill = {}
	for _, d in { division, neighbour } do
		for rival = 1, #Divisions.RIVALS do
			if #fill < count then
				table.insert(fill, { kind = "ai", division = d.id, rival = rival })
			end
		end
	end
	return fill
end

function PrivateLeagueService.Start(player: Player)
	local data, err = guard(player)
	if not data then
		return false, err
	end
	local code = data.league.code
	if code == "" then
		return false, T(player, "league.error.notMember")
	end
	busy[player] = true
	local now = os.time()
	local problem = nil
	local ok = update(player, code, function(current)
		problem = nil
		if not current or not findMember(current, player.UserId) then
			problem = "notMember"
			return false
		end
		if current.season and not PrivateLeague.IsDone(current.season) then
			problem = "running"
			return false
		end
		refreshLocalPhotos(current, now, true)
		local humans = {}
		for _, m in current.members do
			if m.snap and #humans < PrivateLeague.SLOTS then
				table.insert(humans, m)
			end
		end
		if #humans < PrivateLeague.MIN_HUMANS then
			problem = "fewHumans"
			return false
		end
		local slots = {}
		for _, m in humans do
			table.insert(slots, { kind = "club", u = m.u, snap = m.snap })
		end
		for _, slot in aiFill(humans, PrivateLeague.SLOTS - #slots) do
			table.insert(slots, slot)
		end
		-- Calendrier tiré au sort.
		for i = #slots, 2, -1 do
			local j = rng:NextInteger(1, i)
			slots[i], slots[j] = slots[j], slots[i]
		end
		current.seasons += 1
		current.season = { n = current.seasons, startedAt = now, slots = slots, results = {} }
		return true
	end)
	busy[player] = nil
	if not ok then
		return false, T(player, "league.error.network")
	elseif problem == "notMember" then
		data.league.code = ""
		PlayerDataService.MarkChanged(player)
		return false, T(player, "league.notify.removed")
	elseif problem == "running" then
		return false, T(player, "league.error.running")
	elseif problem == "fewHumans" then
		return false, T(player, "league.error.fewHumans", { min = PrivateLeague.MIN_HUMANS })
	end
	changed(code)
	for _, other in localMembers(code) do
		notify(other, T(other, "league.notify.started", { minutes = PrivateLeague.FIRST_ROUND_DELAY // 60 }), "success")
	end
	return true, nil
end

-- Le créateur retire un club de sa ligue (code partagé trop largement…).
function PrivateLeagueService.Kick(player: Player, userId)
	local data, err = guard(player)
	if not data then
		return false, err
	end
	local code = data.league.code
	userId = tonumber(userId)
	if code == "" or not userId or userId ~= userId or userId == player.UserId then
		return false, nil
	end
	busy[player] = true
	local problem = nil
	local ok = update(player, code, function(current)
		problem = nil
		if not current or current.owner ~= player.UserId then
			problem = "notOwner"
			return false
		end
		local index = findMember(current, userId)
		if not index then
			return false
		end
		table.remove(current.members, index)
		return true
	end)
	busy[player] = nil
	if not ok then
		return false, T(player, "league.error.network")
	elseif problem == "notOwner" then
		return false, T(player, "league.error.notOwner")
	end
	-- Joueur retiré présent sur ce serveur : profil libéré tout de suite.
	for _, other in localMembers(code) do
		if other.UserId == userId then
			PlayerDataService.GetData(other).league.code = ""
			notify(other, T(other, "league.notify.removed"), "info")
			PlayerDataService.MarkChanged(other)
		end
	end
	changed(code)
	return true, nil
end

-- Instantané client ----------------------------------------------------------------

local function slotInfo(record, slot, userId: number)
	if slot.kind == "club" then
		local _, member = findMember(record, slot.u)
		return {
			name = (member and member.n) or slot.snap.n,
			division = (member and member.d) or slot.snap.d,
			me = slot.u == userId,
			human = true,
		}
	end
	local rival = Divisions.GetRival(slot.division, slot.rival)
	return { name = rival and rival.name or "?", division = slot.division, me = false, human = false }
end

function PrivateLeagueService.Snapshot(player: Player, data)
	local league = leagueOf(data)
	local division = data.club.division
	local result = {
		code = league.code,
		maxMembers = PrivateLeague.MAX_MEMBERS,
		minHumans = PrivateLeague.MIN_HUMANS,
		rounds = PrivateLeague.ROUNDS,
		codeLength = PrivateLeague.CODE_LENGTH,
		locked = unlimited(data),
		leaguesWon = data.club.stats.leaguesWon,
		rewards = {
			win = PrivateLeague.Reward("win", division),
			draw = PrivateLeague.Reward("draw", division),
			place1 = PrivateLeague.Reward("place1", division),
		},
		weekLeft = math.max(0, PrivateLeague.WeeklyCap(division) - league.weekCoins),
	}
	if league.code == "" then
		return result
	end
	local entry = cache[league.code]
	if not entry or not entry.record then
		result.loading = true
		if not syncing[league.code] then
			task.spawn(PrivateLeagueService.Sync, league.code, player)
		end
		return result
	end
	local record = entry.record
	result.name = record.name
	result.isOwner = record.owner == player.UserId
	result.members = {}
	for _, m in record.members do
		table.insert(result.members, {
			u = m.u,
			name = m.n,
			division = m.d,
			owner = m.u == record.owner,
			me = m.u == player.UserId,
		})
	end
	local season = record.season
	local humans = 0
	for _, m in record.members do
		if m.snap then
			humans += 1
		end
	end
	local done = season == nil or PrivateLeague.IsDone(season)
	result.status = if season == nil then "waiting" elseif done then "done" else "running"
	result.canStart = done and humans >= PrivateLeague.MIN_HUMANS
	if not season then
		return result
	end
	local now = os.time()
	result.season = season.n
	result.played = #season.results
	result.inSeason = PrivateLeague.SlotOf(season, player.UserId) ~= nil
	if not done then
		result.nextIn = math.max(0, PrivateLeague.RoundAt(season.startedAt, #season.results + 1) - now)
	end
	local rows = PrivateLeague.Table(season.results)
	result.standings = {}
	for position, index in PrivateLeague.Ranking(rows) do
		local row = table.clone(rows[index])
		local info = slotInfo(record, season.slots[index], player.UserId)
		row.position = position
		row.name = info.name
		row.division = info.division
		row.me = info.me
		row.human = info.human
		table.insert(result.standings, row)
		if info.me then
			result.myPlace = position
		end
	end
	local last = season.results[#season.results]
	if last then
		result.lastRound = #season.results
		result.lastResults = {}
		for _, m in last do
			local a = slotInfo(record, season.slots[m.a], player.UserId)
			local b = slotInfo(record, season.slots[m.b], player.UserId)
			local line = { home = a.name, away = b.name, hg = m.ga, ag = m.gb, mine = a.me or b.me }
			if line.mine then
				table.insert(result.lastResults, 1, line)
			else
				table.insert(result.lastResults, line)
			end
		end
	end
	return result
end

-- Cycle de vie --------------------------------------------------------------------

function PrivateLeagueService.OnPlayerReady(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data then
		return
	end
	local code = leagueOf(data).code
	if code ~= "" then
		-- Photo à jour et journées jouées pendant l'absence.
		lastPhoto[player.UserId] = nil
		cache[code] = nil
		task.spawn(PrivateLeagueService.Sync, code, player)
	end
end

function PrivateLeagueService.OnPlayerLeaving(player: Player)
	busy[player] = nil
	lastPhoto[player.UserId] = nil
end

local ACTIONS = {
	create = function(player)
		local ok, value = PrivateLeagueService.Create(player)
		if ok then
			notify(player, T(player, "league.notify.created", { code = value }), "success")
		end
		return ok, if ok then nil else value
	end,
	join = function(player, code)
		local ok, value = PrivateLeagueService.Join(player, code)
		if ok then
			notify(player, T(player, "league.notify.joined", { name = value or "" }), "success")
		end
		return ok, if ok then nil else value
	end,
	leave = function(player)
		local ok, err = PrivateLeagueService.Leave(player)
		if ok then
			notify(player, T(player, "league.notify.left"), "info")
		end
		return ok, err
	end,
	start = PrivateLeagueService.Start,
	kick = PrivateLeagueService.Kick,
	refresh = function(player)
		local data = PlayerDataService.GetData(player)
		local code = data and leagueOf(data).code or ""
		local entry = cache[code]
		if code ~= "" and (not entry or os.time() - entry.at >= 10) then
			PrivateLeagueService.Sync(code, player)
		end
		return true, nil
	end,
}

function PrivateLeagueService.Init()
	PlayerDataService.AddSnapshotField("league", PrivateLeagueService.Snapshot)
	Net.Handle("RequestLeague", function(player, action, arg)
		local fn = type(action) == "string" and ACTIONS[action]
		if not fn then
			return
		end
		local ok, err = fn(player, arg)
		if not ok and err then
			notify(player, err, "error")
		end
	end)
	-- Ligues des joueurs connectés : relues au plus une fois par minute, plus
	-- tôt si une journée est due.
	task.spawn(function()
		while true do
			task.wait(15)
			local now = os.time()
			local seen = {}
			for _, player in PlayerDataService.GetLoadedPlayers() do
				local data = PlayerDataService.GetData(player)
				local code = data and leagueOf(data).code or ""
				if code ~= "" and not seen[code] then
					seen[code] = true
					local entry = cache[code]
					local stale = not entry or now - entry.at >= PrivateLeague.REFRESH_SECONDS
					if (stale or roundDue(entry.record, now)) and not syncing[code] and hasBudget() then
						task.spawn(PrivateLeagueService.Sync, code, player)
					end
				end
			end
			-- Ligues que plus personne ne suit sur ce serveur : oubliées.
			for code in cache do
				if not seen[code] then
					cache[code] = nil
				end
			end
		end
	end)
end

return PrivateLeagueService
