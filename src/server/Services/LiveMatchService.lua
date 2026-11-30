--[[
	LiveMatchService
	Matchs en direct au stade : quand un club joue (championnat, Coupe nationale,
	Coupe d'Europe), son match se rejoue en temps réel dans son stade et tous les
	joueurs du serveur peuvent venir le regarder.

	- Aucun calcul de match ici : on garde seulement le replay déjà construit
	  (MatchService.BuildReplay) et l'heure de son coup d'envoi.
	- Les visiteurs reçoivent le replay et le temps écoulé ; leur client le
	  rejoue à partir de cet instant. Rien n'est envoyé pendant le match.
	- « Regarder » (bouton de l'onglet Matchs ou de l'annonce) : le serveur
	  vérifie que le match est encore en cours, place le joueur au bord du
	  terrain et lui envoie le replay au bon moment. Le club hôte est prévenu.
	- Rien n'est sauvegardé ; aucun effet sur l'argent ni sur le résultat.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local LiveMatch = require(Shared.LiveMatch)

local LiveMatchService = {}

local live = {} -- [slotIndex] = { id, replay, kind, startedAt, hostUserId, watchers = { [userId] = true }, watcherCount }
local nextId = 0
local lastWatch = setmetatable({}, { __mode = "k" }) -- [Player] = os.clock()

local function elapsedOf(entry): number
	return os.clock() - entry.startedAt
end

-- Retire les matchs terminés.
local function prune()
	for slotIndex, entry in live do
		if LiveMatch.Remaining(entry.replay, elapsedOf(entry)) <= 0 then
			live[slotIndex] = nil
		end
	end
end

-- Liste légère des matchs en cours (onglet Matchs, annonce).
function LiveMatchService.List()
	prune()
	local list = {}
	for _, entry in live do
		table.insert(list, LiveMatch.Summary(entry, elapsedOf(entry)))
	end
	table.sort(list, function(a, b)
		return a.slotIndex < b.slotIndex
	end)
	return list
end

local function broadcastList()
	Net.FireAllClients("LiveMatchesUpdated", LiveMatchService.List())
end

-- Un match vient d'être joué : il passe en direct dans le stade du club.
-- kind = "league" (par défaut), "cup" ou "euro".
function LiveMatchService.Start(host: Player, replay, kind: string?)
	if not LiveMatch.IsValid(replay) then
		return nil
	end
	nextId += 1
	replay.liveId = nextId
	local entry = {
		id = nextId,
		replay = replay,
		kind = if kind and LiveMatch.KINDS[kind] then kind else "league",
		startedAt = os.clock(),
		hostUserId = host.UserId,
		watchers = {},
		watcherCount = 0,
	}
	live[replay.slotIndex] = entry -- un nouveau match remplace l'ancien sur ce terrain
	-- Les autres joueurs reçoivent le replay : ceux qui sont près du stade le
	-- voient tout de suite, les autres peuvent venir pendant le match.
	for _, other in Players:GetPlayers() do
		if other ~= host then
			Net.FireClient("MatchReplay", other, replay, 0, false)
		end
	end
	broadcastList()
	return entry.id
end

function LiveMatchService.Get(slotIndex: number)
	prune()
	return live[slotIndex]
end

-- « Regarder » : vérifie, place le joueur au bord du terrain, envoie le replay.
function LiveMatchService.Watch(player: Player, slotIndex: any): (boolean, string?)
	if type(slotIndex) ~= "number" or slotIndex ~= slotIndex then
		return false, "live.ended"
	end
	local now = os.clock()
	if lastWatch[player] and now - lastWatch[player] < LiveMatch.WATCH_COOLDOWN then
		return false, "live.tooFast"
	end
	prune()
	local entry = live[slotIndex]
	if not entry or not LiveMatch.CanJoin(entry.replay, elapsedOf(entry)) then
		return false, "live.ended"
	end
	if entry.hostUserId == player.UserId then
		return false, "live.ownMatch"
	end
	lastWatch[player] = now

	local character = player.Character
	if character then
		local spot = LiveMatch.WatchSpot(slotIndex)
		pcall(function()
			player:RequestStreamAroundAsync(spot.Position, 5)
		end)
		pcall(function()
			character:PivotTo(spot)
		end)
	end
	Net.FireClient("MatchReplay", player, entry.replay, elapsedOf(entry), true)

	-- Le club hôte voit qu'on regarde son match (une fois par spectateur).
	if not entry.watchers[player.UserId] then
		entry.watchers[player.UserId] = true
		entry.watcherCount += 1
		local host = Players:GetPlayerByUserId(entry.hostUserId)
		if host then
			Net.FireClient(
				"Notify",
				host,
				Locale.T(Locale.ForPlayer(host), "live.watcherJoined", { name = player.DisplayName }),
				"info"
			)
		end
	end
	return true, nil
end

-- Le club quitte le serveur : son terrain est libéré, le direct s'arrête.
function LiveMatchService.OnPlayerRemoving(player: Player)
	lastWatch[player] = nil
	local changed = false
	for slotIndex, entry in live do
		if entry.hostUserId == player.UserId then
			live[slotIndex] = nil
			changed = true
		end
	end
	if changed then
		broadcastList()
	end
end

function LiveMatchService.Init()
	Net.Handle("RequestWatchMatch", function(player, slotIndex)
		local ok, err = LiveMatchService.Watch(player, slotIndex)
		if not ok and err then
			Net.FireClient("Notify", player, Locale.T(Locale.ForPlayer(player), err), "error")
		end
	end)
	-- Un joueur qui arrive voit tout de suite les matchs en cours.
	Players.PlayerAdded:Connect(function(player)
		task.defer(function()
			if player.Parent then
				Net.FireClient("LiveMatchesUpdated", player, LiveMatchService.List())
			end
		end)
	end)
	Players.PlayerRemoving:Connect(LiveMatchService.OnPlayerRemoving)
end

-- Tests : vide l'état.
function LiveMatchService.Reset()
	table.clear(live)
end

return LiveMatchService
