--[[
	RaceService
	Courses de voitures entre joueurs dans la ville (circuits de Race.lua).

	Le client envoie seulement : RequestRace(action, arg) avec
	  "create", circuitId   organiser une course (il faut être au volant de sa voiture)
	  "join"                rejoindre la course qui se prépare (au volant aussi)
	  "leave"               quitter la course (avant ou pendant)
	  "start"               l'organisateur lance le départ sans attendre la fin des 30 s

	Déroulé : salle d'attente de 30 s annoncée à tout le serveur (RaceUpdated),
	puis les voitures sont posées sur la grille et bloquées pendant le compte à
	rebours (3, 2, 1), puis course. Le serveur vérifie toutes les 0,2 s la
	position de chaque voiture : points de passage dans l'ordre, temps minimal
	entre deux points (anti-téléportation), pilote toujours dans SA voiture.

	Gains : selon la place et la division, seulement s'il y avait au moins
	2 pilotes au départ, et 8 courses payées par jour au maximum. Une course
	seule sert d'entraînement (chrono et record, sans gain). La vitesse de la
	voiture (modèle, turbo, plein de super) est celle de CityService : le
	tuning compte vraiment.

	Une seule course à la fois par serveur (une seule ligne de départ).
	Aucune boucle quand il n'y a pas de course : rien ne tourne pour rien.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local Race = require(Shared.Race)

local PlayerDataService = require(script.Parent.PlayerDataService)
local EconomyService = require(script.Parent.EconomyService)
local CityService = require(script.Parent.CityService)

local RaceService = {}

local current = nil -- course en cours (une seule par serveur)
local nextId = 0
local lastCreate = setmetatable({}, { __mode = "k" }) -- [Player] = os.clock()

local function T(player, key, params)
	return Locale.TP(player, key, params)
end

local function notify(player: Player, key: string, params, kind: string?)
	Net.FireClient("Notify", player, T(player, key, params), kind or "info")
end

local function raceOf(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data then
		return nil, nil
	end
	data.race = Race.Sanitize(data.race)
	return data, data.race
end

-- Voiture du joueur, s'il est assis au volant. Sinon nil + clé du message d'erreur.
local function drivenCar(player: Player)
	local entry = CityService.GetCarEntry(player)
	if not entry or not entry.model or not entry.model.Parent then
		return nil, "race.error.noCar"
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	if not humanoid or entry.seat.Occupant ~= humanoid then
		return nil, "race.error.notDriving"
	end
	return entry, nil
end

--------------------------------------------------------------------------------
-- État envoyé aux clients
--------------------------------------------------------------------------------

local function racerList(race)
	local list = {}
	for _, userId in race.order do
		local r = race.racers[userId]
		if r then
			table.insert(list, {
				userId = userId,
				name = r.name,
				cp = r.cp,
				finished = r.finished,
				time = r.time,
				out = r.out,
				position = r.position,
				reward = r.reward,
			})
		end
	end
	return list
end

local function stateOf(race)
	if not race then
		return { phase = "idle" }
	end
	local now = os.clock()
	return {
		phase = race.phase,
		id = race.id,
		circuit = race.circuit.id,
		host = race.hostName,
		hostId = race.hostId,
		racers = racerList(race),
		lobbyLeft = if race.phase == "lobby" then math.max(0, race.lobbyEndsAt - now) else nil,
		startsIn = if race.phase == "countdown" then math.max(0, race.startAt - now) else nil,
		elapsed = if race.phase == "racing" then now - race.startAt else nil,
		timeLeft = if race.phase == "racing" then math.max(0, race.endsAt - now) else nil,
	}
end

local function broadcast(race)
	Net.FireAllClients("RaceUpdated", stateOf(race))
end

--------------------------------------------------------------------------------
-- Classement
--------------------------------------------------------------------------------

-- Ordre : arrivés (au temps), puis en course (plus de points, puis le plus tôt), puis abandons.
local function rank(race)
	local list = {}
	for _, userId in race.order do
		local r = race.racers[userId]
		if r then
			table.insert(list, r)
		end
	end
	table.sort(list, function(a, b)
		if (a.out ~= nil) ~= (b.out ~= nil) then
			return a.out == nil
		end
		if a.finished ~= b.finished then
			return a.finished
		end
		if a.finished then
			return a.time < b.time
		end
		if a.cp ~= b.cp then
			return a.cp > b.cp
		end
		return (a.lastAt or 0) < (b.lastAt or 0)
	end)
	for i, r in list do
		r.position = i
	end
	return list
end

--------------------------------------------------------------------------------
-- Fin de course
--------------------------------------------------------------------------------

local function release(r)
	if r.player.Parent then
		pcall(CityService.RaceEnd, r.player)
	end
end

-- Mode illimité (code admin) : il court pour le plaisir, sans gain ni effet sur
-- les gains des autres (pas de course payée « admin + double compte »).
local function unlimited(player: Player): boolean
	local data = PlayerDataService.GetData(player)
	return data ~= nil and type(data.admin) == "table" and data.admin.unlimited == true
end

-- Pilotes qui ont vraiment couru : arrivés, ou au moins la moitié des points de
-- passage franchis. Un double compte resté immobile sur la grille ne compte pas.
local function activeRacers(race): number
	local need = Race.ActiveCheckpoints(race.circuit)
	local n = 0
	for _, r in race.racers do
		if (r.finished or r.cp >= need) and not r.unlimited then
			n += 1
		end
	end
	return n
end

local function finish(race)
	if current ~= race then
		return
	end
	current = nil
	race.phase = "done"
	local list = rank(race)
	local paid = race.started >= Race.MIN_RACERS_REWARD and activeRacers(race) >= Race.MIN_RACERS_REWARD
	local now = os.time()
	local day = math.floor(now / 86400)
	for _, r in list do
		release(r)
		local player = r.player
		local data, stats = raceOf(player)
		if data and stats and player.Parent then
			if r.finished then
				stats.races += 1
				local best = stats.best[race.circuit.id]
				local record = not best or r.time < best
				if record then
					stats.best[race.circuit.id] = math.floor(r.time * 10 + 0.5) / 10
				end
				if paid and r.position == 1 then
					stats.wins += 1
				end
				if stats.day ~= day then
					stats.day = day
					stats.rewarded = 0
				end
				if paid and not r.unlimited and stats.rewarded < Race.DAILY_REWARDS then
					local amount = Race.Reward(r.position, data.club and data.club.division)
					if EconomyService.Add(player, amount, "race:" .. race.circuit.id .. ":" .. r.position) then
						stats.rewarded += 1
						r.reward = amount
					end
				end
				if r.unlimited then
					notify(player, "race.adminDone", { position = r.position, time = Race.FormatTime(r.time) }, "info")
				elseif r.reward then
					notify(player, "race.rewarded", { position = r.position, coins = r.reward, time = Race.FormatTime(r.time) }, "success")
				elseif not paid then
					notify(player, if record then "race.practiceRecord" else "race.practiceDone", { time = Race.FormatTime(r.time) }, "success")
				else
					notify(player, "race.capReached", { position = r.position, max = Race.DAILY_REWARDS, time = Race.FormatTime(r.time) }, "info")
				end
			end
			PlayerDataService.MarkChanged(player)
		end
	end
	-- Résultats pour tout le serveur (et fenêtre des résultats chez les pilotes).
	local state = stateOf(race)
	state.phase = "done"
	state.paid = paid
	Net.FireAllClients("RaceUpdated", state)
end

local function drop(race, r, reason: string)
	if r.out or r.finished then
		return
	end
	r.out = reason
	release(r)
	if r.player.Parent then
		notify(r.player, "race.out." .. reason, nil, "error")
	end
end

-- Encore quelqu'un en course ?
local function anyoneRacing(race): boolean
	for _, r in race.racers do
		if not r.out and not r.finished then
			return true
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- Départ
--------------------------------------------------------------------------------

local function startCountdown(race)
	if race.phase ~= "lobby" then
		return
	end
	-- Pilotes absents de leur voiture : retirés avant de placer la grille.
	local index = 0
	for _, userId in table.clone(race.order) do
		local r = race.racers[userId]
		local entry, why = drivenCar(r.player)
		if not entry then
			race.racers[userId] = nil
			table.remove(race.order, table.find(race.order, userId) :: number)
			if r.player.Parent then
				notify(r.player, why :: string, nil, "error")
			end
		else
			index += 1
			r.model = entry.model
			r.chassis = entry.chassis
			r.grid = Race.GridCFrame(index)
			r.lastPos = r.grid.Position
			r.maxSpeed = entry.model:GetAttribute("MaxSpeed") or 50
			r.unlimited = unlimited(r.player)
			pcall(CityService.RaceHold, r.player, r.grid)
		end
	end
	race.started = index
	if index == 0 then
		current = nil
		broadcast(nil)
		return
	end
	race.phase = "countdown"
	race.startAt = os.clock() + Race.COUNTDOWN
	broadcast(race)
end

local function startRacing(race)
	race.phase = "racing"
	race.startAt = os.clock()
	race.endsAt = race.startAt + Race.MAX_SECONDS
	for _, r in race.racers do
		r.lastAt = race.startAt
		-- Le serveur tenait la voiture sur la grille : on part de là où elle est.
		r.tickPos = if r.chassis and r.chassis.Parent then r.chassis.CFrame.Position else r.grid.Position
		r.tickAt = race.startAt
		pcall(CityService.RaceRelease, r.player)
	end
	broadcast(race)
end

--------------------------------------------------------------------------------
-- Boucle de vérification (seulement pendant une course)
--------------------------------------------------------------------------------

function RaceService.Step(race)
	if current ~= race then
		return
	end
	local now = os.clock()
	if race.phase == "lobby" then
		if now >= race.lobbyEndsAt then
			startCountdown(race)
		end
		return
	elseif race.phase == "countdown" then
		if now >= race.startAt then
			startRacing(race)
		end
		return
	end
	local changed = false
	local checkpoints = race.circuit.checkpoints
	for _, r in race.racers do
		if not r.out and not r.finished then
			local player = r.player
			local entry = CityService.GetCarEntry(player)
			if player.Parent ~= Players then
				drop(race, r, "left")
				changed = true
			elseif not entry or entry.model ~= r.model or not r.model.Parent then
				drop(race, r, "car")
				changed = true
			else
				local _, why = drivenCar(player)
				if why then
					r.outSince = r.outSince or now
					if now - r.outSince >= Race.LEFT_CAR_GRACE then
						drop(race, r, "car")
						changed = true
					end
				else
					r.outSince = nil
					local point = checkpoints[r.cp + 1]
					local pos = r.chassis.CFrame.Position
					-- Vitesse lue à chaque tour : un plein de super pris en route compte.
					local live = r.model:GetAttribute("MaxSpeed")
					if type(live) == "number" and live > r.maxSpeed then
						r.maxSpeed = live
					end
					-- Anti-téléportation entre deux vérifications (et faux départ pendant
					-- le compte à rebours) : distance au sol impossible pour la voiture.
					local jumped = Race.Teleported(r.tickPos or pos, pos, now - (r.tickAt or now), r.maxSpeed)
					r.tickPos, r.tickAt = pos, now
					if jumped then
						drop(race, r, "cheat")
						changed = true
					elseif point and Race.Reached(point, pos) then
						local elapsed = now - r.lastAt
						if elapsed + 0.5 < Race.MinSegmentTime(r.lastPos, point, r.maxSpeed) then
							drop(race, r, "cheat")
						else
							r.cp += 1
							r.lastAt = now
							r.lastPos = pos
							if r.cp >= #checkpoints then
								r.finished = true
								r.time = now - race.startAt
								race.firstFinishAt = race.firstFinishAt or now
								race.endsAt = math.min(race.endsAt, now + Race.AFTER_WINNER)
							end
						end
						changed = true
					end
				end
			end
		end
	end
	if now >= race.endsAt then
		for _, r in race.racers do
			drop(race, r, "time")
		end
		finish(race)
		return
	end
	if not anyoneRacing(race) then
		finish(race)
		return
	end
	if changed then
		rank(race)
		broadcast(race)
	end
end

local function runLoop(race)
	task.spawn(function()
		while current == race do
			task.wait(Race.TICK)
			local ok, err = pcall(RaceService.Step, race)
			if not ok then
				warn("[Race] " .. tostring(err))
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- Actions des joueurs
--------------------------------------------------------------------------------

local function addRacer(race, player: Player)
	race.racers[player.UserId] = { player = player, name = player.DisplayName or player.Name, cp = 0, finished = false }
	table.insert(race.order, player.UserId)
end

function RaceService.TryCreate(player: Player, circuitId): (boolean, string)
	local data = raceOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local circuit = Race.GetCircuit(circuitId)
	if not circuit then
		return false, T(player, "race.error.unknown")
	end
	if current then
		return false, T(player, if current.phase == "lobby" then "race.error.lobbyOpen" else "race.error.running")
	end
	local last = lastCreate[player]
	if last and os.clock() - last < Race.CREATE_COOLDOWN then
		return false, T(player, "race.error.tooFast", { seconds = math.ceil(Race.CREATE_COOLDOWN - (os.clock() - last)) })
	end
	local _, why = drivenCar(player)
	if why then
		return false, T(player, why)
	end
	lastCreate[player] = os.clock()
	nextId += 1
	local race = {
		id = nextId,
		circuit = circuit,
		hostId = player.UserId,
		hostName = player.DisplayName or player.Name,
		phase = "lobby",
		racers = {},
		order = {},
		started = 0,
		lobbyEndsAt = os.clock() + Race.LOBBY_SECONDS,
	}
	addRacer(race, player)
	current = race
	broadcast(race)
	-- Invitation : tous les autres joueurs du serveur reçoivent un message.
	for _, other in Players:GetPlayers() do
		if other ~= player then
			notify(other, "race.invite", { host = race.hostName, circuit = T(other, "race.circuit." .. circuit.id), seconds = Race.LOBBY_SECONDS })
		end
	end
	runLoop(race)
	return true, T(player, "race.created", { circuit = T(player, "race.circuit." .. circuit.id), seconds = Race.LOBBY_SECONDS })
end

function RaceService.TryJoin(player: Player): (boolean, string)
	local race = current
	if not race or race.phase ~= "lobby" then
		return false, T(player, if race then "race.error.running" else "race.error.none")
	end
	if race.racers[player.UserId] then
		return false, T(player, "race.error.already")
	end
	if #race.order >= Race.MAX_RACERS then
		return false, T(player, "race.error.full", { max = Race.MAX_RACERS })
	end
	if not raceOf(player) then
		return false, T(player, "error.profileNotLoaded")
	end
	local _, why = drivenCar(player)
	if why then
		return false, T(player, why)
	end
	addRacer(race, player)
	broadcast(race)
	return true, T(player, "race.joined", { circuit = T(player, "race.circuit." .. race.circuit.id) })
end

function RaceService.TryLeave(player: Player): (boolean, string)
	local race = current
	local r = race and race.racers[player.UserId]
	if not race or not r then
		return false, T(player, "race.error.notIn")
	end
	if race.phase == "lobby" then
		race.racers[player.UserId] = nil
		table.remove(race.order, table.find(race.order, player.UserId) :: number)
		if #race.order == 0 then
			current = nil
			broadcast(nil)
		else
			if race.hostId == player.UserId then
				-- L'organisateur s'en va : le suivant prend la main.
				local nextHost = race.racers[race.order[1]]
				race.hostId = race.order[1]
				race.hostName = nextHost.name
			end
			broadcast(race)
		end
	else
		drop(race, r, "quit")
		rank(race)
		if not anyoneRacing(race) then
			finish(race)
		else
			broadcast(race)
		end
	end
	return true, T(player, "race.left")
end

function RaceService.TryStart(player: Player): (boolean, string)
	local race = current
	if not race or race.phase ~= "lobby" then
		return false, T(player, "race.error.none")
	end
	if race.hostId ~= player.UserId then
		return false, T(player, "race.error.notHost")
	end
	startCountdown(race)
	if current ~= race then
		return false, T(player, "race.error.nobody")
	end
	return true, T(player, "race.go")
end

local ACTIONS = {
	create = RaceService.TryCreate,
	join = RaceService.TryJoin,
	leave = RaceService.TryLeave,
	start = RaceService.TryStart,
}

function RaceService.Handle(player: Player, action, arg): (boolean, string)
	local fn = type(action) == "string" and ACTIONS[action]
	if not fn then
		return false, T(player, "race.error.unknown")
	end
	return fn(player, arg)
end

function RaceService.GetCurrent()
	return current
end

function RaceService.IsRacing(player: Player): boolean
	local r = current and current.racers[player.UserId]
	return r ~= nil and not r.out and not r.finished and current.phase ~= "lobby"
end

function RaceService.Snapshot(_player: Player, data)
	local race = Race.Sanitize(data.race)
	return {
		best = table.clone(race.best),
		wins = race.wins,
		races = race.races,
		rewardsLeft = Race.RewardsLeft(race, os.time()),
		rewardsMax = Race.DAILY_REWARDS,
	}
end

function RaceService.OnPlayerLeaving(player: Player)
	local race = current
	local r = race and race.racers[player.UserId]
	if r then
		pcall(RaceService.TryLeave, player)
	end
	lastCreate[player] = nil
end

function RaceService.OnPlayerReady(player: Player)
	-- Le nouveau venu voit tout de suite la course qui se prépare (bannière « Rejoindre »).
	if current then
		Net.FireClient("RaceUpdated", player, stateOf(current))
	end
end

function RaceService.Init()
	PlayerDataService.AddSnapshotField("race", RaceService.Snapshot)
	-- Pendant une course, on ne sort pas une autre voiture et on ne se téléporte pas.
	CityService.SetBusyCheck(RaceService.IsRacing)
	Net.Handle("RequestRace", function(player, action, arg)
		local ok, message = RaceService.Handle(player, action, arg)
		Net.FireClient("Notify", player, message, if ok then "success" else "error")
	end)
end

return RaceService
